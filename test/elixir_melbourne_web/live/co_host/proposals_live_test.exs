defmodule ElixirMelbourneWeb.CoHost.ProposalsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ElixirMelbourne.ProposalsFixtures

  alias ElixirMelbourne.Proposals.EmailWorker
  alias ElixirMelbourne.Repo

  describe "access" do
    setup do
      %{proposal: proposal_fixture(member_fixture())}
    end

    test "sends a visitor to sign in", %{conn: conn, proposal: proposal} do
      for path <- paths(proposal) do
        assert {:error, {:redirect, %{to: "/sign-in", flash: flash}}} = live(conn, path)
        assert flash["error"] == "You must sign in to access this page."
      end
    end

    test "refuses a signed-in non-Co-host, the author included", %{conn: conn, proposal: proposal} do
      author = Repo.preload(proposal, :member).member

      for member <- [member_fixture(), author] do
        for path <- paths(proposal) do
          assert {:error, {:redirect, %{to: "/", flash: flash}}} =
                   conn |> log_in_member(member) |> live(path)

          assert flash["error"] == "Only Co-hosts can open that page."
        end
      end
    end

    defp paths(proposal), do: [~p"/co-host/proposals", ~p"/co-host/proposals/#{proposal.id}"]
  end

  describe "as a Co-host" do
    setup %{conn: conn} do
      co_host = member_fixture(%{co_host: true})
      author = member_fixture(%{display_name: "Ada Lovelace"})
      %{conn: log_in_member(conn, co_host), co_host: co_host, author: author}
    end

    test "lists every Proposal newest first with author, length and state", ctx do
      %{conn: conn, author: author} = ctx
      first = proposal_fixture(author, %{title: "First idea", length: :lightning})
      second = proposal_fixture(author, %{title: "Second idea", state: :accepted})

      {:ok, view, _html} = live(conn, ~p"/co-host/proposals")

      assert has_element?(
               view,
               ~s(#proposals a[href="/co-host/proposals/#{first.id}"]),
               "First idea"
             )

      assert has_element?(view, "#proposals td", "Ada Lovelace")
      assert has_element?(view, "#proposal-state-#{first.id}", "Submitted")
      assert has_element?(view, "#proposal-state-#{second.id}", "Accepted")
      assert has_element?(view, "#proposal-length-#{first.id}", "Lightning")

      assert has_element?(
               view,
               ~s(nav[aria-label="Co-host"] a[href="/co-host/proposals"]),
               "Proposals"
             )

      html = render(view)
      assert :binary.match(html, "Second idea") < :binary.match(html, "First idea")
    end

    test "shows the full Proposal with the author's name and email", %{conn: conn, author: author} do
      proposal = proposal_fixture(author, %{title: "Why GenServers", abstract: "A long tour."})

      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      assert has_element?(view, "#proposal-title", "Why GenServers")
      assert has_element?(view, "#proposal-abstract", "A long tour.")
      assert has_element?(view, "#proposal-author", "Ada Lovelace")
      assert has_element?(view, "#proposal-author", author.email)
    end

    test "gives a Co-host no Co-host page for their own Proposal", %{conn: conn, co_host: co_host} do
      own = proposal_fixture(co_host)

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/co-host/proposals/#{own.id}") end
    end

    test "adds notes", %{conn: conn, author: author} do
      proposal = proposal_fixture(author)
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      html =
        view
        |> form("#notes-form", proposal: %{notes: "Strong opener"})
        |> render_submit()

      assert html =~ "Notes saved."
      assert has_element?(view, "#notes-form textarea", "Strong opener")
      assert Repo.reload!(proposal).notes == "Strong opener"
    end

    test "accepts a Submitted Proposal and emails the author once", %{conn: conn, author: author} do
      proposal = proposal_fixture(author)
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      view |> element("#accept-proposal") |> render_click()

      assert has_element?(view, "#proposal-state", "Accepted")
      refute has_element?(view, "#accept-proposal")
      assert has_element?(view, "#decline-proposal")

      assert [%{args: %{"email" => "accepted", "member_id" => member_id}}] =
               all_enqueued(worker: EmailWorker)

      assert member_id == author.id
    end

    test "declines a Proposal, even an Accepted one, and sends nothing", %{
      conn: conn,
      author: author
    } do
      proposal = proposal_fixture(author, %{state: :accepted})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      view |> element("#decline-proposal") |> render_click()

      assert has_element?(view, "#proposal-state", "Declined")
      refute has_element?(view, "#accept-proposal")
      refute has_element?(view, "#decline-proposal")
      refute_enqueued(worker: EmailWorker)
    end

    test "flashes and reloads when the author withdrew it meanwhile", %{
      conn: conn,
      author: author
    } do
      proposal = proposal_fixture(author)
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      Repo.update_all(ElixirMelbourne.Proposals.Proposal, set: [state: :withdrawn])
      html = view |> element("#accept-proposal") |> render_click()

      assert html =~ "That Proposal has moved on. Reload to see its state."
      assert has_element?(view, "#proposal-state", "Withdrawn")
      refute_enqueued(worker: EmailWorker)
    end

    test "sends a Co-host revoked mid-session home on accept", %{conn: conn, author: author} do
      proposal = proposal_fixture(author)
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      Repo.update_all(ElixirMelbourne.Accounts.Member, set: [co_host: false])
      view |> element("#accept-proposal") |> render_click()

      assert_redirect(view, ~p"/")
      assert Repo.reload!(proposal).state == :submitted
    end

    test "schedules an Accepted Proposal into an Event and links its Talk", ctx do
      %{conn: conn, author: author} = ctx
      later = event_fixture(%{title: "Later meetup"})

      sooner =
        event_fixture(%{
          title: "Sooner meetup",
          starts_at: DateTime.add(later.starts_at, -3, :day),
          ends_at: DateTime.add(later.ends_at, -3, :day)
        })

      proposal = proposal_fixture(author, %{state: :accepted})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      assert has_element?(view, "#schedule_event_id option:nth-child(1)", "Sooner meetup")
      assert has_element?(view, "#schedule_event_id option:nth-child(2)", "Later meetup")

      view
      |> form("#schedule-form", schedule: %{event_id: later.id})
      |> render_submit()

      assert has_element?(view, "#flash-info", "Scheduled into Later meetup.")
      assert has_element?(view, "#proposal-state", "Scheduled")
      refute has_element?(view, "#schedule-proposal")
      assert [talk] = ElixirMelbourne.Events.list_talks_for_event(later)
      assert has_element?(view, ~s(#proposal-talk-link[href="/talks/#{talk.id}"]))
      assert ElixirMelbourne.Events.list_talks_for_event(sooner) == []
      assert [%{args: %{"email" => "scheduled"}}] = all_enqueued(worker: EmailWorker)
    end

    test "says so when no open Event exists", %{conn: conn, author: author} do
      event_fixture(%{state: :cancelled})
      proposal = proposal_fixture(author, %{state: :accepted})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      assert has_element?(view, "#no-open-events", "No open Events to schedule into.")
      refute has_element?(view, "#schedule-proposal")
    end

    test "offers no Schedule form for a Submitted Proposal", %{conn: conn, author: author} do
      event_fixture()
      proposal = proposal_fixture(author)
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      refute has_element?(view, "#schedule-proposal")
    end

    test "offers the Schedule form again once the Talk was removed", ctx do
      %{conn: conn, author: author} = ctx
      event_fixture()
      proposal = proposal_fixture(author, %{state: :scheduled})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      assert has_element?(view, "#proposal-state", "Scheduled")
      assert has_element?(view, "#schedule-proposal")
      refute has_element?(view, "#proposal-talk-link")
    end

    test "flashes when the Event ended before scheduling", %{conn: conn, author: author} do
      event = event_fixture()
      proposal = proposal_fixture(author, %{state: :accepted})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      Repo.update_all(ElixirMelbourne.Events.Event, set: [state: :cancelled])

      view
      |> form("#schedule-form", schedule: %{event_id: event.id})
      |> render_submit()

      assert has_element?(view, "#flash-error", "That Event is no longer open. Choose another.")
      assert has_element?(view, "#proposal-state", "Accepted")
      refute_enqueued(worker: EmailWorker)
    end

    test "declines a Scheduled Proposal whose Talk was removed, and only that one", ctx do
      %{conn: conn, author: author} = ctx
      talk = talk_fixture(event_fixture())
      linked = proposal_fixture(author, %{state: :scheduled, talk_id: talk.id})
      removed = proposal_fixture(author, %{state: :scheduled})

      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{linked.id}")
      refute has_element?(view, "#decline-proposal")

      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{removed.id}")
      assert has_element?(view, "#decline-proposal")

      view |> element("#decline-proposal") |> render_click()

      assert has_element?(view, "#proposal-state", "Declined")
      refute has_element?(view, "#schedule-proposal")
    end

    test "sends a Co-host revoked mid-session home on schedule", %{conn: conn, author: author} do
      event = event_fixture()
      proposal = proposal_fixture(author, %{state: :accepted})
      {:ok, view, _html} = live(conn, ~p"/co-host/proposals/#{proposal.id}")

      Repo.update_all(ElixirMelbourne.Accounts.Member, set: [co_host: false])

      view
      |> form("#schedule-form", schedule: %{event_id: event.id})
      |> render_submit()

      assert_redirect(view, ~p"/")
      assert Repo.reload!(proposal).state == :accepted
    end
  end
end

defmodule ElixirMelbourneWeb.ProposalsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ElixirMelbourne.ProposalsFixtures

  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Proposals
  alias ElixirMelbourne.Proposals.EmailWorker
  alias ElixirMelbourne.Proposals.Proposal
  alias ElixirMelbourne.Repo

  describe "as a visitor" do
    test "is sent to sign in from every page and returns to /propose", %{conn: conn} do
      proposal = proposal_fixture(member_fixture())

      for path <- [~p"/propose", ~p"/proposals", ~p"/proposals/#{proposal.id}/edit"] do
        assert {:error, {:redirect, %{to: "/sign-in", flash: flash}}} = live(conn, path)
        assert flash["error"] == "You must sign in to access this page."
      end

      assert conn |> get(~p"/propose") |> get_session(:member_return_to) == "/propose"
    end
  end

  describe "submitting" do
    setup :register_and_log_in_member

    test "a Member submits from /propose and sees it on My proposals", ctx do
      %{conn: conn, member: member} = ctx
      co_host = member_fixture(%{co_host: true})

      {:ok, view, _html} = live(conn, ~p"/propose")

      assert has_element?(view, "a#my-proposals-link")

      {:ok, index, _html} =
        view
        |> form("#proposal-form",
          proposal: %{title: "Why GenServers", abstract: "A tour.", length: "lightning"}
        )
        |> render_submit()
        |> follow_redirect(conn, ~p"/proposals")

      assert render(index) =~ "Proposal submitted."
      assert [proposal] = Repo.all(Proposal)
      assert proposal.member_id == member.id
      assert proposal.state == :submitted
      assert has_element?(index, "#proposal-state-#{proposal.id}", "Submitted")
      assert has_element?(index, "#proposals-#{proposal.id}", "Why GenServers")
      assert [%{args: %{"member_id" => member_id}}] = all_enqueued(worker: EmailWorker)
      assert member_id == co_host.id
    end

    test "shows errors and saves nothing for an invalid Proposal", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/propose")

      html =
        view
        |> form("#proposal-form", proposal: %{title: "", abstract: "", length: ""})
        |> render_submit()

      assert html =~ "can&#39;t be blank"
      assert Repo.all(Proposal) == []
    end

    test "a Member follows the Event page prompt and submits", %{conn: conn} do
      event = event_fixture(%{state: :published})

      {:ok, event_view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert {:error, {:redirect, %{to: "/propose"}}} =
               event_view |> element("#propose-prompt a") |> render_click()

      {:ok, form_view, _html} = live(conn, ~p"/propose")

      form_view
      |> form("#proposal-form",
        proposal: %{title: "From the prompt", abstract: "Hello.", length: "full"}
      )
      |> render_submit()

      assert [%Proposal{title: "From the prompt", length: :full}] = Repo.all(Proposal)
    end
  end

  test "the Event page prompt shows to a visitor", %{conn: conn} do
    event = event_fixture(%{state: :published})

    {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

    assert has_element?(view, ~s(#propose-prompt a[href="/propose"]))
  end

  describe "My proposals" do
    setup :register_and_log_in_member

    test "is linked from the mobile menu and the profile page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, ~s(#mobile-my-proposals[href="/proposals"]))
      assert has_element?(view, ~s(a#my-proposals-link[href="/proposals"]))
    end

    test "shows the empty state with a link to propose", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/proposals")

      assert has_element?(view, "#no-proposals")
      assert has_element?(view, ~s(#no-proposals a[href="/propose"]))
    end

    test "lists only the Member's own Proposals with their state and actions", ctx do
      %{conn: conn, member: member} = ctx
      other = member_fixture()
      submitted = proposal_fixture(member, %{title: "Mine submitted"})
      accepted = proposal_fixture(member, %{title: "Mine accepted", state: :accepted})
      declined = proposal_fixture(member, %{title: "Mine declined", state: :declined})
      theirs = proposal_fixture(other, %{title: "Theirs"})

      {:ok, view, _html} = live(conn, ~p"/proposals")

      assert has_element?(view, "#proposal-state-#{submitted.id}", "Submitted")
      assert has_element?(view, "#proposal-state-#{accepted.id}", "Accepted")
      assert has_element?(view, "#proposal-state-#{declined.id}", "Declined")
      refute has_element?(view, "#proposals-#{theirs.id}")

      assert has_element?(view, "#edit-proposal-#{submitted.id}")
      assert has_element?(view, "#withdraw-proposal-#{submitted.id}")
      refute has_element?(view, "#edit-proposal-#{accepted.id}")
      assert has_element?(view, "#withdraw-proposal-#{accepted.id}")
      refute has_element?(view, "#edit-proposal-#{declined.id}")
      refute has_element?(view, "#withdraw-proposal-#{declined.id}")
    end

    test "shows a Scheduled Proposal with its Talk link and no Edit or Withdraw", ctx do
      %{conn: conn, member: member} = ctx
      talk = talk_fixture(event_fixture())
      proposal = proposal_fixture(member, %{state: :scheduled, talk_id: talk.id})

      {:ok, view, _html} = live(conn, ~p"/proposals")

      assert has_element?(view, "#proposal-state-#{proposal.id}", "Scheduled")
      assert has_element?(view, ~s(#proposal-talk-#{proposal.id}[href="/talks/#{talk.id}"]))
      refute has_element?(view, "#edit-proposal-#{proposal.id}")
      refute has_element?(view, "#withdraw-proposal-#{proposal.id}")
    end

    test "shows a Scheduled Proposal whose Talk was removed with no link and a Withdraw button",
         ctx do
      %{conn: conn, member: member} = ctx
      proposal = proposal_fixture(member, %{state: :scheduled})

      {:ok, view, _html} = live(conn, ~p"/proposals")

      assert has_element?(view, "#proposal-state-#{proposal.id}", "Scheduled")
      refute has_element?(view, "#proposal-talk-#{proposal.id}")
      refute has_element?(view, "#edit-proposal-#{proposal.id}")
      assert has_element?(view, "#withdraw-proposal-#{proposal.id}")
    end

    test "withdraws a Proposal", %{conn: conn, member: member} do
      proposal = proposal_fixture(member)

      {:ok, view, _html} = live(conn, ~p"/proposals")
      view |> element("#withdraw-proposal-#{proposal.id}") |> render_click()

      assert has_element?(view, "#proposal-state-#{proposal.id}", "Withdrawn")
      refute has_element?(view, "#withdraw-proposal-#{proposal.id}")
      assert Repo.reload!(proposal).state == :withdrawn
    end

    test "flashes and reloads when a Co-host declined it meanwhile", %{conn: conn, member: member} do
      proposal = proposal_fixture(member)
      {:ok, view, _html} = live(conn, ~p"/proposals")

      Repo.update_all(Proposal, set: [state: :declined])
      html = view |> element("#withdraw-proposal-#{proposal.id}") |> render_click()

      assert html =~ "That Proposal has moved on. Reload to see its state."
      assert has_element?(view, "#proposal-state-#{proposal.id}", "Declined")
    end

    test "edits a Submitted Proposal", %{conn: conn, member: member} do
      proposal = proposal_fixture(member, %{title: "Old title"})

      {:ok, view, _html} = live(conn, ~p"/proposals/#{proposal.id}/edit")

      {:ok, index, _html} =
        view
        |> form("#proposal-form", proposal: %{title: "New title"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/proposals")

      assert has_element?(index, "#proposals-#{proposal.id}", "New title")
      assert Repo.reload!(proposal).title == "New title"
    end

    test "refuses an edit saved after a Co-host accepted the Proposal", ctx do
      %{conn: conn, member: member} = ctx
      proposal = proposal_fixture(member, %{title: "Old title"})
      {:ok, view, _html} = live(conn, ~p"/proposals/#{proposal.id}/edit")

      Repo.update_all(Proposal, set: [state: :accepted])

      {:ok, _index, html} =
        view
        |> form("#proposal-form", proposal: %{title: "New title"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/proposals")

      assert html =~ "That Proposal has moved on. Reload to see its state."
      assert Repo.reload!(proposal).title == "Old title"
    end

    test "sends the author away from the edit page of a Proposal that is not Submitted", ctx do
      %{conn: conn, member: member} = ctx

      for state <- [:accepted, :declined, :withdrawn, :scheduled] do
        proposal = proposal_fixture(member, %{state: state})

        assert {:error, {:live_redirect, %{to: "/proposals", flash: flash}}} =
                 live(conn, ~p"/proposals/#{proposal.id}/edit")

        assert flash["error"] == "Only Submitted Proposals can be edited."
      end
    end

    test "gives another Member and a Co-host who is not the author no edit page", ctx do
      %{conn: conn} = ctx
      proposal = proposal_fixture(member_fixture())
      co_host_conn = log_in_member(build_conn(), member_fixture(%{co_host: true}))

      for conn <- [conn, co_host_conn] do
        assert_raise Ecto.NoResultsError, fn ->
          live(conn, ~p"/proposals/#{proposal.id}/edit")
        end
      end
    end

    test "never shows Co-host notes", %{conn: conn, member: member} do
      secret = "distinct-secret-notes"
      proposal = proposal_fixture(member)
      co_host = Scope.for_member(member_fixture(%{co_host: true}))
      {:ok, _} = Proposals.update_notes(co_host, proposal, %{"notes" => secret})

      {:ok, index, _html} = live(conn, ~p"/proposals")
      refute render(index) =~ secret

      {:ok, edit, _html} = live(conn, ~p"/proposals/#{proposal.id}/edit")
      refute render(edit) =~ secret
    end
  end
end

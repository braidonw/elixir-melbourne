defmodule ElixirMelbourneWeb.CoHost.TalksLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Repo

  describe "access" do
    setup do
      event = event_fixture()
      %{event: event, talk: talk_fixture(event)}
    end

    test "sends a visitor to sign in", %{conn: conn, event: event, talk: talk} do
      for path <- paths(event, talk) do
        assert {:error, {:redirect, %{to: "/sign-in", flash: flash}}} = live(conn, path)
        assert flash["error"] == "You must sign in to access this page."
      end
    end

    test "sends a signed-in non-Co-host home", %{conn: conn, event: event, talk: talk} do
      conn = log_in_member(conn, member_fixture())

      for path <- paths(event, talk) do
        assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, path)
        assert flash["error"] == "Only Co-hosts can open that page."
      end
    end

    defp paths(event, talk) do
      [~p"/co-host/events/#{event.id}/talks/new", ~p"/co-host/talks/#{talk.id}/edit"]
    end
  end

  describe "as a Co-host" do
    setup %{conn: conn} do
      co_host = member_fixture(%{co_host: true})
      %{conn: log_in_member(conn, co_host), event: event_fixture(%{title: "November meetup"})}
    end

    test "adds a Talk with two Speakers, edits it, removes a Speaker, then removes the Talk",
         ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})

      {:ok, show, _html} = live(conn, ~p"/co-host/events/#{event.id}")
      assert has_element?(show, "#talks-empty")

      {:ok, form_view, _html} =
        show |> element("#add-talk") |> render_click() |> follow_redirect(conn)

      assert has_element?(form_view, "#speaker-0")
      refute has_element?(form_view, "#speaker-1")

      form_view
      |> form("#talk-form")
      |> render_change(%{talk: %{speakers_sort: ["0", "new"]}})

      assert has_element?(form_view, "#speaker-1")

      form_view
      |> form("#talk-form", talk: %{speakers: %{"1" => %{kind: "guest"}}})
      |> render_change()

      {:ok, show, _html} =
        form_view
        |> form("#talk-form",
          talk: %{
            title: "Supervision trees",
            abstract: "Let it crash.",
            length: "lightning",
            speakers: %{
              "1" => %{name: "Grace Hopper", link_url: "https://example.com/grace"}
            }
          }
        )
        |> render_submit(%{talk: %{speakers: %{"0" => %{member_id: ada.id}}}})
        |> follow_redirect(conn)

      assert has_element?(show, "#flash-info", "Talk added.")
      talk = Repo.get_by!(Talk, title: "Supervision trees")
      assert talk.event_id == event.id

      assert has_element?(show, "#talk-title-#{talk.id}", "Supervision trees")
      assert has_element?(show, "#talk-length-#{talk.id}", "Lightning")
      assert has_element?(show, "#talk-speakers-#{talk.id}", "Ada Lovelace, Grace Hopper")

      {:ok, form_view, _html} =
        show |> element("#edit-talk-#{talk.id}") |> render_click() |> follow_redirect(conn)

      assert has_element?(form_view, ~s(#talk_title[value="Supervision trees"]))
      assert has_element?(form_view, "#speaker-1")

      form_view
      |> form("#talk-form")
      |> render_change(%{talk: %{speakers_drop: ["1"]}})

      refute has_element?(form_view, "#speaker-1")

      {:ok, show, _html} =
        form_view
        |> form("#talk-form", talk: %{title: "Renamed", length: "full"})
        |> render_submit(%{talk: %{speakers_drop: ["1"]}})
        |> follow_redirect(conn)

      assert has_element?(show, "#flash-info", "Talk updated.")
      assert has_element?(show, "#talk-title-#{talk.id}", "Renamed")
      assert has_element?(show, "#talk-length-#{talk.id}", "Full")
      assert has_element?(show, "#talk-speakers-#{talk.id}", "Ada Lovelace")
      refute has_element?(show, "#talk-speakers-#{talk.id}", "Grace Hopper")

      assert has_element?(show, "#remove-talk-#{talk.id}[data-confirm]")
      show |> element("#remove-talk-#{talk.id}") |> render_click()

      refute has_element?(show, "#talk-title-#{talk.id}")
      assert Repo.get(Talk, talk.id) == nil
      assert Repo.aggregate(Speaker, :count) == 0
    end

    test "renames a guest Speaker left by a Former Member to Former Member", ctx do
      %{conn: conn, event: event} = ctx
      member = member_fixture(%{display_name: "Ada Lovelace"})
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: member.id}]})
      {:ok, _} = Accounts.leave(Scope.for_member(member))

      {:ok, form_view, _html} = live(conn, ~p"/co-host/talks/#{talk.id}/edit")
      assert has_element?(form_view, ~s(#speaker-0 input[value="Ada Lovelace"]))

      {:ok, show, _html} =
        form_view
        |> form("#talk-form", talk: %{speakers: %{"0" => %{name: "Former Member"}}})
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(show, "#talk-speakers-#{talk.id}", "Former Member")
      refute has_element?(show, "#talk-speakers-#{talk.id}", "Ada Lovelace")
    end

    test "removing every Speaker shows the error and leaves the Talk unchanged", ctx do
      %{conn: conn, event: event} = ctx
      talk = talk_fixture(event, %{title: "Original"})

      {:ok, form_view, _html} = live(conn, ~p"/co-host/talks/#{talk.id}/edit")

      form_view
      |> form("#talk-form", talk: %{title: "Changed"})
      |> render_submit(%{talk: %{speakers_drop: ["0"]}})

      assert has_element?(form_view, "#speakers", "can't be blank")
      assert Repo.get!(Talk, talk.id).title == "Original"
      assert Repo.aggregate(Speaker, :count) == 1
    end

    test "dropping every Speaker then submitting the form as the browser sends it shows the error",
         ctx do
      %{conn: conn, event: event} = ctx
      talk = talk_fixture(event, %{title: "Original"})

      {:ok, form_view, _html} = live(conn, ~p"/co-host/talks/#{talk.id}/edit")

      form_view |> form("#talk-form") |> render_change(%{talk: %{speakers_drop: ["0"]}})
      refute has_element?(form_view, "#speaker-0")

      form_view |> form("#talk-form", talk: %{title: "Changed"}) |> render_submit()

      assert has_element?(form_view, "#speakers", "can't be blank")
      assert Repo.get!(Talk, talk.id).title == "Original"
      assert Repo.aggregate(Speaker, :count) == 1
    end

    test "shows an error for a Member row with no Member", %{conn: conn, event: event} do
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view
      |> form("#talk-form",
        talk: %{title: "T", abstract: "A", length: "full", speakers: %{"0" => %{member_id: ""}}}
      )
      |> render_submit()

      assert has_element?(form_view, "#speaker-0", "choose a Member")
      assert Repo.aggregate(Talk, :count) == 0
    end

    test "shows a guest name error", %{conn: conn, event: event} do
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view
      |> form("#talk-form", talk: %{speakers: %{"0" => %{kind: "guest"}}})
      |> render_change()

      form_view
      |> form("#talk-form",
        talk: %{title: "T", abstract: "A", length: "full", speakers: %{"0" => %{name: ""}}}
      )
      |> render_submit()

      assert has_element?(form_view, "#speaker-0", "can't be blank")
      assert Repo.aggregate(Talk, :count) == 0
    end

    test "a new Talk starts with one Member row and no guest fields", ctx do
      %{conn: conn, event: event} = ctx
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      assert has_element?(form_view, "#speaker-kind-0-member[checked]")
      assert has_element?(form_view, "#speaker-search-0")
      refute has_element?(form_view, "#speaker-0 input[name$='[name]']")
      refute has_element?(form_view, "#speaker-0 input[name$='[link_url]']")
    end

    test "searches for a Member, chooses them, changes the choice and saves", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      member_fixture(%{display_name: "Grace Hopper"})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      search(form_view, 0, "love")

      assert has_element?(form_view, "#speaker-result-0-#{ada.id}", "Ada Lovelace")
      refute has_element?(form_view, "#speaker-results-0", "Grace Hopper")

      choose(form_view, 0, ada.id)

      assert has_element?(form_view, "#speaker-chosen-0", "Ada Lovelace")
      refute has_element?(form_view, "#speaker-search-0")
      refute has_element?(form_view, "#speaker-results-0")

      choose(form_view, 0, "")

      assert has_element?(form_view, "#speaker-search-0")
      refute has_element?(form_view, "#speaker-chosen-0")

      choose(form_view, 0, ada.id)

      {:ok, show, _html} =
        form_view
        |> form("#talk-form", talk: %{title: "T", abstract: "A", length: "full"})
        |> render_submit()
        |> follow_redirect(conn)

      talk = Repo.get_by!(Talk, title: "T")
      assert has_element?(show, "#talk-speakers-#{talk.id}", "Ada Lovelace")
      assert [%Speaker{member_id: member_id, name: nil}] = Repo.all(Speaker)
      assert member_id == ada.id
    end

    test "shows a message when a search finds no Member", ctx do
      %{conn: conn, event: event} = ctx
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      search(form_view, 0, "nobody")
      assert has_element?(form_view, "#speaker-no-results-0")

      search(form_view, 0, "")
      refute has_element?(form_view, "#speaker-results-0")
    end

    test "switching a row to Guest swaps the search for the guest fields and saves a guest",
         ctx do
      %{conn: conn, event: event} = ctx
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view
      |> form("#talk-form", talk: %{speakers: %{"0" => %{kind: "guest"}}})
      |> render_change()

      refute has_element?(form_view, "#speaker-search-0")
      assert has_element?(form_view, "#speaker-0 input[name$='[name]']")
      assert has_element?(form_view, "#speaker-0 input[name$='[link_url]']")

      {:ok, _show, _html} =
        form_view
        |> form("#talk-form",
          talk: %{
            title: "T",
            abstract: "A",
            length: "full",
            speakers: %{"0" => %{name: "Grace Hopper"}}
          }
        )
        |> render_submit()
        |> follow_redirect(conn)

      assert [%Speaker{member_id: nil, name: "Grace Hopper"}] = Repo.all(Speaker)

      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view
      |> form("#talk-form", talk: %{speakers: %{"0" => %{kind: "guest"}}})
      |> render_change()

      form_view
      |> form("#talk-form", talk: %{speakers: %{"0" => %{kind: "member"}}})
      |> render_change()

      assert has_element?(form_view, "#speaker-search-0")
      refute has_element?(form_view, "#speaker-0 input[name$='[name]']")
    end

    test "clearing a linked Speaker on the edit form shows the search again", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: ada.id}]})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/talks/#{talk.id}/edit")

      choose(form_view, 0, "")

      assert has_element?(form_view, "#speaker-search-0")
      refute has_element?(form_view, "#speaker-chosen-0")
    end

    test "a Member id never searched for shows its name, as on form recovery", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      choose(form_view, 0, ada.id)

      assert has_element?(form_view, "#speaker-chosen-0", "Ada Lovelace")
    end

    test "an unconfirmed or unknown Member id shows the error and the search", ctx do
      %{conn: conn, event: event} = ctx
      unconfirmed = member_fixture(%{confirmed_at: nil})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      for bad <- [unconfirmed.id, unconfirmed.id + 1000, "abc"] do
        choose(form_view, 0, bad)

        assert has_element?(form_view, "#speaker-member-error-0", "choose a Member")
        assert has_element?(form_view, "#speaker-search-0[aria-invalid][aria-describedby]")
        refute has_element?(form_view, "#speaker-chosen-0")
      end
    end

    test "a pristine Member row shows no error while validating", ctx do
      %{conn: conn, event: event} = ctx
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view |> form("#talk-form", talk: %{title: "T"}) |> render_change()

      refute has_element?(form_view, "#speaker-member-error-0")
    end

    test "adding or removing a row closes the result list", ctx do
      %{conn: conn, event: event} = ctx
      member_fixture(%{display_name: "Ada Lovelace"})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      search(form_view, 0, "ada")
      assert has_element?(form_view, "#speaker-results-0")
      form_view |> form("#talk-form") |> render_change(%{talk: %{speakers_sort: ["0", "new"]}})
      refute has_element?(form_view, "#speaker-results-0")
      refute has_element?(form_view, "#speaker-results-1")

      search(form_view, 1, "ada")
      assert has_element?(form_view, "#speaker-results-1")
      form_view |> form("#talk-form") |> render_change(%{talk: %{speakers_drop: ["0"]}})
      refute has_element?(form_view, "#speaker-results-0")
    end

    test "result and Change buttons post the Member id for their row", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      search(form_view, 0, "ada")

      assert has_element?(
               form_view,
               ~s(#speaker-result-0-#{ada.id} button[name="talk[speakers][0][member_id]"][value="#{ada.id}"])
             )

      choose(form_view, 0, ada.id)

      assert has_element?(
               form_view,
               ~s(#speaker-clear-0[name="talk[speakers][0][member_id]"][value=""][aria-label="Change Speaker, currently Ada Lovelace"])
             )

      assert has_element?(form_view, "#speaker-0 fieldset legend", "Speaker 1")
    end

    test "a search result applies to the right row after removing a row", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      {:ok, form_view, _html} = live(conn, ~p"/co-host/events/#{event.id}/talks/new")

      form_view |> form("#talk-form") |> render_change(%{talk: %{speakers_sort: ["0", "new"]}})

      form_view
      |> form("#talk-form", talk: %{speakers: %{"0" => %{kind: "guest"}}})
      |> render_change()

      form_view |> form("#talk-form") |> render_change(%{talk: %{speakers_drop: ["0"]}})

      refute has_element?(form_view, "#speaker-1")
      refute has_element?(form_view, "#speaker-0 input[name$='[name]']")

      search(form_view, 0, "ada")
      choose(form_view, 0, ada.id)

      assert has_element?(form_view, "#speaker-chosen-0", "Ada Lovelace")
    end

    test "the edit form opens a linked Speaker as a Member and a guest as a guest", ctx do
      %{conn: conn, event: event} = ctx
      ada = member_fixture(%{display_name: "Ada Lovelace"})

      talk =
        talk_fixture(event, %{
          speakers: [%Speaker{member_id: ada.id}, %Speaker{name: "Grace Hopper"}]
        })

      {:ok, form_view, _html} = live(conn, ~p"/co-host/talks/#{talk.id}/edit")

      assert has_element?(form_view, "#speaker-kind-0-member[checked]")
      assert has_element?(form_view, "#speaker-chosen-0", "Ada Lovelace")
      assert has_element?(form_view, "#speaker-kind-1-guest[checked]")
      assert has_element?(form_view, ~s(#speaker-1 input[value="Grace Hopper"]))
      refute has_element?(form_view, "#speaker-search-1")
    end

    defp search(view, index, query) do
      view
      |> element("#speaker-search-#{index}")
      |> render_change(%{
        "_target" => ["talk", "speakers", "#{index}", "member_query"],
        "talk" => %{"speakers" => %{"#{index}" => %{"member_query" => query}}}
      })
    end

    defp choose(view, index, member_id) do
      view
      |> form("#talk-form")
      |> render_change(%{talk: %{speakers: %{"#{index}" => %{member_id: member_id}}}})
    end
  end
end

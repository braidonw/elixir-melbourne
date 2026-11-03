defmodule ElixirMelbourneWeb.TalksLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Events.Speaker

  defp published_event(attrs \\ %{}) do
    event_fixture(Map.put(attrs, :state, :published))
  end

  describe "index" do
    test "shows the empty state", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/talks")

      assert has_element?(view, "h1", "Talks")
      assert has_element?(view, "#no-talks")
    end

    test "lists archive Talks with Event and Speakers, not Draft Event Talks", %{conn: conn} do
      event =
        published_event(%{
          title: "November meetup",
          starts_at: ~U[2026-11-18 07:00:00Z],
          ends_at: ~U[2026-11-18 10:00:00Z]
        })

      draft = event_fixture(%{title: "Secret"})
      member = member_fixture(%{display_name: "Ada Lovelace"})

      talk =
        talk_fixture(event, %{
          title: "Supervision trees",
          length: :lightning,
          speakers: [%Speaker{member_id: member.id}, %Speaker{name: "Grace Hopper"}]
        })

      hidden = talk_fixture(draft)

      {:ok, view, _html} = live(conn, ~p"/talks")

      assert has_element?(
               view,
               ~s(#talk-card-#{talk.id}[href="/talks/#{talk.id}"]),
               "Supervision trees"
             )

      assert has_element?(view, "#talk-card-length-#{talk.id}", "Lightning")
      assert has_element?(view, "#talk-card-speakers-#{talk.id}", "Ada Lovelace, Grace Hopper")
      assert has_element?(view, "#talk-card-#{talk.id}", "November meetup")
      assert has_element?(view, "#talk-card-#{talk.id}", "18 November 2026")
      refute has_element?(view, "#talk-card-#{hidden.id}")
      refute has_element?(view, "#no-talks")
    end

    test "a card links to the Talk page", %{conn: conn} do
      talk = talk_fixture(published_event())

      {:ok, view, _html} = live(conn, ~p"/talks")

      {:ok, show, _html} =
        view |> element("#talk-card-#{talk.id}") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#talk-title", talk.title)
    end
  end

  describe "show" do
    test "shows the Talk, its Speakers, abstract, Event link and the other Talks", %{conn: conn} do
      event = published_event(%{title: "November meetup"})
      member = member_fixture(%{display_name: "Ada Lovelace"})

      talk =
        talk_fixture(event, %{
          title: "Supervision trees",
          abstract: "Let it crash.",
          length: :full,
          speakers: [
            %Speaker{member_id: member.id},
            %Speaker{name: "Grace Hopper", link_url: "https://example.com/grace"}
          ]
        })

      sibling = talk_fixture(event, %{title: "Pattern matching"})
      elsewhere = talk_fixture(published_event(), %{title: "Elsewhere"})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-title", "Supervision trees")
      assert has_element?(view, "#talk-length", "Full")
      assert has_element?(view, "#talk-speakers", "Ada Lovelace")

      assert has_element?(
               view,
               ~s(#talk-speakers a[href="https://example.com/grace"]),
               "Grace Hopper"
             )

      assert has_element?(view, "#talk-abstract", "Let it crash.")

      assert has_element?(
               view,
               ~s(#talk-event-link[href="/events/#{event.id}"]),
               "November meetup"
             )

      assert has_element?(view, "#other-talk-link-#{sibling.id}", "Pattern matching")
      refute has_element?(view, "#other-talk-link-#{talk.id}")
      refute has_element?(view, "#other-talk-link-#{elsewhere.id}")
      refute has_element?(view, "#talk-draft-badge")
    end

    test "hides the other Talks section when the Event has one Talk", %{conn: conn} do
      talk = talk_fixture(published_event())

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      refute has_element?(view, "#other-talks")
    end

    test "a guest whose stored link is not https is not linked", %{conn: conn} do
      talk =
        talk_fixture(published_event(), %{
          speakers: [%Speaker{name: "Grace Hopper", link_url: "javascript:alert(1)"}]
        })

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-speakers", "Grace Hopper")
      refute has_element?(view, "#talk-speakers a")
    end

    test "a guest without a link is not linked", %{conn: conn} do
      talk = talk_fixture(published_event(), %{speakers: [%Speaker{name: "Grace Hopper"}]})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-speakers", "Grace Hopper")
      refute has_element?(view, "#talk-speakers a")
    end

    test "a Talk on a Draft Event is a 404 for a visitor and a non-Co-host Member", %{conn: conn} do
      talk = talk_fixture(event_fixture())

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/#{talk.id}") end

      member_conn = log_in_member(conn, member_fixture())
      assert_raise Ecto.NoResultsError, fn -> live(member_conn, ~p"/talks/#{talk.id}") end
    end

    test "a Co-host sees a Talk on a Draft Event with its badge", %{conn: conn} do
      talk = talk_fixture(event_fixture(), %{title: "Work in progress"})
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-title", "Work in progress")
      assert has_element?(view, "#talk-draft-badge", "Draft")
    end

    test "an unknown id is a 404", %{conn: conn} do
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/999999") end
    end
  end
end

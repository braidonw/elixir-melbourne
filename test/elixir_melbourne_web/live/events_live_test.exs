defmodule ElixirMelbourneWeb.EventsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  defp upcoming(attrs \\ %{}), do: published_in(7, attrs)
  defp past(attrs), do: published_in(-7, attrs)

  defp published_in(days, attrs) do
    starts_at = DateTime.add(DateTime.utc_now(:second), days, :day)
    attrs = Map.merge(%{starts_at: starts_at, ends_at: DateTime.add(starts_at, 3, :hour)}, attrs)

    event_fixture(Map.put(attrs, :state, :published))
  end

  defp draft_in(days, attrs) do
    starts_at = DateTime.add(DateTime.utc_now(:second), days, :day)
    attrs = Map.merge(%{starts_at: starts_at, ends_at: DateTime.add(starts_at, 3, :hour)}, attrs)

    event_fixture(attrs)
  end

  describe "home" do
    test "shows the empty state without a Next Event", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "h1#welcome")
      assert has_element?(view, "#next-event-empty")
      refute has_element?(view, "#next-event")
      refute has_element?(view, "#other-events")
    end

    test "shows the Next Event as the hero and the others as cards", %{conn: conn} do
      venue = venue_fixture(%{name: "Fed Square Hub"})
      next = upcoming(%{title: "November meetup", venue_id: venue.id})

      later =
        upcoming(%{
          title: "December social",
          starts_at: DateTime.add(next.starts_at, 30, :day),
          ends_at: DateTime.add(next.ends_at, 30, :day)
        })

      old = past(%{title: "Old meetup"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event h1", "November meetup")
      assert has_element?(view, "h2#welcome")
      assert has_element?(view, ~s(#all-events-link[href="/events"]))
      assert has_element?(view, "#next-event", "Fed Square Hub")
      assert has_element?(view, ~s(#next-event-link[href="/events/#{next.id}"]))
      refute has_element?(view, "#next-event-empty")
      assert has_element?(view, "#other-events #event-card-#{later.id}", "December social")
      refute has_element?(view, "#other-events #event-card-#{next.id}")
      refute has_element?(view, "#event-card-#{old.id}")
    end

    test "shows no cards when the Next Event is the only Upcoming Event", %{conn: conn} do
      upcoming()

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event")
      refute has_element?(view, "#other-events")
    end

    test "a Draft is not shown", %{conn: conn} do
      draft = draft_in(7, %{title: "Secret draft"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-empty")
      refute has_element?(view, "#event-card-#{draft.id}")
    end

    test "a Draft is not shown to a signed-in non-Co-host Member", %{conn: conn} do
      draft = draft_in(7, %{title: "Secret draft"})
      conn = log_in_member(conn, member_fixture())

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-empty")
      refute has_element?(view, "#event-card-#{draft.id}")
    end

    test "a Draft that starts before a Published Event is not the hero", %{conn: conn} do
      draft = draft_in(3, %{title: "Secret draft"})
      published = upcoming(%{title: "Public meetup"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event h1", published.title)
      assert has_element?(view, ~s(#next-event-link[href="/events/#{published.id}"]))
      refute has_element?(view, "#event-card-#{draft.id}")
      refute has_element?(view, "#other-events")
    end
  end

  describe "index" do
    test "shows empty states", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/events")

      assert has_element?(view, "h1", "Events")
      assert has_element?(view, "#no-upcoming-events")
      assert has_element?(view, "#no-past-events")
    end

    test "lists Upcoming and Past Events in their sections without Drafts", %{conn: conn} do
      up = upcoming(%{title: "Coming soon"})
      old = past(%{title: "Already happened"})

      draft = draft_in(3, %{title: "Hidden draft"})

      {:ok, view, _html} = live(conn, ~p"/events")

      assert has_element?(view, "#upcoming-events #event-card-#{up.id}", "Coming soon")
      assert has_element?(view, "#past-events #event-card-#{old.id}", "Already happened")
      refute has_element?(view, "#upcoming-events #event-card-#{old.id}")
      refute has_element?(view, "#no-upcoming-events")
      refute has_element?(view, "#no-past-events")
      refute has_element?(view, "#event-card-#{draft.id}")
    end

    test "a signed-in non-Co-host Member does not see a Draft", %{conn: conn} do
      draft = draft_in(3, %{title: "Hidden draft"})
      conn = log_in_member(conn, member_fixture())

      {:ok, view, _html} = live(conn, ~p"/events")

      refute has_element?(view, "#event-card-#{draft.id}")
      assert has_element?(view, "#no-upcoming-events")
    end

    test "a card links to the Event page", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events")

      {:ok, show, _html} =
        view |> element("#event-card-#{event.id}") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#event-title", event.title)
    end
  end

  describe "show" do
    test "shows the Event, Venue details and the stream link", %{conn: conn} do
      venue =
        venue_fixture(%{
          name: "Fed Square Hub",
          address: "Federation Square",
          access_notes: "Take the lift.",
          map_url: "https://maps.example.com/fed"
        })

      event =
        event_fixture(%{
          state: :published,
          title: "November meetup",
          description: "Talks and pizza.",
          stream_url: "https://stream.example.com/live",
          venue_id: venue.id,
          starts_at: ~U[2026-11-18 07:00:00Z],
          ends_at: ~U[2026-11-18 10:00:00Z]
        })

      {:ok, view, _html} = live(conn, ~p"/events/#{event.id}")

      assert has_element?(view, "#event-title", "November meetup")
      assert has_element?(view, "#event-when", "Wednesday 18 November 2026, 6:00pm to 9:00pm")
      assert has_element?(view, "#event-description", "Talks and pizza.")
      assert has_element?(view, "#event-venue", "Fed Square Hub")
      assert has_element?(view, "#event-venue", "Federation Square")
      assert has_element?(view, "#event-venue", "Take the lift.")
      assert has_element?(view, ~s(#event-map[href="https://maps.example.com/fed"]), "Map")

      assert has_element?(
               view,
               ~s(#event-stream[href="https://stream.example.com/live"]),
               "Watch the stream"
             )

      assert has_element?(view, ~s(a[href="/code-of-conduct"]))
      assert has_element?(view, ~s(#event-all-events[href="/events"]), "All Events")
      refute has_element?(view, "#event-draft-badge")
    end

    test "omits the stream link, map link and access notes when unset", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events/#{event.id}")

      refute has_element?(view, "#event-stream")
      refute has_element?(view, "#event-map")
      refute has_element?(view, "#event-venue", "Getting in")
    end

    test "a Past Event is still shown", %{conn: conn} do
      event = past(%{title: "Already happened"})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.id}")

      assert has_element?(view, "#event-title", "Already happened")
    end

    test "a Draft is a 404 for a visitor and a non-Co-host Member", %{conn: conn} do
      draft = event_fixture()

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/#{draft.id}") end

      member_conn = log_in_member(conn, member_fixture())
      assert_raise Ecto.NoResultsError, fn -> live(member_conn, ~p"/events/#{draft.id}") end
    end

    test "a Co-host sees a Draft with its badge", %{conn: conn} do
      draft = event_fixture(%{title: "Work in progress"})
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/events/#{draft.id}")

      assert has_element?(view, "#event-title", "Work in progress")
      assert has_element?(view, "#event-draft-badge", "Draft")
    end

    test "an unknown id is a 404", %{conn: conn} do
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/999999") end
    end
  end

  describe "Co-host Event page" do
    test "links to the public page", %{conn: conn} do
      event = event_fixture()
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      assert has_element?(view, ~s(#view-public-page[href="/events/#{event.id}"]))
    end
  end
end

defmodule ElixirMelbourneWeb.CoHost.EventsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Ecto.Query
  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourne.Repo

  describe "access" do
    setup do
      %{event: event_fixture(), venue: venue_fixture()}
    end

    test "sends a visitor to sign in", %{conn: conn, event: event, venue: venue} do
      for path <- paths(event, venue) do
        assert {:error, {:redirect, %{to: "/sign-in", flash: flash}}} = live(conn, path)
        assert flash["error"] == "You must sign in to access this page."
      end
    end

    test "sends a signed-in non-Co-host home", %{conn: conn, event: event, venue: venue} do
      conn = log_in_member(conn, member_fixture())

      for path <- paths(event, venue) do
        assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, path)
        assert flash["error"] == "Only Co-hosts can open that page."
      end
    end

    defp paths(event, venue) do
      [
        ~p"/co-host/venues",
        ~p"/co-host/venues/new",
        ~p"/co-host/venues/#{venue.id}/edit",
        ~p"/co-host/events",
        ~p"/co-host/events/new",
        ~p"/co-host/events/#{event.id}",
        ~p"/co-host/events/#{event.id}/edit"
      ]
    end
  end

  describe "as a Co-host" do
    setup %{conn: conn} do
      co_host = member_fixture(%{co_host: true})
      %{conn: log_in_member(conn, co_host), co_host: co_host}
    end

    test "every page links the Events, Venues and Members tabs", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/co-host/venues")

      assert has_element?(view, ~s(nav[aria-label="Co-host"] a[href="/co-host/events"]), "Events")
      assert has_element?(view, ~s(nav[aria-label="Co-host"] a[href="/co-host/venues"]), "Venues")

      assert has_element?(
               view,
               ~s(nav[aria-label="Co-host"] a[href="/co-host/members"]),
               "Members"
             )
    end

    test "creates a Venue and lists it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/co-host/venues/new")

      view
      |> form("#venue-form", venue: %{name: "", address: ""})
      |> render_change()

      assert has_element?(view, "#venue-form", "can't be blank")

      {:ok, index, _html} =
        view
        |> form("#venue-form",
          venue: %{
            name: "Fed Square Hub",
            address: "Federation Square, Melbourne",
            access_notes: "Level 2, take the lift.",
            map_url: "https://maps.example.com/fed"
          }
        )
        |> render_submit()
        |> follow_redirect(conn, ~p"/co-host/venues")

      assert has_element?(index, "#flash-info", "Venue created.")
      assert has_element?(index, "#venues td", "Fed Square Hub")
      assert has_element?(index, "#venues td", "Federation Square, Melbourne")

      venue = Repo.get_by!(Venue, name: "Fed Square Hub")
      assert venue.map_url == "https://maps.example.com/fed"
    end

    test "rejects a non-https map link", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/co-host/venues/new")

      view
      |> form("#venue-form",
        venue: %{name: "V", address: "A", map_url: "http://maps.example.com"}
      )
      |> render_submit()

      assert has_element?(view, "#venue-form", "must be an https link")
      assert Repo.aggregate(Venue, :count) == 0
    end

    test "edits a Venue", %{conn: conn} do
      venue = venue_fixture(%{name: "Old name"})
      {:ok, index, _html} = live(conn, ~p"/co-host/venues")

      {:ok, form_view, _html} =
        index |> element("#edit-venue-#{venue.id}") |> render_click() |> follow_redirect(conn)

      {:ok, index, _html} =
        form_view
        |> form("#venue-form", venue: %{name: "New name"})
        |> render_submit()
        |> follow_redirect(conn, ~p"/co-host/venues")

      assert has_element?(index, "#flash-info", "Venue updated.")
      assert has_element?(index, "#venues td", "New name")
      refute has_element?(index, "#venues td", "Old name")
    end

    test "creates a Draft Event, edits it, Publishes it and edits it again", %{conn: conn} do
      venue = venue_fixture(%{name: "Fed Square Hub"})

      {:ok, view, _html} = live(conn, ~p"/co-host/events/new")
      assert has_element?(view, "label", "Date")
      assert has_element?(view, "label", "Starts (Melbourne time)")
      assert has_element?(view, "label", "Ends (Melbourne time)")
      assert has_element?(view, ~s(#event_date_local[type=date]))
      refute has_element?(view, "#event_date_local[value]")
      assert has_element?(view, ~s(#event_starts_time_local[type=time][value="18:00:00"]))
      assert has_element?(view, ~s(#event_ends_time_local[type=time][value="20:30:00"]))

      {:ok, show, _html} =
        view
        |> form("#event-form",
          event: %{
            title: "November meetup",
            description: "Talks and pizza.\nBring a friend.",
            date_local: "2026-11-18",
            starts_time_local: "18:00",
            ends_time_local: "21:00",
            venue_id: venue.id
          }
        )
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(show, "#flash-info", "Draft created.")
      event = Repo.get_by!(Event, title: "November meetup")
      assert event.state == :draft
      assert event.starts_at == ~U[2026-11-18 07:00:00Z]

      assert has_element?(show, "#event-title", "November meetup")
      assert has_element?(show, "#event-state", "Draft")
      assert has_element?(show, "#event-when", "Wednesday 18 November 2026, 6:00pm to 9:00pm")
      assert has_element?(show, "#event-venue", "Fed Square Hub")
      refute has_element?(show, "#event-published-at")

      {:ok, form_view, _html} =
        show |> element("#edit-event") |> render_click() |> follow_redirect(conn)

      assert has_element?(form_view, ~s(#event_date_local[value="2026-11-18"]))
      assert has_element?(form_view, ~s(#event_starts_time_local[value="18:00:00"]))
      assert has_element?(form_view, ~s(#event_ends_time_local[value="21:00:00"]))

      {:ok, show, _html} =
        form_view
        |> form("#event-form", event: %{title: "Renamed meetup", ends_time_local: "22:00"})
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(show, "#flash-info", "Event updated.")
      assert has_element?(show, "#event-title", "Renamed meetup")
      assert has_element?(show, "#event-when", "6:00pm to 10:00pm")

      assert has_element?(show, "#publish-event[data-confirm]", "Publish")
      show |> element("#publish-event") |> render_click()

      assert has_element?(show, "#event-state", "Published")
      assert has_element?(show, "#event-published-at")
      refute has_element?(show, "#publish-event")
      assert Repo.get!(Event, event.id).state == :published

      {:ok, form_view, _html} =
        show |> element("#edit-event") |> render_click() |> follow_redirect(conn)

      {:ok, show, _html} =
        form_view
        |> form("#event-form", event: %{title: "Renamed again"})
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(show, "#event-title", "Renamed again")
      assert has_element?(show, "#event-state", "Published")
    end

    test "saving a new Event with only the date picked creates 6:00pm to 8:30pm", %{conn: conn} do
      venue = venue_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/events/new")

      view
      |> form("#event-form",
        event: %{
          title: "Default times",
          description: "D",
          date_local: "2026-11-18",
          venue_id: venue.id
        }
      )
      |> render_submit()

      event = Repo.get_by!(Event, title: "Default times")
      assert event.starts_at == ~U[2026-11-18 07:00:00Z]
      assert event.ends_at == ~U[2026-11-18 09:30:00Z]
    end

    test "changing the date on edit moves both times", %{conn: conn} do
      event =
        event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z], ends_at: ~U[2026-11-18 10:00:00Z]})

      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}/edit")

      view |> form("#event-form", event: %{date_local: "2026-11-25"}) |> render_submit()

      moved = Repo.get!(Event, event.id)
      assert moved.starts_at == ~U[2026-11-25 07:00:00Z]
      assert moved.ends_at == ~U[2026-11-25 10:00:00Z]
    end

    test "shows field errors for a bad Event", %{conn: conn} do
      venue = venue_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/events/new")

      view
      |> form("#event-form",
        event: %{
          title: "T",
          description: "D",
          date_local: "2026-10-04",
          starts_time_local: "02:30",
          ends_time_local: "05:00",
          venue_id: venue.id
        }
      )
      |> render_submit()

      assert has_element?(
               view,
               "#event-form",
               "falls in a daylight saving change, pick another time"
             )

      assert Repo.aggregate(Event, :count) == 0
    end

    test "the new Event form generates a blank slug from the date", %{conn: conn} do
      venue = venue_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/events/new")

      assert has_element?(view, "label", "URL slug")
      assert has_element?(view, "#slug-hint", "generated from the start month")

      view |> form("#event-form", event: %{title: "T", slug: ""}) |> render_change()
      assert has_element?(view, "#slug-hint", "generated from the start month")

      {:ok, show, _html} =
        view
        |> form("#event-form",
          event: %{
            title: "November meetup",
            description: "D",
            date_local: "2026-11-18",
            venue_id: venue.id
          }
        )
        |> render_submit()
        |> follow_redirect(conn)

      assert has_element?(show, "#view-public-page[href=\"/events/nov-2026\"]")
    end

    test "a Draft's slug is editable and a Published Event's is read-only", %{conn: conn} do
      draft = event_fixture(%{slug: "draft-night"})

      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{draft.id}/edit")
      assert has_element?(view, "#event_slug[value=draft-night]:not([readonly])")
      assert has_element?(view, "#slug-hint", "/events/draft-night")

      view |> form("#event-form", event: %{slug: "renamed-night"}) |> render_submit()
      assert Repo.get!(Event, draft.id).slug == "renamed-night"

      published = event_fixture(%{state: :published, slug: "live-night"})

      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{published.id}/edit")
      assert has_element?(view, "#event_slug[readonly]")
      assert has_element?(view, "#slug-hint", "Fixed once the Event is published")
      assert has_element?(view, "#slug-hint", "/events/live-night")
    end

    test "a bad slug shows an error", %{conn: conn} do
      draft = event_fixture(%{slug: "draft-night"})
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{draft.id}/edit")

      view |> form("#event-form", event: %{slug: "Bad Slug"}) |> render_submit()

      assert has_element?(
               view,
               "#event-form",
               "use lowercase letters, numbers and single hyphens"
             )

      assert Repo.get!(Event, draft.id).slug == "draft-night"
    end

    test "the form points at the Venue page when there are no Venues", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/co-host/events/new")

      assert has_element?(view, ~s(#no-venues a[href="/co-host/venues/new"]))
    end

    test "lists Events newest first with their state", %{conn: conn} do
      now = DateTime.utc_now(:second)

      draft =
        event_fixture(%{
          title: "Later draft",
          starts_at: DateTime.add(now, 30, :day),
          ends_at: DateTime.add(now, 30, :day) |> DateTime.add(2, :hour)
        })

      published =
        event_fixture(%{
          title: "Earlier event",
          state: :published,
          starts_at: DateTime.add(now, 7, :day),
          ends_at: DateTime.add(now, 7, :day) |> DateTime.add(2, :hour)
        })

      {:ok, view, _html} = live(conn, ~p"/co-host/events")

      assert has_element?(view, "#event-state-#{draft.id}", "Draft")
      assert has_element?(view, "#event-state-#{published.id}", "Published")
      assert has_element?(view, ~s(#events a[href="/co-host/events/#{draft.id}"]), "Later draft")

      assert has_element?(view, "#events tr:first-child", "Later draft")
      assert has_element?(view, "#events tr:last-child", "Earlier event")
    end

    test "a stale page refuses a revoked Co-host", %{conn: conn, co_host: co_host} do
      event = event_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      view |> element("#publish-event") |> render_click()

      {path, flash} = assert_redirect(view)
      assert path == "/"
      assert flash["error"] == "Only Co-hosts can open that page."
      assert Repo.get!(Event, event.id).state == :draft
    end

    test "a stale page refuses a revoked Co-host removing a Talk", ctx do
      %{conn: conn, co_host: co_host} = ctx
      event = event_fixture()
      talk = talk_fixture(event)
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      view |> element("#remove-talk-#{talk.id}") |> render_click()

      {path, flash} = assert_redirect(view)
      assert path == "/"
      assert flash["error"] == "Only Co-hosts can open that page."
      assert Repo.get(Talk, talk.id)
    end

    test "publishing an Event that is already Published flashes an error", %{conn: conn} do
      event = event_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      Repo.update_all(from(e in Event, where: e.id == ^event.id), set: [state: :published])

      view |> element("#publish-event") |> render_click()

      assert has_element?(view, "#flash-info", "This Event is already Published.")
      assert has_element?(view, "#event-state", "Published")
      refute has_element?(view, "#publish-event")
    end

    test "cancels a Published Event that has not ended", %{conn: conn} do
      event = event_fixture(%{state: :published})
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      assert has_element?(view, "#cancel-event[data-confirm]", "Cancel Event")
      view |> element("#cancel-event") |> render_click()

      assert has_element?(view, "#event-state", "Cancelled")
      refute has_element?(view, "#cancel-event")
      assert has_element?(view, "#edit-event")
      assert Repo.get!(Event, event.id).state == :cancelled
    end

    test "a Draft and a Past Published Event have no Cancel button", %{conn: conn} do
      draft = event_fixture()
      starts_at = DateTime.add(DateTime.utc_now(:second), -7, :day)

      past =
        event_fixture(%{
          state: :published,
          starts_at: starts_at,
          ends_at: DateTime.add(starts_at, 3, :hour)
        })

      {:ok, draft_view, _html} = live(conn, ~p"/co-host/events/#{draft.id}")
      {:ok, past_view, _html} = live(conn, ~p"/co-host/events/#{past.id}")

      refute has_element?(draft_view, "#cancel-event")
      refute has_element?(past_view, "#cancel-event")
    end

    test "cancelling an Event that is no longer Published flashes an error", %{conn: conn} do
      event = event_fixture(%{state: :published})
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      Repo.update_all(from(e in Event, where: e.id == ^event.id), set: [state: :cancelled])

      view |> element("#cancel-event") |> render_click()

      assert has_element?(view, "#flash-error", "Only Published Events can be Cancelled.")
      assert has_element?(view, "#event-state", "Cancelled")
      refute has_element?(view, "#cancel-event")
    end

    test "cancelling an Event that has ended since the page opened flashes an error", %{
      conn: conn
    } do
      event = event_fixture(%{state: :published})
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      ended_at = DateTime.add(DateTime.utc_now(:second), -1, :hour)

      Repo.update_all(from(e in Event, where: e.id == ^event.id),
        set: [starts_at: DateTime.add(ended_at, -3, :hour), ends_at: ended_at]
      )

      view |> element("#cancel-event") |> render_click()

      assert has_element?(view, "#flash-error", "This Event has already ended.")
      assert has_element?(view, "#event-state", "Published")
      assert Repo.get!(Event, event.id).state == :published
    end

    test "a stale page refuses a revoked Co-host cancelling", %{conn: conn, co_host: co_host} do
      event = event_fixture(%{state: :published})
      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      view |> element("#cancel-event") |> render_click()

      {path, flash} = assert_redirect(view)
      assert path == "/"
      assert flash["error"] == "Only Co-hosts can open that page."
      assert Repo.get!(Event, event.id).state == :published
    end

    test "duplicates an Event into a prefilled New Event form and saves a Draft", %{conn: conn} do
      venue = venue_fixture(%{name: "Fed Square Hub"})

      original =
        event_fixture(%{
          title: "September meetup",
          description: "Talks and pizza.",
          venue_id: venue.id,
          stream_url: "https://stream.example.com/live",
          state: :published,
          published_at: ~U[2026-09-01 00:00:00Z],
          starts_at: ~U[2026-09-24 08:00:00Z],
          ends_at: ~U[2026-09-24 11:00:00Z]
        })

      talk_fixture(original)

      {:ok, show, _html} = live(conn, ~p"/co-host/events/#{original.id}")

      assert has_element?(
               show,
               ~s(#duplicate-event[href="/co-host/events/new?from=#{original.id}"])
             )

      {:ok, form_view, _html} =
        show |> element("#duplicate-event") |> render_click() |> follow_redirect(conn)

      assert has_element?(form_view, "h1", "New Event (copy of September meetup)")
      assert has_element?(form_view, ~s(#event_title[value="September meetup"]))
      assert has_element?(form_view, ~s(#event_venue_id option[selected][value="#{venue.id}"]))

      assert has_element?(
               form_view,
               ~s(#event_stream_url[value="https://stream.example.com/live"])
             )

      assert has_element?(form_view, ~s(#event_date_local[value="2026-10-22"]))
      assert has_element?(form_view, ~s(#event_starts_time_local[value="18:00:00"]))
      assert has_element?(form_view, ~s(#event_ends_time_local[value="21:00:00"]))
      assert Repo.aggregate(Event, :count) == 1

      {:ok, copy_view, _html} =
        form_view |> form("#event-form") |> render_submit() |> follow_redirect(conn)

      assert has_element?(copy_view, "#flash-info", "Draft created.")
      assert has_element?(copy_view, "#event-state", "Draft")
      assert has_element?(copy_view, "#talks-empty")

      copy = Repo.one!(from e in Event, where: e.id != ^original.id)
      assert copy.title == "September meetup"
      assert copy.state == :draft
      assert copy.published_at == nil
      assert copy.starts_at == ~U[2026-10-22 07:00:00Z]
      assert Repo.get!(Event, original.id).state == :published
    end

    test "every Event, whatever its state, can be duplicated", %{conn: conn} do
      for state <- [:draft, :cancelled] do
        event = event_fixture(%{state: state})
        {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

        assert has_element?(view, "#duplicate-event")
      end
    end
  end
end

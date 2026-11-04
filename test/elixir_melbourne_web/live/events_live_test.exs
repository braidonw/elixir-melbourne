defmodule ElixirMelbourneWeb.EventsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Events.Speaker

  defp upcoming(attrs \\ %{}), do: published_in(7, attrs)
  defp past(attrs), do: published_in(-7, attrs)

  defp published_in(days, attrs) do
    starts_at = DateTime.add(DateTime.utc_now(:second), days, :day)
    attrs = Map.merge(%{starts_at: starts_at, ends_at: DateTime.add(starts_at, 3, :hour)}, attrs)

    event_fixture(Map.put_new(attrs, :state, :published))
  end

  defp draft_in(days, attrs) do
    starts_at = DateTime.add(DateTime.utc_now(:second), days, :day)
    attrs = Map.merge(%{starts_at: starts_at, ends_at: DateTime.add(starts_at, 3, :hour)}, attrs)

    event_fixture(attrs)
  end

  describe "home" do
    test "shows the empty state without a Next Event", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#hero h1", "Elixir Melbourne")
      assert has_element?(view, "#next-event-empty")
      refute has_element?(view, "#next-event")
      refute has_element?(view, "#other-events")
    end

    test "orders the sections with the Next Event", %{conn: conn} do
      next = upcoming()

      upcoming(%{
        starts_at: DateTime.add(next.starts_at, 30, :day),
        ends_at: DateTime.add(next.ends_at, 30, :day)
      })

      talk_fixture(past(%{}))

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(
               view,
               "#hero ~ #next-event ~ #other-events ~ #recent-talks ~ #about"
             )

      assert has_element?(view, "h1", "Elixir Melbourne")
      refute has_element?(view, "#next-event-empty")
    end

    test "orders the sections with the empty Next Event card", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#hero ~ #next-event-empty ~ #about")
    end

    test "shows the hero line and the About text with its links", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#hero p", "For anyone using or interested in Elixir")
      assert has_element?(view, "h2#about-title")
      assert has_element?(view, ~s(#about-archive-link[href="/talks"]))
      assert has_element?(view, ~s(#about-propose-link[href="/propose"]))
      assert has_element?(view, ~s(#about-code-of-conduct-link[href="/code-of-conduct"]))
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

      assert has_element?(view, "#next-event h2", "November meetup")
      assert has_element?(view, "#hero h1", "Elixir Melbourne")
      assert has_element?(view, "#about h2", "About Elixir Melbourne")
      assert has_element?(view, ~s(#all-events-link[href="/events"]))
      assert has_element?(view, "#next-event", "Fed Square Hub")
      assert has_element?(view, ~s(#next-event-link[href="/events/#{next.slug}"]))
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

      assert has_element?(view, "#next-event h2", published.title)
      assert has_element?(view, ~s(#next-event-link[href="/events/#{published.slug}"]))
      refute has_element?(view, "#event-card-#{draft.id}")
      refute has_element?(view, "#other-events")
    end
  end

  describe "home with a Cancelled Event" do
    test "marks a Cancelled Upcoming Event's card and keeps the next Published Event as the hero",
         %{conn: conn} do
      cancelled = upcoming(%{title: "Cancelled meetup", state: :cancelled})

      next =
        upcoming(%{
          title: "Public meetup",
          starts_at: DateTime.add(cancelled.starts_at, 10, :day),
          ends_at: DateTime.add(cancelled.ends_at, 10, :day)
        })

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event h2", next.title)
      assert has_element?(view, "#event-card-#{cancelled.id}")
      assert has_element?(view, "#event-card-cancelled-#{cancelled.id}", "Cancelled")
      refute has_element?(view, "#event-card-#{next.id}")
    end

    test "shows no hero when the only Upcoming Event is Cancelled", %{conn: conn} do
      cancelled = upcoming(%{state: :cancelled})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#hero h1", "Elixir Melbourne")
      assert has_element?(view, "#next-event-empty")
      refute has_element?(view, "#next-event")
      assert has_element?(view, "#event-card-cancelled-#{cancelled.id}")
      assert has_element?(view, "#other-events h2")
    end

    test "the hero comes before the empty Next Event card and the Upcoming section", %{
      conn: conn
    } do
      upcoming(%{state: :cancelled})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#hero ~ #next-event-empty ~ #other-events ~ #about")
    end
  end

  describe "home Talks" do
    test "the hero lists the Next Event's Talks with the count and Speakers", %{conn: conn} do
      next = upcoming()

      other =
        upcoming(%{
          starts_at: DateTime.add(next.starts_at, 30, :day),
          ends_at: DateTime.add(next.ends_at, 30, :day)
        })

      member = member_fixture(%{display_name: "Ada Lovelace"})

      first =
        talk_fixture(next, %{
          title: "Supervision trees",
          speakers: [%Speaker{member_id: member.id}]
        })

      second =
        talk_fixture(next, %{
          title: "Pattern matching",
          speakers: [%Speaker{name: "Grace Hopper"}]
        })

      elsewhere = talk_fixture(other, %{title: "Later talk"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-talk-count", "2 Talks")

      assert has_element?(
               view,
               ~s(#next-talk-link-#{first.id}[href="/talks/#{first.id}"]),
               "Supervision trees"
             )

      assert has_element?(view, "#next-talk-speakers-#{first.id}", "Ada Lovelace")
      assert has_element?(view, "#next-talk-link-#{second.id}", "Pattern matching")
      assert has_element?(view, "#next-talk-speakers-#{second.id}", "Grace Hopper")
      refute has_element?(view, "#next-talk-link-#{elsewhere.id}")
    end

    test "the Talk count is singular for one Talk and absent for none", %{conn: conn} do
      next = upcoming()
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, "#next-event-talk-count")
      refute has_element?(view, "#next-talks")
      refute has_element?(view, "#next-event-badges")

      talk_fixture(next)
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-talk-count", "1 Talk")
      refute has_element?(view, "#next-event-talk-count", "1 Talks")
    end

    test "a Hybrid Event is badged as Streamed", %{conn: conn} do
      upcoming(%{stream_url: "https://stream.example.com/live"})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-streamed", "Streamed")
    end

    test "an in-person only Event has no Streamed badge", %{conn: conn} do
      upcoming()

      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, "#next-event-streamed")
    end

    test "Recent Talks lists Talks from ended Published Events and links to the archive", %{
      conn: conn
    } do
      ended = past(%{title: "Last month"})
      recent = talk_fixture(ended, %{title: "Recent topic"})
      draft = draft_in(-14, %{})
      hidden = talk_fixture(draft)
      coming = talk_fixture(upcoming())

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(
               view,
               ~s(#recent-talks-list #talk-card-#{recent.id}[href="/talks/#{recent.id}"]),
               "Recent topic"
             )

      assert has_element?(view, "#talk-card-#{recent.id}", "Last month")
      assert has_element?(view, ~s(#all-talks-link[href="/talks"]))
      refute has_element?(view, "#talk-card-#{hidden.id}")
      refute has_element?(view, "#talk-card-#{coming.id}")
    end

    test "Recent Talks shows a thumbnail only for a Talk with a video", %{conn: conn} do
      ended = past(%{})
      with_video = talk_fixture(ended, %{video_url: "https://youtu.be/dQw4w9WgXcQ"})
      without = talk_fixture(ended)

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(
               view,
               ~s(#talk-card-thumbnail-#{with_video.id}[src="https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg"][loading="lazy"][referrerpolicy="no-referrer"])
             )

      refute has_element?(view, "#talk-card-thumbnail-#{without.id}")
    end

    test "Recent Talks is hidden when there are none", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, "#recent-talks")
    end

    test "Recent Talks shows at most six Talks", %{conn: conn} do
      ended = past(%{})
      [seventh | shown] = Enum.reverse(for _ <- 1..7, do: talk_fixture(ended))

      {:ok, view, _html} = live(conn, ~p"/")

      for talk <- shown do
        assert has_element?(view, "#recent-talks-list #talk-card-#{talk.id}")
      end

      refute has_element?(view, "#talk-card-#{seventh.id}")
    end

    test "a Draft Event's Talks are in neither the hero nor Recent Talks", %{conn: conn} do
      draft = draft_in(3, %{title: "Secret draft"})
      published = upcoming(%{title: "Public meetup"})
      old_draft = draft_in(-14, %{})
      hidden = talk_fixture(draft)
      hidden_old = talk_fixture(old_draft)
      visible = talk_fixture(published)

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#next-event-talk-count", "1 Talk")
      assert has_element?(view, "#next-talk-link-#{visible.id}")
      refute has_element?(view, "#next-talk-link-#{hidden.id}")
      refute has_element?(view, "#talk-card-#{hidden_old.id}")
      refute has_element?(view, "#recent-talks")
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

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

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

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      refute has_element?(view, "#event-stream")
      refute has_element?(view, "#event-map")
      refute has_element?(view, "#event-venue", "Getting in")
    end

    test "lists the Event's Talks with link, length, Speakers and abstract", %{conn: conn} do
      event = upcoming()
      member = member_fixture(%{display_name: "Ada Lovelace"})

      full =
        talk_fixture(event, %{
          title: "Supervision trees",
          abstract: "Let it crash.",
          length: :full,
          speakers: [
            %Speaker{member_id: member.id},
            %Speaker{name: "Grace Hopper", link_url: "https://example.com/grace"}
          ]
        })

      lightning = talk_fixture(event, %{title: "Pattern matching", length: :lightning})
      other = talk_fixture(upcoming(), %{title: "Elsewhere"})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert has_element?(
               view,
               ~s(#talk-link-#{full.id}[href="/talks/#{full.id}"]),
               "Supervision trees"
             )

      assert has_element?(view, "#talk-length-#{full.id}", "Full")
      assert has_element?(view, "#talk-length-#{lightning.id}", "Lightning")
      assert has_element?(view, "#talk-speakers-#{full.id}", "Ada Lovelace")

      assert has_element?(
               view,
               ~s(#talk-speakers-#{full.id} a[href="https://example.com/grace"]),
               "Grace Hopper"
             )

      assert has_element?(view, "#talk-abstract-#{full.id}", "Let it crash.")
      assert has_element?(view, "#talk-link-#{lightning.id}")
      refute has_element?(view, "#talk-link-#{other.id}")
      refute has_element?(view, "#no-talks")
    end

    test "says so when the Event has no Talks", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert has_element?(view, "#no-talks", "No Talks at this Event.")
    end

    test "a Past Event is still shown", %{conn: conn} do
      event = past(%{title: "Already happened"})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert has_element?(view, "#event-title", "Already happened")
    end

    test "a Cancelled Event shows a notice and closed RSVPs", %{conn: conn} do
      event =
        upcoming(%{state: :cancelled, stream_url: "https://stream.example.com/live"})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert has_element?(
               view,
               ~s(#event-cancelled[role="alert"]),
               "This Event has been cancelled."
             )

      assert has_element?(view, "#rsvp-closed")
      refute has_element?(view, "#event-stream")
    end

    test "a Talk on a Cancelled Event stays on its Event page and its Talk page opens", %{
      conn: conn
    } do
      event = upcoming(%{state: :cancelled})
      talk = talk_fixture(event, %{title: "Still happening in spirit"})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")
      assert has_element?(view, "#talk-link-#{talk.id}", "Still happening in spirit")

      {:ok, talk_view, _html} =
        view |> element("#talk-link-#{talk.id}") |> render_click() |> follow_redirect(conn)

      assert has_element?(talk_view, "#talk-title", "Still happening in spirit")
    end

    test "a Published Event offers Add to calendar", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      assert has_element?(view, ~s(#add-to-calendar[href="/events/#{event.id}/calendar.ics"]))
    end

    test "a Cancelled Event does not offer Add to calendar", %{conn: conn} do
      event = upcoming(%{state: :cancelled})

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      refute has_element?(view, "#add-to-calendar")
    end

    test "a Co-host's Draft view does not offer Add to calendar", %{conn: conn} do
      draft = event_fixture()
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/events/#{draft.slug}")

      refute has_element?(view, "#add-to-calendar")
    end

    test "a Published Event has no cancelled notice", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      refute has_element?(view, "#event-cancelled")
    end

    test "a Draft is a 404 for a visitor and a non-Co-host Member", %{conn: conn} do
      draft = event_fixture()

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/#{draft.slug}") end

      member_conn = log_in_member(conn, member_fixture())
      assert_raise Ecto.NoResultsError, fn -> live(member_conn, ~p"/events/#{draft.slug}") end
    end

    test "a Co-host sees a Draft with its badge", %{conn: conn} do
      draft = event_fixture(%{title: "Work in progress"})
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/events/#{draft.slug}")

      assert has_element?(view, "#event-title", "Work in progress")
      assert has_element?(view, "#event-draft-badge", "Draft")
    end

    test "an unknown id or slug is a 404", %{conn: conn} do
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/999999") end
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/no-such-event") end
    end

    test "renders by slug", %{conn: conn} do
      upcoming(%{title: "November meetup", slug: "nov-2026"})

      {:ok, view, _html} = live(conn, ~p"/events/nov-2026")

      assert has_element?(view, "#event-title", "November meetup")
    end

    test "an id redirects to the slug URL", %{conn: conn} do
      event = upcoming(%{slug: "nov-2026"})

      assert redirected_to(get(conn, ~p"/events/#{event.id}")) == "/events/nov-2026"

      assert {:error, {:redirect, %{to: "/events/nov-2026"}}} =
               live(conn, ~p"/events/#{event.id}")
    end

    test "a Draft by id is still a 404 for a visitor and redirects for a Co-host", %{conn: conn} do
      draft = event_fixture(%{slug: "draft-night"})

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/events/#{draft.id}") end

      co_host_conn = log_in_member(conn, member_fixture(%{co_host: true}))

      assert {:error, {:redirect, %{to: "/events/draft-night"}}} =
               live(co_host_conn, ~p"/events/#{draft.id}")
    end

    test "Manage Event shows for a Co-host only", %{conn: conn} do
      event = upcoming()
      manage = ~s(#manage-event[href="/co-host/events/#{event.id}"])

      {:ok, view, _html} =
        live(log_in_member(conn, member_fixture(%{co_host: true})), ~p"/events/#{event.slug}")

      assert has_element?(view, manage)

      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/events/#{event.slug}")
      refute has_element?(view, "#manage-event")

      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")
      refute has_element?(view, "#manage-event")
    end

    test "the Events list links each card to the slug URL", %{conn: conn} do
      event = upcoming()

      {:ok, view, _html} = live(conn, ~p"/events")

      assert has_element?(view, ~s(#event-card-#{event.id}[href="/events/#{event.slug}"]))
    end
  end

  describe "Co-host Event page" do
    test "links to the public page", %{conn: conn} do
      event = event_fixture()
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/co-host/events/#{event.id}")

      assert has_element?(view, ~s(#view-public-page[href="/events/#{event.slug}"]))
    end
  end
end

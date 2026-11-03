defmodule ElixirMelbourne.EventsTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Venue

  setup do
    co_host = Scope.for_member(member_fixture(%{co_host: true}))
    member = Scope.for_member(member_fixture())
    %{co_host: co_host, member: member}
  end

  defp event_attrs(venue, overrides \\ %{}) do
    Map.merge(
      %{
        "title" => "November meetup",
        "description" => "Talks and pizza.",
        "starts_at_local" => "2026-11-18T18:00",
        "ends_at_local" => "2026-11-18T21:00",
        "venue_id" => venue.id
      },
      overrides
    )
  end

  describe "venues" do
    test "a Co-host creates, edits and lists Venues by name", %{co_host: co_host} do
      assert {:ok, %Venue{} = venue} =
               Events.create_venue(co_host, %{
                 "name" => "zeta Hall",
                 "address" => "2 Flinders Lane",
                 "access_notes" => "Lift at the back.",
                 "map_url" => "https://maps.example.com/zeta"
               })

      assert {:ok, _} =
               Events.create_venue(co_host, %{"name" => "Alpha Space", "address" => "3 Bourke St"})

      assert {:ok, updated} = Events.update_venue(co_host, venue, %{"name" => "Zeta Hall"})
      assert updated.name == "Zeta Hall"
      assert Events.get_venue!(venue.id).name == "Zeta Hall"
      assert Enum.map(Events.list_venues(), & &1.name) == ["Alpha Space", "Zeta Hall"]
    end

    test "requires a name and address and caps their length", %{co_host: co_host} do
      assert {:error, changeset} = Events.create_venue(co_host, %{})
      assert %{name: ["can't be blank"], address: ["can't be blank"]} = errors_on(changeset)

      assert {:error, changeset} =
               Events.create_venue(co_host, %{
                 "name" => String.duplicate("a", 121),
                 "address" => String.duplicate("a", 301),
                 "access_notes" => String.duplicate("a", 2001)
               })

      assert %{name: [_], address: [_], access_notes: [_]} = errors_on(changeset)
    end

    test "map links must be https with a host", %{co_host: co_host} do
      for bad <- ["http://maps.example.com", "maps.example.com", "https://", "ftp://x.com"] do
        assert {:error, changeset} =
                 Events.create_venue(co_host, %{
                   "name" => "V",
                   "address" => "A",
                   "map_url" => bad
                 })

        assert %{map_url: ["must be an https link"]} = errors_on(changeset)
      end
    end

    test "a non-Co-host cannot write Venues", %{member: member, co_host: co_host} do
      venue = venue_fixture(%{name: "Original"})

      assert {:error, :not_co_host} =
               Events.create_venue(member, %{"name" => "V", "address" => "A"})

      assert {:error, :not_co_host} = Events.update_venue(member, venue, %{"name" => "Changed"})
      assert Events.get_venue!(venue.id).name == "Original"
      assert [%Venue{name: "Original"}] = Events.list_venues()
      assert {:ok, _} = Events.update_venue(co_host, venue, %{"name" => "Changed"})
    end
  end

  describe "create_event/2" do
    test "creates a Draft with times converted from Melbourne time", %{co_host: co_host} do
      venue = venue_fixture()

      assert {:ok, %Event{} = event} = Events.create_event(co_host, event_attrs(venue))

      assert event.state == :draft
      assert event.published_at == nil
      assert event.starts_at == ~U[2026-11-18 07:00:00Z]
      assert event.ends_at == ~U[2026-11-18 10:00:00Z]
      assert event.venue_id == venue.id
    end

    test "converts correctly on both sides of a daylight saving change", %{co_host: co_host} do
      venue = venue_fixture()

      attrs =
        event_attrs(venue, %{
          "starts_at_local" => "2026-10-03T18:00",
          "ends_at_local" => "2026-10-05T18:00"
        })

      assert {:ok, event} = Events.create_event(co_host, attrs)
      assert event.starts_at == ~U[2026-10-03 08:00:00Z]
      assert event.ends_at == ~U[2026-10-05 07:00:00Z]
    end

    test "rejects a time skipped by the October spring-forward", %{co_host: co_host} do
      attrs = event_attrs(venue_fixture(), %{"starts_at_local" => "2026-10-04T02:30"})

      assert {:error, changeset} = Events.create_event(co_host, attrs)

      assert %{starts_at_local: ["falls in a daylight saving change, pick another time"]} =
               errors_on(changeset)

      assert Repo.aggregate(Event, :count) == 0
    end

    test "rejects a time repeated by the April fall-back", %{co_host: co_host} do
      attrs =
        event_attrs(venue_fixture(), %{
          "starts_at_local" => "2026-04-04T20:00",
          "ends_at_local" => "2026-04-05T02:30"
        })

      assert {:error, changeset} = Events.create_event(co_host, attrs)

      assert %{ends_at_local: ["falls in a daylight saving change, pick another time"]} =
               errors_on(changeset)
    end

    test "rejects an end that is not after the start", %{co_host: co_host} do
      venue = venue_fixture()

      for ends <- ["2026-11-18T17:00", "2026-11-18T18:00"] do
        attrs = event_attrs(venue, %{"ends_at_local" => ends})
        assert {:error, changeset} = Events.create_event(co_host, attrs)
        assert %{ends_at_local: ["must be after the start"]} = errors_on(changeset)
      end
    end

    test "requires the title, description, times and Venue", %{co_host: co_host} do
      assert {:error, changeset} = Events.create_event(co_host, %{})

      assert %{
               title: ["can't be blank"],
               description: ["can't be blank"],
               starts_at_local: ["can't be blank"],
               ends_at_local: ["can't be blank"],
               venue_id: ["can't be blank"]
             } = errors_on(changeset)
    end

    test "caps the lengths", %{co_host: co_host} do
      attrs =
        event_attrs(venue_fixture(), %{
          "title" => String.duplicate("a", 121),
          "description" => String.duplicate("a", 10_001)
        })

      assert {:error, changeset} = Events.create_event(co_host, attrs)
      assert %{title: [_], description: [_]} = errors_on(changeset)
    end

    test "stream links must be https with a host", %{co_host: co_host} do
      venue = venue_fixture()

      for bad <- ["http://stream.example.com", "stream.example.com", "https://"] do
        assert {:error, changeset} =
                 Events.create_event(co_host, event_attrs(venue, %{"stream_url" => bad}))

        assert %{stream_url: ["must be an https link"]} = errors_on(changeset)
      end

      assert {:ok, event} =
               Events.create_event(
                 co_host,
                 event_attrs(venue, %{"stream_url" => "https://stream.example.com/live"})
               )

      assert event.stream_url == "https://stream.example.com/live"
    end

    test "a forged Venue id is a field error", %{co_host: co_host} do
      attrs = event_attrs(venue_fixture(), %{"venue_id" => 999_999})

      assert {:error, changeset} = Events.create_event(co_host, attrs)
      assert %{venue_id: ["does not exist"]} = errors_on(changeset)
    end

    test "never casts state or published_at", %{co_host: co_host} do
      attrs =
        event_attrs(venue_fixture(), %{
          "state" => "published",
          "published_at" => "2026-01-01T00:00:00Z"
        })

      assert {:ok, event} = Events.create_event(co_host, attrs)
      assert event.state == :draft
      assert event.published_at == nil
    end

    test "a non-Co-host gets :not_co_host and nothing changes", %{member: member} do
      assert {:error, :not_co_host} = Events.create_event(member, event_attrs(venue_fixture()))
      assert Repo.aggregate(Event, :count) == 0
    end
  end

  describe "update_event/3" do
    test "changes only the title when no times are sent", %{co_host: co_host} do
      event = event_fixture()

      assert {:ok, updated} = Events.update_event(co_host, event, %{title: "Renamed"})

      assert updated.title == "Renamed"
      assert updated.starts_at == event.starts_at
      assert updated.ends_at == event.ends_at
    end

    test "prefills the form with the stored times in Melbourne time" do
      event = event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z]})

      changeset = Events.change_event(event)

      assert Ecto.Changeset.get_field(changeset, :starts_at_local) == ~N[2026-11-18 18:00:00]
      assert Ecto.Changeset.get_field(changeset, :ends_at_local) == ~N[2026-11-18 21:00:00]
    end

    test "resubmitting the prefilled times leaves them unchanged", %{co_host: co_host} do
      event = event_fixture()

      attrs = %{"starts_at_local" => "2026-11-18T18:00", "ends_at_local" => "2026-11-18T21:00"}

      assert {:ok, updated} = Events.update_event(co_host, event, attrs)
      assert updated.starts_at == event.starts_at
      assert updated.ends_at == event.ends_at
    end

    test "moves the times and rejects a cleared start", %{co_host: co_host} do
      event = event_fixture()

      assert {:ok, moved} =
               Events.update_event(co_host, event, %{"starts_at_local" => "2026-11-18T19:00"})

      assert moved.starts_at == ~U[2026-11-18 08:00:00Z]

      assert {:error, changeset} =
               Events.update_event(co_host, event, %{"starts_at_local" => ""})

      assert %{starts_at_local: ["can't be blank"]} = errors_on(changeset)
    end

    test "a daylight saving failure does not add an ordering error", %{co_host: co_host} do
      event =
        event_fixture(%{starts_at: ~U[2026-10-10 07:00:00Z], ends_at: ~U[2026-10-10 10:00:00Z]})

      attrs = %{"starts_at_local" => "2026-10-04T02:30", "ends_at_local" => "2026-10-04T05:00"}

      assert {:error, changeset} = Events.update_event(co_host, event, attrs)

      assert errors_on(changeset) == %{
               starts_at_local: ["falls in a daylight saving change, pick another time"]
             }
    end

    test "a forged Venue id is a field error and leaves the Event unchanged", %{
      co_host: co_host
    } do
      event = event_fixture()

      assert {:error, changeset} = Events.update_event(co_host, event, %{"venue_id" => 999_999})

      assert %{venue_id: ["does not exist"]} = errors_on(changeset)
      assert Repo.get!(Event, event.id).venue_id == event.venue_id
    end

    test "edits a Published Event without changing its state", %{co_host: co_host} do
      event = event_fixture()
      assert {:ok, published} = Events.publish_event(co_host, event)

      assert {:ok, updated} = Events.update_event(co_host, published, %{title: "Still public"})
      assert updated.state == :published
      assert updated.published_at == published.published_at
    end

    test "a non-Co-host gets :not_co_host and nothing changes", %{member: member} do
      event = event_fixture(%{title: "Original"})

      assert {:error, :not_co_host} = Events.update_event(member, event, %{title: "Changed"})
      assert Repo.get!(Event, event.id).title == "Original"
    end
  end

  describe "publish_event/2" do
    test "moves a Draft to Published and records the time", %{co_host: co_host} do
      event = event_fixture()

      assert {:ok, published} = Events.publish_event(co_host, event)

      assert published.state == :published
      assert %DateTime{microsecond: {0, 0}} = published.published_at
      assert DateTime.diff(DateTime.utc_now(), published.published_at) < 60
      assert Repo.get!(Event, event.id).state == :published
      assert published.venue.id == event.venue_id
    end

    test "publishing twice returns :not_draft and keeps the first time", %{co_host: co_host} do
      event = event_fixture()
      assert {:ok, published} = Events.publish_event(co_host, event)

      assert {:error, :not_draft} = Events.publish_event(co_host, event)
      assert Repo.get!(Event, event.id).published_at == published.published_at
    end

    test "a non-Co-host gets :not_co_host and the Event stays a Draft", %{member: member} do
      event = event_fixture()

      assert {:error, :not_co_host} = Events.publish_event(member, event)
      assert Repo.get!(Event, event.id).state == :draft
    end

    test "checks the database, not the scope's Member struct" do
      %Member{} = stale_member = member_fixture()
      scope = Scope.for_member(%{stale_member | co_host: true})
      event = event_fixture()

      assert {:error, :not_co_host} = Events.publish_event(scope, event)
      assert Repo.get!(Event, event.id).state == :draft
    end
  end

  describe "reads" do
    test "list_events/0 returns every Event, newest start first, with its Venue" do
      older =
        event_fixture(%{starts_at: ~U[2026-01-10 07:00:00Z], ends_at: ~U[2026-01-10 09:00:00Z]})

      newer = event_fixture(%{state: :published})

      assert [first, second] = Events.list_events()
      assert first.id == newer.id
      assert second.id == older.id
      assert first.venue.id == newer.venue_id
    end

    test "get_event!/2 hides a Draft from visitors and non-Co-hosts", %{
      co_host: co_host,
      member: member
    } do
      draft = event_fixture()

      assert_raise Ecto.NoResultsError, fn -> Events.get_event!(nil, draft.id) end
      assert_raise Ecto.NoResultsError, fn -> Events.get_event!(member, draft.id) end

      assert %Event{id: id, venue: %Venue{}} = Events.get_event!(co_host, draft.id)
      assert id == draft.id
    end

    test "get_event!/2 returns a Published Event to everyone", %{co_host: co_host, member: member} do
      event = event_fixture(%{state: :published})

      for scope <- [nil, member, co_host] do
        assert %Event{venue: %Venue{}} = Events.get_event!(scope, event.id)
      end
    end

    test "get_event!/2 raises for an unknown id", %{co_host: co_host} do
      assert_raise Ecto.NoResultsError, fn -> Events.get_event!(co_host, 999_999) end
    end
  end

  describe "public lists" do
    @now ~U[2026-11-10 00:00:00Z]

    defp published(starts_at, ends_at, attrs \\ %{}) do
      event_fixture(
        Map.merge(%{state: :published, starts_at: starts_at, ends_at: ends_at}, attrs)
      )
    end

    test "list_upcoming_events/1 returns Published Events that have not ended, earliest first" do
      later = published(~U[2026-12-16 07:00:00Z], ~U[2026-12-16 10:00:00Z])
      sooner = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])
      published(~U[2026-10-01 07:00:00Z], ~U[2026-10-01 10:00:00Z])
      event_fixture(%{starts_at: ~U[2026-11-12 07:00:00Z], ends_at: ~U[2026-11-12 10:00:00Z]})

      assert [first, second] = Events.list_upcoming_events(@now)
      assert first.id == sooner.id
      assert second.id == later.id
      assert %Venue{} = first.venue
    end

    test "list_past_events/1 returns Published Events that have ended, newest first" do
      older = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z])
      newer = published(~U[2026-10-01 07:00:00Z], ~U[2026-10-01 10:00:00Z])
      published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])

      assert [first, second] = Events.list_past_events(@now)
      assert first.id == newer.id
      assert second.id == older.id
      assert %Venue{} = first.venue
    end

    test "an Event that ends exactly now is Past, and one that ends a second later is Upcoming" do
      ended = published(~U[2026-11-09 21:00:00Z], @now)
      running = published(~U[2026-11-09 21:00:00Z], ~U[2026-11-10 00:00:01Z])

      assert [%Event{id: ended_id}] = Events.list_past_events(@now)
      assert ended_id == ended.id
      assert [%Event{id: running_id}] = Events.list_upcoming_events(@now)
      assert running_id == running.id
    end

    test "an Event that has started but not ended is still Upcoming" do
      running = published(~U[2026-11-09 23:00:00Z], ~U[2026-11-10 02:00:00Z])

      assert [%Event{id: id}] = Events.list_upcoming_events(@now)
      assert id == running.id
      assert Events.list_past_events(@now) == []
    end

    test "Drafts are in no list" do
      event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z], ends_at: ~U[2026-11-18 10:00:00Z]})
      event_fixture(%{starts_at: ~U[2026-09-01 07:00:00Z], ends_at: ~U[2026-09-01 10:00:00Z]})

      assert Events.list_upcoming_events(@now) == []
      assert Events.list_past_events(@now) == []
    end

    test "Events with the same start are ordered by id in both lists" do
      first = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])
      second = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])
      older_first = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z])
      older_second = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z])

      assert Enum.map(Events.list_upcoming_events(@now), & &1.id) == [first.id, second.id]
      assert Enum.map(Events.list_past_events(@now), & &1.id) == [older_second.id, older_first.id]
    end

    test "the defaults use the current time" do
      past = published(~U[2020-01-01 07:00:00Z], ~U[2020-01-01 10:00:00Z])
      upcoming = published(~U[2999-01-01 07:00:00Z], ~U[2999-01-01 10:00:00Z])

      assert [%Event{id: past_id}] = Events.list_past_events()
      assert past_id == past.id
      assert [%Event{id: upcoming_id}] = Events.list_upcoming_events()
      assert upcoming_id == upcoming.id
    end
  end
end

defmodule ElixirMelbourne.EventsTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.EmailWorker
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.Events.Rsvp
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourne.Repo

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
        "date_local" => "2026-11-18",
        "starts_time_local" => "18:00",
        "ends_time_local" => "21:00",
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

    test "converts correctly across a daylight saving change", %{co_host: co_host} do
      venue = venue_fixture()

      attrs =
        event_attrs(venue, %{
          "date_local" => "2026-10-04",
          "starts_time_local" => "01:00",
          "ends_time_local" => "04:00"
        })

      assert {:ok, event} = Events.create_event(co_host, attrs)
      assert event.starts_at == ~U[2026-10-03 15:00:00Z]
      assert event.ends_at == ~U[2026-10-03 17:00:00Z]
    end

    test "rejects a time skipped by the October spring-forward", %{co_host: co_host} do
      attrs =
        event_attrs(venue_fixture(), %{
          "date_local" => "2026-10-04",
          "starts_time_local" => "02:30"
        })

      assert {:error, changeset} = Events.create_event(co_host, attrs)

      assert %{starts_time_local: ["falls in a daylight saving change, pick another time"]} =
               errors_on(changeset)

      assert Repo.aggregate(Event, :count) == 0
    end

    test "rejects a time repeated by the April fall-back", %{co_host: co_host} do
      attrs =
        event_attrs(venue_fixture(), %{
          "date_local" => "2026-04-05",
          "starts_time_local" => "01:00",
          "ends_time_local" => "02:30"
        })

      assert {:error, changeset} = Events.create_event(co_host, attrs)

      assert %{ends_time_local: ["falls in a daylight saving change, pick another time"]} =
               errors_on(changeset)
    end

    test "rejects an end that is not after the start", %{co_host: co_host} do
      venue = venue_fixture()

      for ends <- ["17:00", "18:00"] do
        attrs = event_attrs(venue, %{"ends_time_local" => ends})
        assert {:error, changeset} = Events.create_event(co_host, attrs)
        assert %{ends_time_local: ["must be after the start"]} = errors_on(changeset)
      end
    end

    test "requires the title, description, times and Venue", %{co_host: co_host} do
      assert {:error, changeset} = Events.create_event(co_host, %{})

      assert %{
               title: ["can't be blank"],
               description: ["can't be blank"],
               date_local: ["can't be blank"],
               starts_time_local: ["can't be blank"],
               ends_time_local: ["can't be blank"],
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
    defp fixed_event do
      event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z], ends_at: ~U[2026-11-18 10:00:00Z]})
    end

    test "changes only the title when no times are sent", %{co_host: co_host} do
      event = event_fixture()

      assert {:ok, updated} = Events.update_event(co_host, event, %{title: "Renamed"})

      assert updated.title == "Renamed"
      assert updated.starts_at == event.starts_at
      assert updated.ends_at == event.ends_at
    end

    test "prefills the form with the stored times in Melbourne time" do
      event = fixed_event()

      changeset = Events.change_event(event)

      assert Ecto.Changeset.get_field(changeset, :date_local) == ~D[2026-11-18]
      assert Ecto.Changeset.get_field(changeset, :starts_time_local) == ~T[18:00:00]
      assert Ecto.Changeset.get_field(changeset, :ends_time_local) == ~T[21:00:00]
    end

    test "resubmitting the prefilled times leaves them unchanged", %{co_host: co_host} do
      event = fixed_event()

      attrs = %{
        "date_local" => "2026-11-18",
        "starts_time_local" => "18:00",
        "ends_time_local" => "21:00"
      }

      assert {:ok, updated} = Events.update_event(co_host, event, attrs)
      assert updated.starts_at == event.starts_at
      assert updated.ends_at == event.ends_at
    end

    test "changing the date moves both the start and the end", %{co_host: co_host} do
      event = fixed_event()

      assert {:ok, moved} = Events.update_event(co_host, event, %{"date_local" => "2026-11-25"})

      assert moved.starts_at == ~U[2026-11-25 07:00:00Z]
      assert moved.ends_at == ~U[2026-11-25 10:00:00Z]
    end

    test "a form-shaped title edit leaves a cross-midnight Event's times alone", %{
      co_host: co_host
    } do
      event =
        event_fixture(%{starts_at: ~U[2098-12-31 12:00:00Z], ends_at: ~U[2098-12-31 14:00:00Z]})

      for ends <- ["01:00:00", "01:00"] do
        attrs = %{
          "title" => "Renamed #{ends}",
          "date_local" => "2098-12-31",
          "starts_time_local" => "23:00",
          "ends_time_local" => ends
        }

        assert {:ok, updated} = Events.update_event(co_host, event, attrs)
        assert updated.title == "Renamed #{ends}"
        assert updated.starts_at == event.starts_at
        assert updated.ends_at == event.ends_at
      end
    end

    test "a start-only edit on a cross-midnight Event puts both times on the start's date", %{
      co_host: co_host
    } do
      event =
        event_fixture(%{starts_at: ~U[2098-12-31 12:00:00Z], ends_at: ~U[2098-12-31 14:00:00Z]})

      assert {:ok, updated} =
               Events.update_event(co_host, event, %{"starts_time_local" => "00:30"})

      assert updated.starts_at == ~U[2098-12-30 13:30:00Z]
      assert updated.ends_at == ~U[2098-12-30 14:00:00Z]
    end

    test "moves the times and rejects a cleared start", %{co_host: co_host} do
      event = fixed_event()

      assert {:ok, moved} =
               Events.update_event(co_host, event, %{"starts_time_local" => "19:00"})

      assert moved.starts_at == ~U[2026-11-18 08:00:00Z]

      assert {:error, changeset} =
               Events.update_event(co_host, event, %{"starts_time_local" => ""})

      assert %{starts_time_local: ["can't be blank"]} = errors_on(changeset)
    end

    test "a daylight saving failure does not add an ordering error", %{co_host: co_host} do
      event =
        event_fixture(%{starts_at: ~U[2026-10-10 07:00:00Z], ends_at: ~U[2026-10-10 10:00:00Z]})

      attrs = %{
        "date_local" => "2026-10-04",
        "starts_time_local" => "02:30",
        "ends_time_local" => "05:00"
      }

      assert {:error, changeset} = Events.update_event(co_host, event, attrs)

      assert errors_on(changeset) == %{
               starts_time_local: ["falls in a daylight saving change, pick another time"]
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

    test "a Cancelled Event returns :not_draft", %{co_host: co_host} do
      event = event_fixture(%{state: :cancelled})

      assert {:error, :not_draft} = Events.publish_event(co_host, event)
      assert Repo.get!(Event, event.id).state == :cancelled
    end

    test "queues Announcements in chunks of 100 for confirmed Members with Announcements on", %{
      co_host: co_host,
      member: member
    } do
      others = for _ <- 1..99, do: member_fixture()
      member_fixture(%{announcements: false})
      member_fixture(%{confirmed_at: nil})
      expected = [co_host.member.id, member.member.id | Enum.map(others, & &1.id)]
      event = event_fixture()

      assert {:ok, _} = Events.publish_event(co_host, event)

      assert [first, second] =
               [worker: EmailWorker]
               |> all_enqueued()
               |> Enum.sort_by(& &1.scheduled_at, DateTime)

      assert length(first.args["member_ids"]) == 100
      assert length(second.args["member_ids"]) == 1

      assert Enum.sort(first.args["member_ids"] ++ second.args["member_ids"]) ==
               Enum.sort(expected)

      assert %{"email" => "announcement", "event_id" => event_id} = first.args
      assert event_id == event.id
      assert DateTime.diff(second.scheduled_at, first.scheduled_at) in 1..3
    end

    test "editing a Published Event queues no Announcement", %{co_host: co_host} do
      assert {:ok, published} = Events.publish_event(co_host, event_fixture())
      Repo.delete_all(Oban.Job)

      assert {:ok, _} = Events.update_event(co_host, published, %{title: "Renamed"})

      refute_enqueued(worker: EmailWorker)
    end

    test "a refused publish queues nothing", %{co_host: co_host, member: member} do
      draft = event_fixture()
      cancelled = event_fixture(%{state: :cancelled})

      assert {:error, :not_co_host} = Events.publish_event(member, draft)
      assert {:error, :not_draft} = Events.publish_event(co_host, cancelled)

      refute_enqueued(worker: EmailWorker)
    end
  end

  describe "enqueue_reminders!/1" do
    defp melbourne(naive) do
      {:ok, utc} = naive |> NaiveDateTime.from_iso8601!() |> MelbourneTime.to_utc()
      utc
    end

    defp event_at(naive, attrs \\ %{}) do
      starts_at = melbourne(naive)

      event_fixture(
        Map.merge(
          %{
            state: :published,
            published_at: melbourne("2027-03-01 12:00:00"),
            starts_at: starts_at,
            ends_at: DateTime.add(starts_at, 2, :hour)
          },
          attrs
        )
      )
    end

    defp reminder_jobs, do: all_enqueued(worker: EmailWorker)

    test "queues Events that start tomorrow in Melbourne across the end of daylight saving" do
      now = melbourne("2027-04-03 09:00:00")
      after_midnight = event_at("2027-04-04 00:30:00")
      evening = event_at("2027-04-04 23:30:00")
      today = event_at("2027-04-03 18:00:00")
      day_after = event_at("2027-04-05 00:30:00")

      for event <- [after_midnight, evening, today, day_after] do
        rsvp_fixture(event, member_fixture(), :going)
      end

      assert :ok = Events.enqueue_reminders!(now)

      queued = reminder_jobs() |> Enum.map(& &1.args["event_id"]) |> Enum.sort()
      assert queued == Enum.sort([after_midnight.id, evening.id])
      assert Enum.all?(reminder_jobs(), &(&1.args["date"] == "2027-04-04"))
    end

    test "queues Events that start tomorrow in Melbourne across the start of daylight saving" do
      now = melbourne("2026-10-03 09:00:00")

      tomorrow =
        event_at("2026-10-04 19:00:00", %{published_at: melbourne("2026-09-01 12:00:00")})

      rsvp_fixture(tomorrow, member_fixture(), :maybe)

      assert :ok = Events.enqueue_reminders!(now)

      assert [%{args: %{"event_id" => id}}] = reminder_jobs()
      assert id == tomorrow.id
    end

    test "skips Drafts and Cancelled Events" do
      now = melbourne("2027-04-03 09:00:00")

      for state <- [:draft, :cancelled] do
        event = event_at("2027-04-04 18:00:00", %{state: state})
        rsvp_fixture(event, member_fixture(), :going)
      end

      assert :ok = Events.enqueue_reminders!(now)

      assert reminder_jobs() == []
    end

    test "queues one job per 100 Going or Maybe Members, once however often it runs" do
      now = melbourne("2027-04-03 09:00:00")
      event = event_at("2027-04-04 18:00:00")
      for _ <- 1..100, do: rsvp_fixture(event, member_fixture(), :going)
      maybe = member_fixture()
      rsvp_fixture(event, maybe, :maybe)
      rsvp_fixture(event, member_fixture(), :not_going)

      assert :ok = Events.enqueue_reminders!(now)
      assert :ok = Events.enqueue_reminders!(now)

      jobs = reminder_jobs()
      assert Enum.sort(Enum.map(jobs, &length(&1.args["member_ids"]))) == [1, 100]
      assert Enum.sort(Enum.map(jobs, & &1.args["chunk"])) == [0, 1]
      assert maybe.id in Enum.flat_map(jobs, & &1.args["member_ids"])
    end

    test "a second sweep after an RSVP changed still queues one job per chunk" do
      now = melbourne("2027-04-03 09:00:00")
      event = event_at("2027-04-04 18:00:00")
      rsvps = for _ <- 1..101, do: rsvp_fixture(event, member_fixture(), :going)

      assert :ok = Events.enqueue_reminders!(now)

      rsvps |> hd() |> Ecto.Changeset.change(state: :not_going) |> Repo.update!()
      assert :ok = Events.enqueue_reminders!(now)

      assert Enum.sort(Enum.map(reminder_jobs(), & &1.args["chunk"])) == [0, 1]
    end

    test "skips an Event Published after 9am Melbourne time on the day of the sweep" do
      now = melbourne("2027-04-03 09:00:00")
      before = event_at("2027-04-04 18:00:00", %{published_at: melbourne("2027-04-03 08:59:59")})
      on_time = event_at("2027-04-04 19:00:00", %{published_at: melbourne("2027-04-03 09:00:00")})
      late = event_at("2027-04-04 20:00:00", %{published_at: melbourne("2027-04-03 09:00:01")})
      for event <- [before, on_time, late], do: rsvp_fixture(event, member_fixture(), :going)

      assert :ok = Events.enqueue_reminders!(now)

      queued = reminder_jobs() |> Enum.map(& &1.args["event_id"]) |> Enum.sort()
      assert queued == Enum.sort([before.id, on_time.id])
    end
  end

  describe "cancel_event/2" do
    test "moves a Published Event to Cancelled and keeps its RSVPs", %{
      co_host: co_host,
      member: member
    } do
      event = event_fixture(%{state: :published})
      {:ok, _} = Events.rsvp(member, event, :going)

      assert {:ok, cancelled} = Events.cancel_event(co_host, event)

      assert cancelled.state == :cancelled
      assert cancelled.venue.id == event.venue_id
      assert Repo.get!(Event, event.id).state == :cancelled
      assert Events.get_rsvp_state(member, event) == :going
    end

    test "refuses a Draft and an already Cancelled Event with :not_published", %{
      co_host: co_host
    } do
      draft = event_fixture()
      cancelled = event_fixture(%{state: :cancelled})

      assert {:error, :not_published} = Events.cancel_event(co_host, draft)
      assert {:error, :not_published} = Events.cancel_event(co_host, cancelled)
      assert Repo.get!(Event, draft.id).state == :draft
      assert Repo.get!(Event, cancelled.id).state == :cancelled
    end

    test "refuses a Published Event that has ended with :ended", %{co_host: co_host} do
      starts_at = DateTime.add(DateTime.utc_now(:second), -7, :day)

      ended =
        event_fixture(%{
          state: :published,
          starts_at: starts_at,
          ends_at: DateTime.add(starts_at, 3, :hour)
        })

      assert {:error, :ended} = Events.cancel_event(co_host, ended)
      assert Repo.get!(Event, ended.id).state == :published
    end

    test "cancellable?/2 needs a Published Event whose end is after now" do
      event = event_fixture(%{state: :published})
      ends_at = event.ends_at

      assert Events.cancellable?(event, DateTime.add(ends_at, -1, :second))
      refute Events.cancellable?(event, ends_at)
      refute Events.cancellable?(%{event | state: :draft}, DateTime.add(ends_at, -1, :second))
      refute Events.cancellable?(%{event | state: :cancelled}, DateTime.add(ends_at, -1, :second))
    end

    test "a non-Co-host gets :not_co_host and nothing changes", %{member: member} do
      event = event_fixture(%{state: :published})

      assert {:error, :not_co_host} = Events.cancel_event(member, event)
      assert Repo.get!(Event, event.id).state == :published
    end
  end

  describe "duplicate_event/1" do
    test "copies the title, description, Venue and stream link into an unsaved Draft" do
      original =
        event_fixture(%{
          state: :published,
          published_at: ~U[2026-09-01 00:00:00Z],
          stream_url: "https://stream.example.com/live"
        })

      talk_fixture(original)

      copy = Events.duplicate_event(original)

      assert copy.id == nil
      assert copy.title == original.title
      assert copy.description == original.description
      assert copy.venue_id == original.venue_id
      assert copy.stream_url == original.stream_url
      assert copy.state == :draft
      assert copy.published_at == nil
      assert copy.starts_at == nil
      assert copy.ends_at == nil
      assert Repo.aggregate(Event, :count) == 1
    end

    test "moves 28 days later keeping the Melbourne wall-clock time across a daylight saving change" do
      original =
        event_fixture(%{
          starts_at: ~U[2026-09-24 08:00:00Z],
          ends_at: ~U[2026-09-24 11:00:00Z]
        })

      copy = Events.duplicate_event(original)

      assert copy.date_local == ~D[2026-10-22]
      assert copy.starts_time_local == ~T[18:00:00]
      assert copy.ends_time_local == ~T[21:00:00]
    end

    test "saving the copy creates a Draft at the shifted Melbourne time", %{co_host: co_host} do
      original =
        event_fixture(%{
          starts_at: ~U[2026-09-24 08:00:00Z],
          ends_at: ~U[2026-09-24 11:00:00Z]
        })

      copy = Events.duplicate_event(original)

      attrs = %{
        "title" => copy.title,
        "description" => copy.description,
        "venue_id" => copy.venue_id,
        "date_local" => Date.to_iso8601(copy.date_local),
        "starts_time_local" => Time.to_iso8601(copy.starts_time_local),
        "ends_time_local" => Time.to_iso8601(copy.ends_time_local)
      }

      assert {:ok, saved} = Events.create_event(co_host, attrs)
      assert saved.state == :draft
      assert saved.starts_at == ~U[2026-10-22 07:00:00Z]
      assert saved.ends_at == ~U[2026-10-22 10:00:00Z]
    end
  end

  describe "event slugs" do
    defp create_with(co_host, overrides) do
      Events.create_event(co_host, event_attrs(venue_fixture(), overrides))
    end

    test "are generated from the Melbourne start month, with a suffix when taken", %{
      co_host: co_host
    } do
      assert {:ok, %Event{slug: "nov-2026"}} = create_with(co_host, %{})
      assert {:ok, %Event{slug: "nov-2026-2"}} = create_with(co_host, %{})
      assert {:ok, %Event{slug: "nov-2026-3"}} = create_with(co_host, %{})
    end

    test "use the Melbourne month, not the UTC one", %{co_host: co_host} do
      attrs = %{
        "date_local" => "2026-12-01",
        "starts_time_local" => "10:30",
        "ends_time_local" => "12:00"
      }

      assert {:ok, %Event{slug: "dec-2026", starts_at: ~U[2026-11-30 23:30:00Z]}} =
               create_with(co_host, attrs)
    end

    test "a blank slug is generated, not an error", %{co_host: co_host} do
      assert {:ok, %Event{slug: "nov-2026"}} = create_with(co_host, %{"slug" => ""})
    end

    test "a Co-host supplied slug is kept", %{co_host: co_host} do
      assert {:ok, %Event{slug: "launch-night"}} =
               create_with(co_host, %{"slug" => "launch-night"})
    end

    test "the new Event form shows no slug error while it is blank" do
      changeset = Events.change_event(%Event{}, event_attrs(venue_fixture(), %{"slug" => ""}))

      assert changeset.errors[:slug] == nil
    end

    test "an existing Event requires a slug", %{co_host: co_host} do
      event = event_fixture()

      assert {:error, changeset} = Events.update_event(co_host, event, %{"slug" => ""})
      assert %{slug: ["can't be blank"]} = errors_on(changeset)
    end

    test "invalid slugs are refused", %{co_host: co_host} do
      long = String.duplicate("a", 61)

      for bad <- ["Nov-2026", "nov 2026", "12345", "-nov", "nov-", "nov--2026", "nov_2026", long] do
        assert {:error, changeset} = create_with(co_host, %{"slug" => bad})
        assert Map.has_key?(errors_on(changeset), :slug), "expected #{inspect(bad)} to be refused"
      end
    end

    test "a slug of 60 characters is accepted", %{co_host: co_host} do
      slug = String.duplicate("a", 60)

      assert {:ok, %Event{slug: ^slug}} = create_with(co_host, %{"slug" => slug})
    end

    test "a taken slug is refused", %{co_host: co_host} do
      assert {:ok, _} = create_with(co_host, %{"slug" => "launch-night"})

      assert {:error, changeset} = create_with(co_host, %{"slug" => "launch-night"})
      assert %{slug: ["has already been taken"]} = errors_on(changeset)
    end

    test "a Draft's slug can be changed", %{co_host: co_host} do
      event = event_fixture()

      assert {:ok, %Event{slug: "renamed"}} =
               Events.update_event(co_host, event, %{"slug" => "renamed"})
    end

    test "a Published Event's slug cannot be changed", %{co_host: co_host} do
      event = event_fixture(%{state: :published, slug: "fixed"})

      assert {:ok, updated} = Events.update_event(co_host, event, %{"slug" => "changed"})
      assert updated.slug == "fixed"
      assert Repo.get!(Event, event.id).slug == "fixed"
    end

    test "a stale Draft cannot rename the slug after it is Published", %{co_host: co_host} do
      draft = event_fixture(%{slug: "draft-night"})
      assert {:ok, _} = Events.publish_event(co_host, draft)

      assert {:ok, updated} = Events.update_event(co_host, draft, %{"slug" => "changed"})
      assert updated.slug == "draft-night"
      assert Repo.get!(Event, draft.id).slug == "draft-night"
    end

    test "editing the date does not change the slug", %{co_host: co_host} do
      assert {:ok, event} = create_with(co_host, %{})
      assert event.slug == "nov-2026"

      assert {:ok, updated} =
               Events.update_event(co_host, event, %{"date_local" => "2026-12-09"})

      assert updated.slug == "nov-2026"
    end

    test "duplicating leaves the slug blank" do
      assert Events.duplicate_event(event_fixture()).slug == nil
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

    test "get_event_by_slug!/2 hides a Draft from visitors and non-Co-hosts", %{
      co_host: co_host,
      member: member
    } do
      draft = event_fixture()

      assert_raise Ecto.NoResultsError, fn -> Events.get_event_by_slug!(nil, draft.slug) end
      assert_raise Ecto.NoResultsError, fn -> Events.get_event_by_slug!(member, draft.slug) end

      assert %Event{id: id, venue: %Venue{}} = Events.get_event_by_slug!(co_host, draft.slug)
      assert id == draft.id
    end

    test "get_event_by_slug!/2 returns a Published Event to everyone and raises for an unknown slug",
         %{co_host: co_host, member: member} do
      event = event_fixture(%{state: :published})

      for scope <- [nil, member, co_host] do
        assert %Event{venue: %Venue{}} = Events.get_event_by_slug!(scope, event.slug)
      end

      assert_raise Ecto.NoResultsError, fn -> Events.get_event_by_slug!(co_host, "nope") end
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

    test "Drafts are in no list, Cancelled Events are in both by end time" do
      event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z], ends_at: ~U[2026-11-18 10:00:00Z]})
      event_fixture(%{starts_at: ~U[2026-09-01 07:00:00Z], ends_at: ~U[2026-09-01 10:00:00Z]})

      upcoming =
        published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z], %{state: :cancelled})

      past = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z], %{state: :cancelled})

      assert [%Event{id: upcoming_id}] = Events.list_upcoming_events(@now)
      assert upcoming_id == upcoming.id
      assert [%Event{id: past_id}] = Events.list_past_events(@now)
      assert past_id == past.id
    end

    test "Talks on a Cancelled Event are not in the archive or Recent Talks" do
      cancelled =
        published(~U[2026-10-01 07:00:00Z], ~U[2026-10-01 10:00:00Z], %{state: :cancelled})

      talk_fixture(cancelled)

      assert Events.list_archive_talks() == []
      assert Events.list_recent_talks(@now, 6) == []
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

    test "list_archive_talks/0 returns Talks on Published Events, newest Event first, then id" do
      older = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z])
      newer = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])

      draft =
        event_fixture(%{starts_at: ~U[2026-12-01 07:00:00Z], ends_at: ~U[2026-12-01 10:00:00Z]})

      old_talk = talk_fixture(older)
      new_first = talk_fixture(newer)
      new_second = talk_fixture(newer)
      talk_fixture(draft)

      talks = Events.list_archive_talks()

      assert Enum.map(talks, & &1.id) == [new_first.id, new_second.id, old_talk.id]
      assert [%Talk{event: %Event{}, speakers: [%Speaker{}]} | _] = talks
    end

    test "list_recent_talks/2 returns Talks on ended Published Events, newest first, up to the limit" do
      older = published(~U[2026-09-01 07:00:00Z], ~U[2026-09-01 10:00:00Z])
      newer = published(~U[2026-10-01 07:00:00Z], ~U[2026-10-01 10:00:00Z])
      upcoming = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])

      draft =
        event_fixture(%{starts_at: ~U[2026-10-15 07:00:00Z], ends_at: ~U[2026-10-15 10:00:00Z]})

      old_talk = talk_fixture(older)
      new_talk = talk_fixture(newer)
      talk_fixture(upcoming)
      talk_fixture(draft)

      assert Enum.map(Events.list_recent_talks(@now, 6), & &1.id) == [new_talk.id, old_talk.id]

      assert [%Talk{id: id, event: %Event{}, speakers: [%Speaker{}]}] =
               Events.list_recent_talks(@now, 1)

      assert id == new_talk.id
    end

    test "archive and recent Talks keep Events with the same start apart, higher Event id first" do
      starts_at = ~U[2026-10-01 07:00:00Z]
      ends_at = ~U[2026-10-01 10:00:00Z]
      first = published(starts_at, ends_at)
      second = published(starts_at, ends_at)

      first_a = talk_fixture(first)
      second_a = talk_fixture(second)
      first_b = talk_fixture(first)
      second_b = talk_fixture(second)
      expected = [second_a.id, second_b.id, first_a.id, first_b.id]

      assert Enum.map(Events.list_archive_talks(), & &1.id) == expected
      assert Enum.map(Events.list_recent_talks(@now, 6), & &1.id) == expected
    end

    test "a Talk on an Event that ends exactly now is recent" do
      ended = published(~U[2026-11-09 21:00:00Z], @now)
      talk = talk_fixture(ended)

      assert [%Talk{id: id}] = Events.list_recent_talks(@now, 6)
      assert id == talk.id
    end
  end

  describe "list_calendar_events/1" do
    @calendar_now ~U[2026-11-10 00:00:00Z]

    test "returns Published and Cancelled Events that are upcoming or ended within the last 365 days" do
      recent = published(~U[2026-01-01 07:00:00Z], ~U[2026-01-01 10:00:00Z])

      cancelled =
        published(~U[2026-12-01 07:00:00Z], ~U[2026-12-01 10:00:00Z], %{state: :cancelled})

      upcoming = published(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z])

      assert [first, second, third] = Events.list_calendar_events(@calendar_now)
      assert [first.id, second.id, third.id] == [recent.id, upcoming.id, cancelled.id]
      assert %Venue{} = first.venue
    end

    test "never returns a Draft" do
      event_fixture(%{starts_at: ~U[2026-11-18 07:00:00Z], ends_at: ~U[2026-11-18 10:00:00Z]})

      assert Events.list_calendar_events(@calendar_now) == []
    end

    test "the 365 day window is measured from the end time" do
      cutoff = ~U[2025-11-10 00:00:00Z]
      published(~U[2025-11-09 20:00:00Z], cutoff)
      inside = published(~U[2025-11-09 20:00:00Z], ~U[2025-11-10 00:00:01Z])

      assert [%Event{id: id}] = Events.list_calendar_events(@calendar_now)
      assert id == inside.id
    end
  end

  describe "talk visibility and scheduling" do
    test "a Draft Event's Talk is returned to a linked Speaker and a Co-host only", ctx do
      linked = member_fixture()
      talk = talk_fixture(event_fixture(), %{speakers: [%Speaker{member_id: linked.id}]})

      assert Events.get_talk!(Scope.for_member(linked), talk.id).id == talk.id
      assert Events.get_talk!(ctx.co_host, talk.id).id == talk.id

      assert_raise Ecto.NoResultsError, fn -> Events.get_talk!(ctx.member, talk.id) end
      assert_raise Ecto.NoResultsError, fn -> Events.get_talk!(nil, talk.id) end
    end

    test "a Published Event's Talk is returned to everyone", ctx do
      talk = talk_fixture(event_fixture(%{state: :published}))

      assert Events.get_talk!(nil, talk.id).id == talk.id
      assert Events.get_talk!(ctx.member, talk.id).id == talk.id
    end

    test "schedulable?/2 and list_schedulable_events/1 take Draft and Published Events not yet ended" do
      now = DateTime.utc_now(:second)
      later = event_fixture(%{starts_at: DateTime.add(now, 10, :day)})
      sooner = event_fixture(%{state: :published, starts_at: DateTime.add(now, 2, :day)})
      cancelled = event_fixture(%{state: :cancelled})
      ended_at = DateTime.add(now, -1, :hour)

      ended =
        event_fixture(%{
          state: :published,
          starts_at: DateTime.add(ended_at, -2, :hour),
          ends_at: ended_at
        })

      assert Enum.map(Events.list_schedulable_events(now), & &1.id) == [sooner.id, later.id]
      assert Events.schedulable?(later, now)
      assert Events.schedulable?(sooner, now)
      refute Events.schedulable?(cancelled, now)
      refute Events.schedulable?(ended, now)
    end
  end

  describe "talks" do
    setup do
      %{event: event_fixture(), speaker: member_fixture(%{display_name: "Ada Lovelace"})}
    end

    defp talk_attrs(speakers, overrides \\ %{}) do
      Map.merge(
        %{
          "title" => "Supervision trees",
          "abstract" => "Let it crash.",
          "length" => "lightning",
          "speakers" => speakers
        },
        overrides
      )
    end

    test "a Co-host creates a Talk with a linked and a guest Speaker", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx

      attrs =
        talk_attrs(%{
          "0" => %{"member_id" => speaker.id},
          "1" => %{"name" => "Grace Hopper", "link_url" => "https://example.com/grace"}
        })

      assert {:ok, %Talk{} = talk} = Events.create_talk(co_host, event, attrs)
      assert talk.event_id == event.id
      assert talk.length == :lightning

      assert [linked, guest] = Events.get_talk!(co_host, talk.id).speakers
      assert Speaker.display_name(linked) == "Ada Lovelace"
      assert linked.name == nil
      assert Speaker.display_name(guest) == "Grace Hopper"
      assert guest.link_url == "https://example.com/grace"
    end

    test "the Event comes from the route, never from the attrs", ctx do
      %{co_host: co_host, event: event} = ctx
      other = event_fixture()
      attrs = talk_attrs(%{"0" => %{"name" => "Guest"}}, %{"event_id" => other.id})

      assert {:ok, talk} = Events.create_talk(co_host, event, attrs)
      assert talk.event_id == event.id
      assert Events.list_talks_for_event(other) == []
    end

    test "edits the title and length, and adds, removes and swaps Speakers", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx

      {:ok, created} =
        Events.create_talk(
          co_host,
          event,
          talk_attrs(%{"0" => %{"name" => "Guest one"}, "1" => %{"name" => "Guest two"}})
        )

      talk = Events.get_talk!(co_host, created.id)
      [first, second] = talk.speakers

      attrs = %{
        "title" => "Renamed",
        "length" => "full",
        "speakers" => %{
          "0" => %{"id" => first.id, "name" => "", "member_id" => speaker.id},
          "1" => %{"id" => second.id, "name" => "Guest two"},
          "2" => %{"name" => "Guest three"}
        }
      }

      assert {:ok, _} = Events.update_talk(co_host, talk, attrs)

      updated = Events.get_talk!(co_host, talk.id)
      assert updated.title == "Renamed"
      assert updated.length == :full

      assert Enum.map(updated.speakers, &Speaker.display_name/1) == [
               "Ada Lovelace",
               "Guest two",
               "Guest three"
             ]

      [_, _, third] = updated.speakers

      attrs = %{
        "speakers" => %{
          "0" => %{"id" => first.id},
          "1" => %{"id" => second.id},
          "2" => %{"id" => third.id}
        },
        "speakers_drop" => ["1", "2"]
      }

      assert {:ok, _} = Events.update_talk(co_host, updated, attrs)
      assert [only] = Events.get_talk!(co_host, talk.id).speakers
      assert only.id == first.id
      assert Repo.aggregate(Speaker, :count) == 1
    end

    test "deleting a Talk deletes its Speakers", %{co_host: co_host, event: event} do
      talk = talk_fixture(event)
      keep = talk_fixture(event)

      assert {:ok, _} = Events.delete_talk(co_host, talk)
      assert Repo.get(Talk, talk.id) == nil
      assert Repo.aggregate(Speaker, :count) == length(keep.speakers)
    end

    test "refuses a Talk with no Speakers", %{co_host: co_host, event: event} do
      assert {:error, changeset} = Events.create_talk(co_host, event, talk_attrs(%{}))
      assert %{speakers: ["can't be blank"]} = errors_on(changeset)
      assert Repo.aggregate(Talk, :count) == 0
    end

    test "requires a title, abstract and length and caps their size", ctx do
      %{co_host: co_host, event: event} = ctx
      assert {:error, changeset} = Events.create_talk(co_host, event, %{})
      assert %{title: [_], abstract: [_], length: [_]} = errors_on(changeset)

      attrs =
        talk_attrs(%{"0" => %{"name" => "G"}}, %{
          "title" => String.duplicate("a", 121),
          "abstract" => String.duplicate("a", 5001)
        })

      assert {:error, changeset} = Events.create_talk(co_host, event, attrs)
      assert %{title: [_], abstract: [_]} = errors_on(changeset)
    end

    test "a Member Speaker is saved with the guest fields cleared", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx

      attrs =
        talk_attrs(%{
          "0" => %{
            "kind" => "member",
            "member_id" => speaker.id,
            "name" => "Stray",
            "link_url" => "https://example.com"
          }
        })

      assert {:ok, talk} = Events.create_talk(co_host, event, attrs)
      assert [linked] = Events.get_talk!(co_host, talk.id).speakers
      assert linked.member_id == speaker.id
      assert linked.name == nil
      assert linked.link_url == nil
    end

    test "a guest Speaker is saved with the Member cleared", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx

      attrs =
        talk_attrs(%{"0" => %{"kind" => "guest", "member_id" => speaker.id, "name" => "Grace"}})

      assert {:ok, talk} = Events.create_talk(co_host, event, attrs)
      assert [guest] = Events.get_talk!(co_host, talk.id).speakers
      assert guest.member_id == nil
      assert guest.name == "Grace"
    end

    test "a guest with only a name and no kind is saved as a guest", ctx do
      %{co_host: co_host, event: event} = ctx
      attrs = talk_attrs(%{"0" => %{"name" => "Grace"}})

      assert {:ok, talk} = Events.create_talk(co_host, event, attrs)
      assert [%{member_id: nil, name: "Grace"}] = Events.get_talk!(co_host, talk.id).speakers
    end

    test "a Speaker with a member_id and a name but no kind is saved as linked", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx
      attrs = talk_attrs(%{"0" => %{"member_id" => speaker.id, "name" => "Dropped"}})

      assert {:ok, talk} = Events.create_talk(co_host, event, attrs)
      assert [%{member_id: member_id, name: nil}] = Events.get_talk!(co_host, talk.id).speakers
      assert member_id == speaker.id
    end

    test "updating a linked Speaker to a guest clears the Member", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: speaker.id}]})
      talk = Events.get_talk!(co_host, talk.id)
      [linked] = talk.speakers

      attrs = talk_attrs(%{"0" => %{"id" => linked.id, "kind" => "guest", "name" => "Grace"}})

      assert {:ok, _} = Events.update_talk(co_host, talk, attrs)
      assert [%{member_id: nil, name: "Grace"}] = Events.get_talk!(co_host, talk.id).speakers
    end

    test "updating a Speaker to a Member row with no Member is refused", ctx do
      %{co_host: co_host, event: event} = ctx
      talk = talk_fixture(event, %{speakers: [%Speaker{name: "Grace"}]})
      talk = Events.get_talk!(co_host, talk.id)
      [guest] = talk.speakers

      attrs =
        talk_attrs(%{"0" => %{"id" => guest.id, "kind" => "member", "member_id" => ""}})

      assert {:error, changeset} = Events.update_talk(co_host, talk, attrs)
      assert %{speakers: [%{member_id: ["choose a Member"]}]} = errors_on(changeset)
      assert [%{name: "Grace"}] = Events.get_talk!(co_host, talk.id).speakers
    end

    test "a Member Speaker needs a Member", %{co_host: co_host, event: event} do
      attrs = talk_attrs(%{"0" => %{"kind" => "member", "member_id" => ""}})

      assert {:error, changeset} = Events.create_talk(co_host, event, attrs)
      assert %{speakers: [%{member_id: ["choose a Member"]}]} = errors_on(changeset)
      assert Repo.aggregate(Talk, :count) == 0
    end

    test "a guest Speaker needs a name", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx
      attrs = talk_attrs(%{"0" => %{"kind" => "guest", "member_id" => speaker.id, "name" => ""}})

      assert {:error, changeset} = Events.create_talk(co_host, event, attrs)
      assert %{speakers: [%{name: ["can't be blank"]}]} = errors_on(changeset)
      assert Repo.aggregate(Talk, :count) == 0
    end

    test "switching a Speaker between Member and guest clears the other fields", ctx do
      %{co_host: co_host, event: event, speaker: speaker} = ctx

      talk =
        talk_fixture(event, %{
          speakers: [%Speaker{name: "Grace", link_url: "https://example.com"}]
        })

      talk = Events.get_talk!(co_host, talk.id)
      [guest] = talk.speakers

      to_member =
        talk_attrs(%{"0" => %{"id" => guest.id, "kind" => "member", "member_id" => speaker.id}})

      assert {:ok, _} = Events.update_talk(co_host, talk, to_member)

      assert [%{member_id: member_id, name: nil, link_url: nil}] =
               Events.get_talk!(co_host, talk.id).speakers

      assert member_id == speaker.id
    end

    test "a guest link must be https", %{co_host: co_host, event: event} do
      for bad <- ["http://example.com", "example.com", "https://"] do
        attrs = talk_attrs(%{"0" => %{"name" => "Guest", "link_url" => bad}})
        assert {:error, changeset} = Events.create_talk(co_host, event, attrs)
        assert %{speakers: [%{link_url: ["must be an https link"]}]} = errors_on(changeset)
      end
    end

    test "a non-Co-host cannot create, update or delete a Talk", ctx do
      %{member: member, co_host: co_host, event: event} = ctx
      talk = talk_fixture(event, %{title: "Original"})
      attrs = talk_attrs(%{"0" => %{"name" => "Guest"}})

      assert {:error, :not_co_host} = Events.create_talk(member, event, attrs)
      assert {:error, :not_co_host} = Events.update_talk(member, talk, %{"title" => "Changed"})
      assert {:error, :not_co_host} = Events.delete_talk(member, talk)

      assert [%Talk{title: "Original"}] = Events.list_talks_for_event(event)
      assert {:ok, _} = Events.update_talk(co_host, talk, %{"title" => "Changed"})
    end

    test "a revoked Co-host with a stale scope cannot update a Talk", %{
      co_host: co_host,
      event: event
    } do
      talk = talk_fixture(event, %{title: "Original"})
      Repo.update_all(from(m in Member, where: m.id == ^co_host.member.id), set: [co_host: false])

      assert {:error, :not_co_host} = Events.update_talk(co_host, talk, %{"title" => "Changed"})
      assert Repo.get!(Talk, talk.id).title == "Original"
    end

    test "list_talks_for_event/1 orders by id and only returns that Event's Talks", ctx do
      %{event: event} = ctx
      first = talk_fixture(event)
      second = talk_fixture(event)
      talk_fixture(event_fixture())

      assert [first.id, second.id] == Enum.map(Events.list_talks_for_event(event), & &1.id)
    end

    test "get_talk!/2 hides a Talk on a Draft Event from everyone but a Co-host", ctx do
      %{co_host: co_host, member: member, event: event} = ctx
      draft_talk = talk_fixture(event)
      published_talk = talk_fixture(event_fixture(%{state: :published}))

      assert_raise Ecto.NoResultsError, fn -> Events.get_talk!(nil, draft_talk.id) end
      assert_raise Ecto.NoResultsError, fn -> Events.get_talk!(member, draft_talk.id) end
      assert %Talk{} = Events.get_talk!(co_host, draft_talk.id)

      assert %Talk{id: id} = Events.get_talk!(nil, published_talk.id)
      assert id == published_talk.id
      assert %Talk{event: %Event{venue: %Venue{}}} = Events.get_talk!(member, published_talk.id)
    end
  end

  describe "talk media and details" do
    @video_id "dQw4w9WgXcQ"

    setup do
      event = event_fixture(%{state: :published})
      linked = member_fixture(%{display_name: "Ada Lovelace"})
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: linked.id}]})
      %{event: event, talk: talk, linked: Scope.for_member(linked)}
    end

    for {label, url} <- [
          {"a watch link", "https://www.youtube.com/watch?v=dQw4w9WgXcQ"},
          {"a watch link with the id after other params",
           "https://www.youtube.com/watch?feature=shared&v=dQw4w9WgXcQ&t=42s"},
          {"a mobile link", "https://m.youtube.com/watch?v=dQw4w9WgXcQ"},
          {"a short link with a tracking param", "https://youtu.be/dQw4w9WgXcQ?si=x"},
          {"an embed link", "https://www.youtube.com/embed/dQw4w9WgXcQ"},
          {"a live link", "https://www.youtube.com/live/dQw4w9WgXcQ"},
          {"a nocookie embed link", "https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"},
          {"a link with surrounding whitespace", "  https://youtu.be/dQw4w9WgXcQ  "}
        ] do
      test "accepts #{label}", %{talk: talk, linked: linked} do
        assert {:ok, saved} =
                 Events.update_talk_details(linked, talk, %{"video_url" => unquote(url)})

        assert Talk.youtube_id(saved.video_url) == @video_id
        assert saved.video_url == String.trim(unquote(url))
      end
    end

    for {label, url} <- [
          {"a Vimeo link", "https://vimeo.com/123456789"},
          {"an http YouTube link", "http://www.youtube.com/watch?v=dQw4w9WgXcQ"},
          {"a look-alike host", "https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ"},
          {"a look-alike userinfo", "https://youtube.com@evil.example/watch?v=dQw4w9WgXcQ"},
          {"a YouTube link without an id", "https://www.youtube.com/watch"},
          {"a YouTube link with a short id", "https://www.youtube.com/watch?v=abc"},
          {"a shorts link", "https://www.youtube.com/shorts/dQw4w9WgXcQ"},
          {"a bare path on youtube.com", "https://www.youtube.com/dQw4w9WgXcQ"},
          {"text that is not a link", "my video"}
        ] do
      test "refuses #{label}", %{talk: talk, linked: linked} do
        assert {:error, changeset} =
                 Events.update_talk_details(linked, talk, %{"video_url" => unquote(url)})

        assert %{video_url: ["must be a YouTube link"]} = errors_on(changeset)
      end
    end

    test "youtube_id/1 reads the id from the query however the link is shaped" do
      assert Talk.youtube_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&v=aaaaaaaaaaa") ==
               "aaaaaaaaaaa"

      assert Talk.youtube_id("https://www.youtube.com/watch?v=%zz") == nil
      assert Talk.youtube_id("https://www.youtube.com/watch?") == nil

      assert Talk.youtube_id("https://www.youtube.com/watch?v=%FF%FE%FD%FC%FB%FA%F9%F8%F7%F6%F5") ==
               nil

      assert Talk.youtube_id(<<255, 254>>) == nil
      assert Talk.youtube_id(nil) == nil
    end

    test "slides_link/1 accepts https with any scheme case and refuses the rest" do
      assert Talk.slides_link("https://example.com/s") == "https://example.com/s"
      assert Talk.slides_link("HTTPS://example.com/s") == "HTTPS://example.com/s"
      assert Talk.slides_link("http://example.com/s") == nil
      assert Talk.slides_link("javascript:alert(1)") == nil
      assert Talk.slides_link("https://") == nil
      assert Talk.slides_link(<<255, 254>>) == nil
      assert Talk.slides_link(nil) == nil
    end

    test "invalid UTF-8 in either link is a changeset error, not a crash", ctx do
      %{talk: talk, linked: linked} = ctx
      bad = <<255, 254>>

      assert {:error, changeset} =
               Events.update_talk_details(linked, talk, %{"video_url" => bad, "slides_url" => bad})

      assert %{video_url: ["must be a YouTube link"], slides_url: ["must be an https link"]} =
               errors_on(changeset)
    end

    test "accepts a slides link with an uppercase scheme", %{talk: talk, linked: linked} do
      assert {:ok, saved} =
               Events.update_talk_details(linked, talk, %{"slides_url" => "HTTPS://example.com/x"})

      assert saved.slides_url == "HTTPS://example.com/x"
    end

    test "refuses a slides link that is not https", %{talk: talk, linked: linked} do
      assert {:error, changeset} =
               Events.update_talk_details(linked, talk, %{"slides_url" => "http://example.com/s"})

      assert %{slides_url: ["must be an https link"]} = errors_on(changeset)
    end

    test "a linked Speaker updates the title, abstract, video and slides", ctx do
      %{talk: talk, linked: linked} = ctx

      attrs = %{
        "title" => "Renamed",
        "abstract" => "New abstract.",
        "video_url" => "https://youtu.be/dQw4w9WgXcQ",
        "slides_url" => "https://example.com/slides"
      }

      assert {:ok, saved} = Events.update_talk_details(linked, talk, attrs)
      assert saved.title == "Renamed"

      stored = Events.get_talk!(linked, talk.id)
      assert stored.abstract == "New abstract."
      assert stored.video_url == "https://youtu.be/dQw4w9WgXcQ"
      assert stored.slides_url == "https://example.com/slides"
    end

    test "a Co-host updates a Talk they do not speak on", %{co_host: co_host, talk: talk} do
      assert {:ok, saved} =
               Events.update_talk_details(co_host, talk, %{"title" => "By a Co-host"})

      assert saved.title == "By a Co-host"
    end

    test "clearing the video and slides stores nothing", %{talk: talk, linked: linked} do
      {:ok, _} =
        Events.update_talk_details(linked, talk, %{
          "video_url" => "https://youtu.be/dQw4w9WgXcQ",
          "slides_url" => "https://example.com/slides"
        })

      assert {:ok, saved} =
               Events.update_talk_details(linked, talk, %{"video_url" => "", "slides_url" => ""})

      assert saved.video_url == nil
      assert saved.slides_url == nil
    end

    test "title and abstract are required", %{talk: talk, linked: linked} do
      assert {:error, changeset} =
               Events.update_talk_details(linked, talk, %{"title" => "", "abstract" => ""})

      assert %{title: ["can't be blank"], abstract: ["can't be blank"]} = errors_on(changeset)
    end

    test "event_id, length and speakers in the attrs change nothing", ctx do
      %{talk: talk, linked: linked, event: event} = ctx
      other = event_fixture()

      attrs = %{
        "title" => "Renamed",
        "event_id" => other.id,
        "length" => "lightning",
        "speakers" => %{"0" => %{"name" => "Intruder"}}
      }

      assert {:ok, _saved} = Events.update_talk_details(linked, talk, attrs)

      stored = Events.get_talk!(linked, talk.id)
      assert stored.title == "Renamed"
      assert stored.event_id == event.id
      assert stored.length == :full
      assert Enum.map(stored.speakers, & &1.id) == Enum.map(talk.speakers, & &1.id)
    end

    test "a Member who is not a Speaker is refused", %{talk: talk, member: member} do
      assert {:error, :not_allowed} = Events.update_talk_details(member, talk, %{"title" => "X"})
      assert Events.get_talk!(member, talk.id).title == talk.title
    end

    test "a guest Speaker's Talk is refused to a Member", %{event: event, member: member} do
      guest_talk = talk_fixture(event)

      assert {:error, :not_allowed} =
               Events.update_talk_details(member, guest_talk, %{"title" => "X"})
    end

    test "a revoked Co-host is refused even with a stale scope", ctx do
      %{co_host: co_host, talk: talk} = ctx
      Repo.update!(Ecto.Changeset.change(co_host.member, co_host: false))

      assert {:error, :not_allowed} = Events.update_talk_details(co_host, talk, %{"title" => "X"})
    end

    test "a Speaker removed after the Talk was loaded is refused", ctx do
      %{talk: talk, linked: linked} = ctx
      Repo.delete_all(Speaker)

      assert {:error, :not_allowed} = Events.update_talk_details(linked, talk, %{"title" => "X"})
    end

    test "a deleted Talk raises cleanly", %{talk: talk, linked: linked} do
      Repo.delete!(talk)

      assert_raise Ecto.NoResultsError, fn ->
        Events.update_talk_details(linked, talk, %{"title" => "X"})
      end
    end

    test "can_edit_talk?/2 allows a Co-host and a linked Speaker only", ctx do
      %{co_host: co_host, member: member, linked: linked, talk: talk} = ctx
      talk = Events.get_talk!(co_host, talk.id)

      assert Events.can_edit_talk?(co_host, talk)
      assert Events.can_edit_talk?(linked, talk)
      refute Events.can_edit_talk?(member, talk)
      refute Events.can_edit_talk?(nil, talk)
    end

    test "media_pending?/2 holds until four weeks after the Event ends", %{event: event} do
      ends_at = ~U[2026-11-18 10:00:00Z]
      deadline = DateTime.add(ends_at, 28, :day)
      event = Repo.update!(Ecto.Changeset.change(event, ends_at: ends_at))
      talk = %Talk{event: event}

      assert Events.media_pending?(talk, DateTime.add(ends_at, -1, :hour))
      assert Events.media_pending?(talk, DateTime.add(deadline, -1, :second))
      refute Events.media_pending?(talk, deadline)
      refute Events.media_pending?(talk, DateTime.add(deadline, 1, :second))
    end

    test "media_pending?/2 is false for a Cancelled or Draft Event", %{event: event} do
      now = DateTime.add(event.ends_at, -1, :hour)

      refute Events.media_pending?(%Talk{event: %{event | state: :cancelled}}, now)
      refute Events.media_pending?(%Talk{event: %{event | state: :draft}}, now)
    end
  end

  describe "RSVPs" do
    defp published_event(attrs \\ %{}), do: event_fixture(Map.put(attrs, :state, :published))

    defp started_event do
      starts_at = DateTime.add(DateTime.utc_now(:second), -1, :second)
      published_event(%{starts_at: starts_at, ends_at: DateTime.add(starts_at, 3, :hour)})
    end

    test "rsvp/3 records the Member's answer", %{member: member} do
      event = published_event()

      assert {:ok, %Rsvp{state: :going}} = Events.rsvp(member, event, :going)
      assert Events.get_rsvp_state(member, event) == :going
    end

    test "rsvp/3 changes an answer instead of adding another", %{member: member} do
      event = published_event()

      {:ok, _} = Events.rsvp(member, event, :going)
      assert {:ok, %Rsvp{state: :maybe}} = Events.rsvp(member, event, :maybe)

      assert Events.get_rsvp_state(member, event) == :maybe
      assert Repo.aggregate(Rsvp, :count) == 1
    end

    test "rsvp/3 is refused once the Event has started", %{member: member} do
      event = started_event()

      assert {:error, :rsvps_closed} = Events.rsvp(member, event, :going)
      assert Events.get_rsvp_state(member, event) == nil
    end

    test "rsvp/3 checks the stored Event, not the struct passed in", %{member: member} do
      event = published_event()
      started = started_event()

      Repo.update_all(from(e in Event, where: e.id == ^event.id),
        set: [starts_at: started.starts_at]
      )

      assert {:error, :rsvps_closed} = Events.rsvp(member, event, :going)
    end

    test "rsvp/3 is refused on a Cancelled Event", %{member: member} do
      event = event_fixture(%{state: :cancelled})

      assert {:error, :rsvps_closed} = Events.rsvp(member, event, :going)
      assert Repo.aggregate(Rsvp, :count) == 0
    end

    test "rsvp/3 is refused on a Draft, even for a Co-host", %{co_host: co_host} do
      draft = event_fixture()

      assert {:error, :rsvps_closed} = Events.rsvp(co_host, draft, :going)
      assert Repo.aggregate(Rsvp, :count) == 0
    end

    test "rsvps_open?/2 is false at exactly the start and after it" do
      event = published_event()
      starts_at = event.starts_at

      assert Events.rsvps_open?(event, DateTime.add(starts_at, -1, :second))
      refute Events.rsvps_open?(event, starts_at)
      refute Events.rsvps_open?(event, DateTime.add(starts_at, 1, :second))
    end

    test "rsvps_open?/2 is false for a Draft" do
      refute Events.rsvps_open?(event_fixture(), DateTime.utc_now())
    end

    test "rsvp_check_delay_ms/2 counts down to the start and is capped at 24 hours" do
      event = published_event()
      starts_at = event.starts_at

      assert Events.rsvp_check_delay_ms(event, DateTime.add(starts_at, -90, :second)) == 90_000
      assert Events.rsvp_check_delay_ms(event, DateTime.add(starts_at, -3, :day)) == 86_400_000
      assert Events.rsvp_check_delay_ms(event, DateTime.add(starts_at, 1, :second)) == 0
    end

    test "get_rsvp_state/2 is nil for a visitor and the Member's answer otherwise", %{
      member: member
    } do
      event = published_event()
      rsvp_fixture(event, member.member, :not_going)

      assert Events.get_rsvp_state(nil, event) == nil
      assert Events.get_rsvp_state(member, event) == :not_going
      assert Events.get_rsvp_state(Scope.for_member(member_fixture()), event) == nil
    end

    test "rsvp_totals/1 counts Going and Maybe and ignores Not going", %{member: member} do
      event = published_event()
      other = published_event()
      rsvp_fixture(event, member.member, :going)
      rsvp_fixture(event, member_fixture(), :going)
      rsvp_fixture(event, member_fixture(), :maybe)
      rsvp_fixture(event, member_fixture(), :not_going)
      rsvp_fixture(other, member.member, :going)

      assert Events.rsvp_totals(event) == %{going: 2, maybe: 1}
      assert Events.rsvp_totals(published_event()) == %{going: 0, maybe: 0}
    end

    test "rsvp_totals/1 includes a second Member's new RSVP", %{member: member} do
      event = published_event()
      {:ok, _} = Events.rsvp(member, event, :maybe)
      {:ok, _} = Events.rsvp(Scope.for_member(member_fixture()), event, :going)

      assert Events.rsvp_totals(event) == %{going: 1, maybe: 1}
    end
  end

  describe "list_attendees/2" do
    defp rsvp_member(event, state, attrs \\ %{}) do
      member = member_fixture(Map.put_new(attrs, :visible, true))
      rsvp_fixture(event, member, state)
      member
    end

    test "groups Visible Going and Maybe Members by display name", %{member: member} do
      event = event_fixture(%{state: :published})
      zed = rsvp_member(event, :going, %{display_name: "zed"})
      amy = rsvp_member(event, :going, %{display_name: "Amy"})
      bob = rsvp_member(event, :maybe, %{display_name: "Bob"})

      assert %{going: going, maybe: maybe} = Events.list_attendees(member, event)
      assert Enum.map(going, & &1.id) == [amy.id, zed.id]
      assert Enum.map(maybe, & &1.id) == [bob.id]
    end

    test "omits hidden Members and Not going", %{member: member} do
      event = event_fixture(%{state: :published})
      rsvp_member(event, :going, %{visible: false})
      rsvp_member(event, :not_going)
      other = event_fixture(%{state: :published})
      rsvp_member(other, :going)

      assert Events.list_attendees(member, event) == %{going: [], maybe: []}
    end

    test "loads only the fields the list shows", %{member: member} do
      event = event_fixture(%{state: :published})
      rsvp_member(event, :going, %{role: "Engineer", hiring: true})

      assert %{going: [attendee]} = Events.list_attendees(member, event)
      assert attendee.role == "Engineer"
      assert Member.status_labels(attendee) == ["Hiring"]

      assert attendee |> Map.keys() |> Enum.sort() ==
               ~w(display_name happy_to_mentor hiring id looking_for_work open_to_speaking role)a
    end

    test "refuses a visitor" do
      event = event_fixture(%{state: :published})

      assert_raise FunctionClauseError, fn -> apply(Events, :list_attendees, [nil, event]) end
    end
  end

  describe "emails" do
    defp enqueued(email) do
      for job <- all_enqueued(worker: EmailWorker), job.args["email"] == email, do: job.args
    end

    defp local_date(days_ahead) do
      DateTime.utc_now()
      |> DateTime.add(days_ahead, :day)
      |> MelbourneTime.to_local()
      |> DateTime.to_date()
      |> Date.to_iso8601()
    end

    defp new_times_attrs do
      %{
        "date_local" => local_date(14),
        "starts_time_local" => "18:00",
        "ends_time_local" => "21:00"
      }
    end

    defp attendee(event, state \\ :going) do
      member = member_fixture()
      rsvp_fixture(event, member, state)
      member
    end

    defp notice_recipients do
      assert_receive {:emails, batch}
      refute_received {:emails, _}
      batch |> Enum.flat_map(& &1.to) |> Enum.map(&elem(&1, 1)) |> Enum.sort()
    end

    test "Going and Maybe from no answer each enqueue one confirmation", %{member: member} do
      event = published_event()
      other = Scope.for_member(member_fixture())

      {:ok, _} = Events.rsvp(member, event, :going)
      {:ok, _} = Events.rsvp(other, event, :maybe)

      assert enqueued("confirmation") |> Enum.sort_by(& &1["member_id"]) == [
               %{
                 "email" => "confirmation",
                 "event_id" => event.id,
                 "member_id" => member.member.id
               },
               %{
                 "email" => "confirmation",
                 "event_id" => event.id,
                 "member_id" => other.member.id
               }
             ]
    end

    test "Not going enqueues nothing", %{member: member} do
      {:ok, _} = Events.rsvp(member, published_event(), :not_going)

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "changing between Going and Maybe or repeating an answer enqueues nothing", %{
      member: member
    } do
      event = published_event()
      rsvp_fixture(event, member.member, :going)

      {:ok, _} = Events.rsvp(member, event, :maybe)
      {:ok, _} = Events.rsvp(member, event, :going)
      {:ok, _} = Events.rsvp(member, event, :going)

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "Not going to Going enqueues one confirmation", %{member: member} do
      event = published_event()
      rsvp_fixture(event, member.member, :not_going)

      {:ok, _} = Events.rsvp(member, event, :going)

      assert [%{"member_id" => member_id}] = enqueued("confirmation")
      assert member_id == member.member.id
    end

    test "Going, Not going, Going in quick succession enqueues one confirmation", %{
      member: member
    } do
      event = published_event()

      {:ok, _} = Events.rsvp(member, event, :going)
      {:ok, _} = Events.rsvp(member, event, :not_going)
      {:ok, _} = Events.rsvp(member, event, :going)

      assert [_] = enqueued("confirmation")
    end

    test "a refused RSVP enqueues nothing", %{member: member} do
      draft = event_fixture()

      assert {:error, :rsvps_closed} = Events.rsvp(member, draft, :going)
      assert all_enqueued(worker: EmailWorker) == []
    end

    test "changing the start, end or Venue of an upcoming Published Event enqueues one change",
         %{co_host: co_host} do
      venue = venue_fixture()

      for attrs <- [
            new_times_attrs(),
            %{"date_local" => "2099-01-01"},
            %{"ends_time_local" => "22:00"},
            %{"venue_id" => venue.id}
          ] do
        event =
          published_event(%{
            starts_at: ~U[2098-12-31 07:00:00Z],
            ends_at: ~U[2098-12-31 10:00:00Z]
          })

        member = attendee(event)

        assert {:ok, _} = Events.update_event(co_host, event, attrs)

        assert enqueued("changed") == [
                 %{
                   "email" => "changed",
                   "event_id" => event.id,
                   "chunk" => 0,
                   "member_ids" => [member.id]
                 }
               ]

        Repo.delete_all(Oban.Job)
      end
    end

    test "two time changes in a row insert one change job per chunk", %{co_host: co_host} do
      event = published_event()
      for _ <- 1..101, do: attendee(event)

      assert {:ok, _} = Events.update_event(co_host, event, new_times_attrs())

      assert {:ok, _} =
               Events.update_event(co_host, event, %{"date_local" => local_date(20)})

      assert enqueued("changed") |> Enum.map(& &1["chunk"]) |> Enum.sort() == [0, 1]
    end

    test "a form-shaped title edit enqueues nothing and keeps the times", %{co_host: co_host} do
      event = published_event()
      attendee(event)
      starts_local = MelbourneTime.to_local(event.starts_at)
      ends_local = MelbourneTime.to_local(event.ends_at)

      for {starts, ends} <- [
            {Time.to_iso8601(DateTime.to_time(starts_local)),
             Time.to_iso8601(DateTime.to_time(ends_local))},
            {Calendar.strftime(starts_local, "%H:%M"), Calendar.strftime(ends_local, "%H:%M")}
          ] do
        attrs = %{
          "title" => "Renamed #{starts}",
          "date_local" => starts_local |> DateTime.to_date() |> Date.to_iso8601(),
          "starts_time_local" => starts,
          "ends_time_local" => ends
        }

        assert {:ok, updated} = Events.update_event(co_host, event, attrs)
        assert updated.title == "Renamed #{starts}"
        assert updated.starts_at == event.starts_at
        assert updated.ends_at == event.ends_at
      end

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "a change job waits five minutes", %{co_host: co_host} do
      event = published_event()
      attendee(event)

      assert {:ok, _} = Events.update_event(co_host, event, new_times_attrs())

      assert [%Oban.Job{state: "scheduled", scheduled_at: scheduled_at}] =
               all_enqueued(worker: EmailWorker)

      assert DateTime.diff(scheduled_at, DateTime.utc_now()) in 295..300
    end

    test "changing the title or description enqueues nothing", %{co_host: co_host} do
      event = published_event()
      attendee(event)

      assert {:ok, _} =
               Events.update_event(co_host, event, %{title: "Renamed", description: "New"})

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "a time change on a Draft, Cancelled or started Event enqueues nothing", %{
      co_host: co_host
    } do
      today = DateTime.utc_now() |> MelbourneTime.to_local() |> DateTime.to_date()
      started = today |> MelbourneTime.day_range() |> elem(0)

      started_event =
        published_event(%{starts_at: started, ends_at: DateTime.add(started, 3, :hour)})

      draft = event_fixture()
      cancelled = event_fixture(%{state: :cancelled})
      for event <- [draft, cancelled, started_event], do: attendee(event)

      assert {:ok, _} = Events.update_event(co_host, draft, new_times_attrs())
      assert {:ok, _} = Events.update_event(co_host, cancelled, new_times_attrs())

      assert {:ok, _} =
               Events.update_event(co_host, started_event, %{"ends_time_local" => "23:00"})

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "a stale struct does not enqueue a change for an Event Cancelled meanwhile", %{
      co_host: co_host
    } do
      event = published_event()
      attendee(event)
      {:ok, _} = Events.cancel_event(co_host, event)
      Repo.delete_all(Oban.Job)

      assert {:ok, _} = Events.update_event(co_host, event, new_times_attrs())
      assert all_enqueued(worker: EmailWorker) == []
    end

    test "a refused update enqueues nothing", %{co_host: co_host, member: member} do
      event = published_event()
      attendee(event)

      assert {:error, :not_co_host} = Events.update_event(member, event, new_times_attrs())
      assert {:error, %Ecto.Changeset{}} = Events.update_event(co_host, event, %{"title" => ""})

      assert {:error, %Ecto.Changeset{}} =
               Events.update_event(co_host, event, %{"starts_time_local" => "22:00"})

      assert all_enqueued(worker: EmailWorker) == []
    end

    test "cancelling inserts one cancellation job per 100 Members, each Member once", %{
      co_host: co_host
    } do
      event = published_event()
      members = for _ <- 1..101, do: attendee(event)
      attendee(event, :not_going)

      assert {:ok, _} = Events.cancel_event(co_host, event)

      jobs = enqueued("cancelled") |> Enum.sort_by(& &1["chunk"])
      assert Enum.map(jobs, & &1["chunk"]) == [0, 1]
      assert Enum.map(jobs, &length(&1["member_ids"])) == [100, 1]
      assert Enum.flat_map(jobs, & &1["member_ids"]) == Enum.map(members, & &1.id)
    end

    test "a refused cancel enqueues nothing", %{co_host: co_host, member: member} do
      event = published_event()
      attendee(event)
      draft = event_fixture()
      attendee(draft)

      assert {:error, :not_co_host} = Events.cancel_event(member, event)
      assert {:error, :not_published} = Events.cancel_event(co_host, draft)
      assert all_enqueued(worker: EmailWorker) == []
    end

    test "cancelling emails the Going and Maybe Members and not the Not going one", %{
      co_host: co_host,
      member: member
    } do
      event = published_event()
      other = Scope.for_member(member_fixture())
      third = Scope.for_member(member_fixture())
      {:ok, _} = Events.rsvp(member, event, :going)
      {:ok, _} = Events.rsvp(other, event, :maybe)
      {:ok, _} = Events.rsvp(third, event, :not_going)

      assert {:ok, _} = Events.cancel_event(co_host, event)
      Oban.drain_queue(queue: :mailers, with_scheduled: true)

      assert notice_recipients() == Enum.sort([member.member.email, other.member.email])
    end

    test "changing the time emails the Going and Maybe Members and not the Not going one", %{
      co_host: co_host,
      member: member
    } do
      event = published_event()
      other = Scope.for_member(member_fixture())
      third = Scope.for_member(member_fixture())
      {:ok, _} = Events.rsvp(member, event, :going)
      {:ok, _} = Events.rsvp(other, event, :maybe)
      {:ok, _} = Events.rsvp(third, event, :not_going)

      assert {:ok, _} = Events.update_event(co_host, event, new_times_attrs())
      Oban.drain_queue(queue: :mailers, with_scheduled: true)

      assert notice_recipients() == Enum.sort([member.member.email, other.member.email])
    end

    test "list_going_and_maybe_member_ids/1 and list_going_and_maybe_emails/2 skip Not going and other Events" do
      event = published_event()
      going = member_fixture()
      maybe = member_fixture()
      not_going = member_fixture()
      rsvp_fixture(event, going, :going)
      rsvp_fixture(event, maybe, :maybe)
      rsvp_fixture(event, not_going, :not_going)
      rsvp_fixture(published_event(), member_fixture(), :going)

      assert Events.list_going_and_maybe_member_ids(event.id) == [going.id, maybe.id]

      assert Events.list_going_and_maybe_emails(event, [going.id, not_going.id]) == [going.email]
    end
  end
end

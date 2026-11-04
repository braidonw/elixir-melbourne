defmodule ElixirMelbourne.Events.EmailWorkerTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ExUnit.CaptureLog
  import Swoosh.TestAssertions

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.EmailWorker
  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.RateLimitedAdapter
  alias ElixirMelbourneWeb.ICalendar

  @from {"Elixir Melbourne", "hello@elixir.melbourne"}

  defp published_event(attrs \\ %{}) do
    venue = venue_fixture(%{name: "Hub", address: "1 Collins Street, Melbourne VIC 3000"})
    event_fixture(Map.merge(%{state: :published, venue_id: venue.id, title: "Big night"}, attrs))
  end

  defp confirmation_args(event, member) do
    %{"email" => "confirmation", "event_id" => event.id, "member_id" => member.id}
  end

  defp notice_args(kind, event, members, chunk \\ 0) do
    %{
      "email" => kind,
      "event_id" => event.id,
      "chunk" => chunk,
      "member_ids" => Enum.map(members, & &1.id)
    }
  end

  defp sent_batches do
    receive do
      {:emails, emails} -> [emails | sent_batches()]
    after
      0 -> []
    end
  end

  defp melbourne(naive) do
    {:ok, utc} =
      naive |> NaiveDateTime.from_iso8601!() |> ElixirMelbourne.Events.MelbourneTime.to_utc()

    utc
  end

  defp cancel!(event), do: event |> Ecto.Changeset.change(state: :cancelled) |> Repo.update!()

  describe "confirmation" do
    test "emails the Member the Event details with the calendar entry attached" do
      event = published_event()
      member = member_fixture()
      rsvp_fixture(event, member, :going)

      assert :ok = perform_job(EmailWorker, confirmation_args(event, member))

      assert_email_sent(fn email ->
        assert email.to == [{"", member.email}]
        assert email.from == @from
        assert email.subject == "Your RSVP for Big night"
        assert email.text_body =~ "/events/#{event.slug}"
        assert email.text_body =~ "Hub, 1 Collins Street"

        assert [attachment] = email.attachments
        assert attachment.filename == "elixir-melbourne-#{event.id}.ics"
        assert attachment.content_type == "text/calendar"

        [vevent] = Regex.run(~r/BEGIN:VEVENT.*END:VEVENT\r\n/s, attachment.data)
        assert ICalendar.render(Events.list_calendar_events()) =~ vevent
      end)
    end

    test "sends to a Maybe Member" do
      event = published_event()
      member = member_fixture()
      rsvp_fixture(event, member, :maybe)

      assert :ok = perform_job(EmailWorker, confirmation_args(event, member))
      assert_email_sent(to: member.email)
    end

    test "cancels and sends nothing once the Member is Not going" do
      event = published_event()
      member = member_fixture()
      rsvp_fixture(event, member, :not_going)

      assert {:cancel, :not_attending} =
               perform_job(EmailWorker, confirmation_args(event, member))

      assert_no_email_sent()
    end

    test "cancels and sends nothing once the Event is Cancelled" do
      event = published_event(%{state: :cancelled})
      member = member_fixture()
      rsvp_fixture(event, member, :going)

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, confirmation_args(event, member))

      assert_no_email_sent()
    end
  end

  describe "notices" do
    setup do
      event = published_event()
      going = member_fixture()
      maybe = member_fixture()
      not_going = member_fixture()
      outsider = member_fixture()
      rsvp_fixture(event, going, :going)
      rsvp_fixture(event, maybe, :maybe)
      rsvp_fixture(event, not_going, :not_going)

      %{
        event: event,
        going: going,
        maybe: maybe,
        everyone: [going, maybe, not_going, outsider]
      }
    end

    test "a change notice goes in one batch to those of its Members still Going or Maybe", ctx do
      assert :ok = perform_job(EmailWorker, notice_args("changed", ctx.event, ctx.everyone))

      assert [[first, second]] = sent_batches()
      assert first.to == [{"", ctx.going.email}]
      assert second.to == [{"", ctx.maybe.email}]

      for email <- [first, second] do
        assert email.from == @from
        assert email.subject == "Changed: Big night"
        assert email.text_body =~ "Hub, 1 Collins Street"
        assert email.text_body =~ "/events/#{ctx.event.slug}"
        assert email.attachments == []
      end
    end

    test "a cancellation notice goes to those of its Members still Going or Maybe", ctx do
      cancelled = cancel!(ctx.event)

      assert :ok = perform_job(EmailWorker, notice_args("cancelled", cancelled, ctx.everyone))

      assert [[first, second]] = sent_batches()
      assert first.to == [{"", ctx.going.email}]
      assert second.to == [{"", ctx.maybe.email}]

      for email <- [first, second] do
        assert email.from == @from
        assert email.subject == "Cancelled: Big night"
        assert email.text_body =~ "/events/#{ctx.event.slug}"
      end
    end

    test "a notice only reaches the Members in its own job", ctx do
      assert :ok = perform_job(EmailWorker, notice_args("changed", ctx.event, [ctx.maybe]))

      assert [[email]] = sent_batches()
      assert email.to == [{"", ctx.maybe.email}]
    end

    test "a change job for an Event Cancelled before it runs sends nothing", ctx do
      cancel!(ctx.event)

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, notice_args("changed", ctx.event, ctx.everyone))

      assert sent_batches() == []
    end

    test "a change job for an Event that has started sends nothing", ctx do
      started = DateTime.add(DateTime.utc_now(:second), -1, :hour)
      ctx.event |> Ecto.Changeset.change(starts_at: started) |> Repo.update!()

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, notice_args("changed", ctx.event, ctx.everyone))

      assert sent_batches() == []
    end

    test "a notice with nobody left Going or Maybe succeeds and sends nothing", ctx do
      not_going = member_fixture()
      rsvp_fixture(ctx.event, not_going, :not_going)

      assert :ok = perform_job(EmailWorker, notice_args("changed", ctx.event, [not_going]))
      assert :ok = perform_job(EmailWorker, notice_args("changed", ctx.event, []))
      assert sent_batches() == []
    end
  end

  describe "announcements" do
    defp announcement_args(event, members) do
      %{
        "email" => "announcement",
        "event_id" => event.id,
        "member_ids" => Enum.map(members, & &1.id)
      }
    end

    defp unsubscribe_token(email, kind) do
      assert %{"List-Unsubscribe" => "<" <> rest, "List-Unsubscribe-Post" => post} =
               email.headers

      assert post == "List-Unsubscribe=One-Click"
      url = String.trim_trailing(rest, ">")
      assert url =~ "/unsubscribe?token="
      %URI{query: query} = URI.parse(url)
      %{"token" => token} = URI.decode_query(query)
      assert {:ok, _member, ^kind} = Accounts.unsubscribe(token)
      token
    end

    test "emails each eligible Member the Event with their own unsubscribe link" do
      event = published_event()
      first = member_fixture()
      second = member_fixture()

      assert :ok = perform_job(EmailWorker, announcement_args(event, [first, second]))

      assert [[a, b]] = sent_batches()
      assert a.to == [{"", first.email}]
      assert b.to == [{"", second.email}]

      for email <- [a, b] do
        assert email.from == @from
        assert email.subject == "New event: Big night"
        assert email.text_body =~ "Where: Hub\n"
        assert email.text_body =~ "/events/#{event.slug}"
        assert email.text_body =~ "Elixir Melbourne"
        refute email.text_body =~ "Collins Street"
      end

      token_a = unsubscribe_token(a, :announcements)
      assert a.text_body =~ token_a
      assert %{announcements: false} = Repo.get!(Accounts.Member, first.id)
      assert %{announcements: true} = Repo.get!(Accounts.Member, second.id)
      refute unsubscribe_token(b, :announcements) == token_a
    end

    test "sends only to the Members in its job who are still confirmed and opted in" do
      event = published_event()
      eligible = member_fixture()
      opted_out = member_fixture(%{announcements: false})
      unconfirmed = member_fixture(%{confirmed_at: nil})

      assert :ok =
               perform_job(
                 EmailWorker,
                 announcement_args(event, [eligible, opted_out, unconfirmed])
               )

      assert [[email]] = sent_batches()
      assert email.to == [{"", eligible.email}]
    end

    test "cancels and sends nothing for a Cancelled Event or one that has started" do
      member = member_fixture()
      cancelled = published_event(%{state: :cancelled})
      started_at = DateTime.add(DateTime.utc_now(:second), -1, :hour)
      started = published_event(%{starts_at: started_at})

      for event <- [cancelled, started] do
        assert {:cancel, :event_not_open} =
                 perform_job(EmailWorker, announcement_args(event, [member]))
      end

      assert sent_batches() == []
    end

    test "a snoozed second chunk does not resend the first chunk" do
      co_host = member_fixture(%{co_host: true})
      for _ <- 1..100, do: member_fixture()
      event = event_fixture(%{venue_id: venue_fixture().id})
      original = Application.fetch_env!(:elixir_melbourne, ElixirMelbourne.Mailer)
      on_exit(fn -> Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer, original) end)

      assert {:ok, _} = Events.publish_event(Scope.for_member(co_host), event)

      [first, second] =
        [worker: EmailWorker] |> all_enqueued() |> Enum.sort_by(& &1.scheduled_at, DateTime)

      assert :ok = perform_job(EmailWorker, first.args)
      rate_limit!()
      assert {:snooze, seconds} = perform_job(EmailWorker, second.args)
      assert seconds in 6..30

      Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer,
        adapter: Swoosh.Adapters.Test
      )

      assert :ok = perform_job(EmailWorker, second.args)

      batches = sent_batches()
      assert Enum.map(batches, &length/1) == [100, 1]
      addresses = batches |> List.flatten() |> Enum.flat_map(& &1.to)
      assert length(Enum.uniq(addresses)) == 101
    end
  end

  describe "reminders" do
    defp reminder_args(event, members) do
      %{
        "email" => "reminder",
        "event_id" => event.id,
        "date" =>
          event.starts_at |> MelbourneTime.to_local() |> DateTime.to_date() |> to_string(),
        "member_ids" => Enum.map(members, & &1.id)
      }
    end

    defp tomorrow_event(attrs) do
      {:ok, starts_at} =
        DateTime.utc_now()
        |> MelbourneTime.to_local()
        |> DateTime.to_date()
        |> Date.add(1)
        |> NaiveDateTime.new!(~T[18:00:00])
        |> MelbourneTime.to_utc()

      event_fixture(
        Map.merge(
          %{
            state: :published,
            starts_at: starts_at,
            ends_at: DateTime.add(starts_at, 2, :hour)
          },
          attrs
        )
      )
    end

    setup do
      venue =
        venue_fixture(%{name: "Hub", address: "1 Collins Street", access_notes: "Ring bell 4"})

      event = tomorrow_event(%{venue_id: venue.id, title: "Big night"})
      going = member_fixture()
      maybe = member_fixture()
      not_going = member_fixture()
      opted_out = member_fixture(%{reminders: false})
      unconfirmed = member_fixture(%{confirmed_at: nil})
      rsvp_fixture(event, going, :going)
      rsvp_fixture(event, maybe, :maybe)
      rsvp_fixture(event, not_going, :not_going)
      rsvp_fixture(event, opted_out, :going)
      rsvp_fixture(event, unconfirmed, :going)

      %{
        event: event,
        going: going,
        maybe: maybe,
        all: [going, maybe, not_going, opted_out, unconfirmed, member_fixture()]
      }
    end

    test "goes to confirmed Going and Maybe Members with Reminders on, with the access notes",
         ctx do
      assert :ok = perform_job(EmailWorker, reminder_args(ctx.event, ctx.all))

      assert [[first, second]] = sent_batches()
      assert first.to == [{"", ctx.going.email}]
      assert second.to == [{"", ctx.maybe.email}]

      for email <- [first, second] do
        assert email.from == @from
        assert email.subject == "Tomorrow: Big night"
        assert email.text_body =~ "Where: Hub, 1 Collins Street"
        assert email.text_body =~ "Access: Ring bell 4"
        assert email.text_body =~ "/events/#{ctx.event.slug}"
        assert email.text_body =~ "Elixir Melbourne"
      end

      token = unsubscribe_token(first, :reminders)
      assert first.text_body =~ token
      assert %{reminders: false, announcements: true} = Repo.get!(Accounts.Member, ctx.going.id)
    end

    test "says so when the Venue has no access notes", ctx do
      venue = venue_fixture(%{access_notes: nil})
      event = tomorrow_event(%{venue_id: venue.id})
      rsvp_fixture(event, ctx.going, :going)

      assert :ok = perform_job(EmailWorker, reminder_args(event, [ctx.going]))

      assert [[email]] = sent_batches()
      assert email.text_body =~ "Access: No access notes for this Venue."
    end

    test "cancels and sends nothing when the Event moved to another day", ctx do
      args = reminder_args(ctx.event, ctx.all)
      moved = DateTime.add(ctx.event.starts_at, 2, :day)

      ctx.event
      |> Ecto.Changeset.change(starts_at: moved, ends_at: DateTime.add(moved, 2, :hour))
      |> Repo.update!()

      assert {:cancel, :wrong_day} = perform_job(EmailWorker, args)
      assert sent_batches() == []
    end

    test "cancels and sends nothing when performed on the Event day", ctx do
      args = reminder_args(ctx.event, ctx.all)
      today = DateTime.utc_now() |> MelbourneTime.to_local() |> DateTime.to_date()
      {:ok, tonight} = today |> NaiveDateTime.new!(~T[23:59:00]) |> MelbourneTime.to_utc()

      ctx.event
      |> Ecto.Changeset.change(starts_at: tonight, ends_at: DateTime.add(tonight, 2, :hour))
      |> Repo.update!()

      assert {:cancel, :wrong_day} =
               perform_job(EmailWorker, %{args | "date" => to_string(today)})

      assert {:cancel, :wrong_day} = perform_job(EmailWorker, args)
      assert sent_batches() == []
    end

    test "cancels and sends nothing for a Cancelled Event", ctx do
      cancelled = cancel!(ctx.event)

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, reminder_args(cancelled, ctx.all))

      assert sent_batches() == []
    end

    test "the sweep reminds for the day after the job was inserted in Melbourne", ctx do
      starts_at = melbourne("2027-04-04 18:00:00")

      event =
        event_fixture(%{
          state: :published,
          published_at: melbourne("2027-04-01 12:00:00"),
          starts_at: starts_at,
          ends_at: DateTime.add(starts_at, 2, :hour),
          venue_id: ctx.event.venue_id
        })

      rsvp_fixture(event, ctx.going, :going)
      sweep = %{"email" => "reminder_sweep"}

      assert :ok = perform_job(EmailWorker, sweep, inserted_at: melbourne("2027-04-04 09:00:00"))
      assert [] = all_enqueued(worker: EmailWorker, args: %{"event_id" => event.id})

      assert :ok = perform_job(EmailWorker, sweep, inserted_at: melbourne("2027-04-03 09:00:00"))
      assert [_] = all_enqueued(worker: EmailWorker, args: %{"event_id" => event.id})
    end

    test "the sweep is scheduled daily at 9am Melbourne time" do
      assert {"0 9 * * *", EmailWorker, opts} =
               :elixir_melbourne
               |> Application.fetch_env!(Oban)
               |> Keyword.fetch!(:crontab)
               |> List.first()

      assert opts[:args] == %{"email" => "reminder_sweep"}
      assert opts[:timezone] == "Australia/Melbourne"
      assert opts[:unique] == [period: 3600]
    end
  end

  describe "rate limiting" do
    setup do
      original = Application.fetch_env!(:elixir_melbourne, ElixirMelbourne.Mailer)
      on_exit(fn -> Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer, original) end)

      event = published_event()
      member = member_fixture()
      rsvp_fixture(event, member, :going)
      %{event: event, member: member}
    end

    defp rate_limit! do
      Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer, adapter: RateLimitedAdapter)
    end

    test "a 429 on a confirmation snoozes with jitter", ctx do
      rate_limit!()

      assert {:snooze, seconds} =
               perform_job(EmailWorker, confirmation_args(ctx.event, ctx.member))

      assert seconds in 6..30
    end

    test "a 429 on a batch snoozes with jitter", ctx do
      rate_limit!()

      assert {:snooze, seconds} =
               perform_job(EmailWorker, notice_args("changed", ctx.event, [ctx.member]))

      assert seconds in 6..30
    end

    test "a job that has snoozed 30 times cancels before sending and logs it", ctx do
      rate_limit!()
      args = notice_args("changed", ctx.event, [ctx.member])

      log =
        capture_log(fn ->
          assert {:cancel, :rate_limited} =
                   perform_job(EmailWorker, args, meta: %{"snoozed" => 30})
        end)

      assert log =~ "rate limit"
      assert log =~ "email=changed"
      assert log =~ "event_id=#{ctx.event.id}"
      refute log =~ ctx.member.email
    end

    test "a snoozed second chunk does not resend the first chunk" do
      co_host = member_fixture(%{co_host: true})
      event = published_event()
      for _ <- 1..101, do: rsvp_fixture(event, member_fixture(), :going)

      assert {:ok, _} = Events.cancel_event(Scope.for_member(co_host), event)

      [first, second] =
        all_enqueued(worker: EmailWorker) |> Enum.sort_by(& &1.args["chunk"])

      assert :ok = perform_job(EmailWorker, first.args)
      rate_limit!()
      assert {:snooze, _} = perform_job(EmailWorker, second.args)

      Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer,
        adapter: Swoosh.Adapters.Test
      )

      assert :ok = perform_job(EmailWorker, second.args)

      batches = sent_batches()
      assert Enum.map(batches, &length/1) == [100, 1]
      addresses = batches |> List.flatten() |> Enum.flat_map(& &1.to)
      assert length(Enum.uniq(addresses)) == 101
    end
  end

  test "an unknown email kind crashes" do
    assert_raise FunctionClauseError, fn ->
      perform_job(EmailWorker, %{"email" => "other", "event_id" => 1})
    end
  end

  describe "Former Members" do
    setup do
      event = published_event()
      stays = member_fixture()
      leaves = member_fixture()
      rsvp_fixture(event, stays, :going)
      rsvp_fixture(event, leaves, :going)
      {:ok, _} = Accounts.leave(Scope.for_member(leaves))
      %{event: event, stays: stays, leaves: leaves}
    end

    test "cancels the RSVP confirmation and sends nothing", ctx do
      assert {:cancel, :member_left} =
               perform_job(EmailWorker, confirmation_args(ctx.event, ctx.leaves))

      assert_no_email_sent()
    end

    test "a change notice skips them", ctx do
      assert :ok =
               perform_job(
                 EmailWorker,
                 notice_args("changed", ctx.event, [ctx.stays, ctx.leaves])
               )

      assert [[email]] = sent_batches()
      assert email.to == [{"", ctx.stays.email}]
    end

    test "a cancellation notice skips them", ctx do
      cancelled = cancel!(ctx.event)

      assert :ok =
               perform_job(
                 EmailWorker,
                 notice_args("cancelled", cancelled, [ctx.stays, ctx.leaves])
               )

      assert [[email]] = sent_batches()
      assert email.to == [{"", ctx.stays.email}]
    end

    test "Announcements and Reminders skip them", ctx do
      assert :ok =
               perform_job(EmailWorker, %{
                 "email" => "announcement",
                 "event_id" => ctx.event.id,
                 "member_ids" => [ctx.leaves.id]
               })

      assert_no_email_sent()
      assert Events.list_reminder_recipients(ctx.event, [ctx.leaves.id]) == []
    end
  end
end

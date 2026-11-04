defmodule ElixirMelbourne.Events.EmailWorkerTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import Swoosh.TestAssertions

  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.EmailWorker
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

  defp notice_args(kind, event), do: %{"email" => kind, "event_id" => event.id}

  defp sent_batches do
    receive do
      {:emails, emails} -> [emails | sent_batches()]
    after
      0 -> []
    end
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
        assert email.text_body =~ "/events/#{event.id}"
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
      rsvp_fixture(event, going, :going)
      rsvp_fixture(event, maybe, :maybe)
      rsvp_fixture(event, member_fixture(), :not_going)
      %{event: event, going: going, maybe: maybe}
    end

    test "a change notice goes to each Going and Maybe Member in one batch", ctx do
      assert :ok = perform_job(EmailWorker, notice_args("changed", ctx.event))

      assert [[first, second]] = sent_batches()
      assert first.to == [{"", ctx.going.email}]
      assert second.to == [{"", ctx.maybe.email}]

      for email <- [first, second] do
        assert email.from == @from
        assert email.subject == "Changed: Big night"
        assert email.text_body =~ "Hub, 1 Collins Street"
        assert email.text_body =~ "/events/#{ctx.event.id}"
        assert email.attachments == []
      end
    end

    test "a cancellation notice goes to each Going and Maybe Member", ctx do
      cancelled = cancel!(ctx.event)

      assert :ok = perform_job(EmailWorker, notice_args("cancelled", cancelled))

      assert [[first, second]] = sent_batches()
      assert first.to == [{"", ctx.going.email}]
      assert second.to == [{"", ctx.maybe.email}]

      for email <- [first, second] do
        assert email.from == @from
        assert email.subject == "Cancelled: Big night"
        assert email.text_body =~ "/events/#{ctx.event.id}"
      end
    end

    test "a change job for an Event Cancelled before it runs sends nothing", ctx do
      cancel!(ctx.event)

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, notice_args("changed", ctx.event))

      assert sent_batches() == []
    end

    test "a change job for an Event that has started sends nothing", ctx do
      started = DateTime.add(DateTime.utc_now(:second), -1, :hour)
      ctx.event |> Ecto.Changeset.change(starts_at: started) |> Repo.update!()

      assert {:cancel, :event_not_open} =
               perform_job(EmailWorker, notice_args("changed", ctx.event))

      assert sent_batches() == []
    end

    test "a notice with nobody Going or Maybe succeeds and sends nothing" do
      event = published_event()
      rsvp_fixture(event, member_fixture(), :not_going)

      assert :ok = perform_job(EmailWorker, notice_args("changed", event))
      assert sent_batches() == []
    end

    test "more than 100 recipients go out in batches of 100" do
      event = published_event()
      for _ <- 1..101, do: rsvp_fixture(event, member_fixture(), :going)

      assert :ok = perform_job(EmailWorker, notice_args("changed", event))

      assert sent_batches() |> Enum.map(&length/1) == [100, 1]
    end
  end

  describe "rate limiting" do
    setup do
      original = Application.fetch_env!(:elixir_melbourne, ElixirMelbourne.Mailer)
      Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer, adapter: RateLimitedAdapter)
      on_exit(fn -> Application.put_env(:elixir_melbourne, ElixirMelbourne.Mailer, original) end)

      event = published_event()
      member = member_fixture()
      rsvp_fixture(event, member, :going)
      %{event: event, member: member}
    end

    test "a 429 on a confirmation snoozes with jitter", ctx do
      assert {:snooze, seconds} =
               perform_job(EmailWorker, confirmation_args(ctx.event, ctx.member))

      assert seconds in 6..30
    end

    test "a 429 on a batch snoozes with jitter", ctx do
      assert {:snooze, seconds} = perform_job(EmailWorker, notice_args("changed", ctx.event))
      assert seconds in 6..30
    end

    test "a job that has snoozed 30 times cancels before sending", ctx do
      assert {:cancel, :rate_limited} =
               perform_job(EmailWorker, notice_args("changed", ctx.event),
                 meta: %{"snoozed" => 30}
               )
    end
  end

  test "an unknown email kind crashes" do
    assert_raise FunctionClauseError, fn ->
      perform_job(EmailWorker, %{"email" => "other", "event_id" => 1})
    end
  end
end

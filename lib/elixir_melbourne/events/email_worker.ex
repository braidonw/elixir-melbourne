defmodule ElixirMelbourne.Events.EmailWorker do
  @moduledoc false

  use Oban.Worker, queue: :mailers, max_attempts: 5
  use ElixirMelbourneWeb, :verified_routes

  import Swoosh.Email, except: [new: 0, new: 1]

  require Logger

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.Mailer
  alias ElixirMelbourneWeb.EventTime
  alias ElixirMelbourneWeb.ICalendar

  @batch_size 100
  @max_snoozes 30
  @snooze_base_s 5
  @snooze_jitter_s 25
  @confirmation_unique_period_s 300
  @change_delay_s 300
  @announcement_spacing_s 2

  @doc """
  Enqueues the RSVP confirmation for one Member. Call it inside the transaction that recorded the RSVP.

  Repeats within five minutes are dropped.
  """
  @spec enqueue_confirmation!(integer(), integer()) :: Oban.Job.t()
  def enqueue_confirmation!(event_id, member_id) do
    %{"email" => "confirmation", "event_id" => event_id, "member_id" => member_id}
    |> new(unique: [period: @confirmation_unique_period_s])
    |> Oban.insert!()
  end

  @doc """
  Enqueues the change notice for an Event, one job per 100 of the given Member ids.

  Jobs wait five minutes, and an edit that lands while they wait reuses them, so a burst of edits sends one notice with the latest details.
  """
  @spec enqueue_changed!(integer(), [integer()]) :: [Oban.Job.t()]
  def enqueue_changed!(event_id, member_ids) do
    unique = [
      period: :infinity,
      keys: [:email, :event_id, :chunk],
      states: [:available, :scheduled]
    ]

    enqueue_notices!("changed", event_id, member_ids,
      schedule_in: @change_delay_s,
      unique: unique
    )
  end

  @doc """
  Enqueues the cancellation notice for an Event, one job per 100 of the given Member ids.
  """
  @spec enqueue_cancelled!(integer(), [integer()]) :: [Oban.Job.t()]
  def enqueue_cancelled!(event_id, member_ids) do
    enqueue_notices!("cancelled", event_id, member_ids, [])
  end

  @doc """
  Enqueues the Announcement for a newly Published Event, one job per 100 of the given Member ids.

  Jobs are spaced two seconds apart so a large list does not hit the send rate limit at once.
  """
  @spec enqueue_announcements!(integer(), [integer()]) :: [Oban.Job.t()]
  def enqueue_announcements!(event_id, member_ids) do
    insert_chunks!(member_ids, fn chunk_ids, chunk ->
      new(
        %{"email" => "announcement", "event_id" => event_id, "member_ids" => chunk_ids},
        schedule_in: chunk * @announcement_spacing_s
      )
    end)
  end

  @doc """
  Enqueues the Reminder for an Event on the given date, one job per 100 of the given Member ids.

  The same Event, date and chunk are never queued twice, so a second sweep adds nothing even if RSVPs changed in between.
  """
  @spec enqueue_reminders!(integer(), Date.t(), [integer()]) :: [Oban.Job.t()]
  def enqueue_reminders!(event_id, %Date{} = date, member_ids) do
    insert_chunks!(member_ids, fn chunk_ids, chunk ->
      new(
        %{
          "email" => "reminder",
          "event_id" => event_id,
          "date" => Date.to_iso8601(date),
          "chunk" => chunk,
          "member_ids" => chunk_ids
        },
        unique: [period: :infinity, keys: [:email, :event_id, :date, :chunk]]
      )
    end)
  end

  defp enqueue_notices!(kind, event_id, member_ids, opts) do
    insert_chunks!(member_ids, fn chunk_ids, chunk ->
      new(
        %{"email" => kind, "event_id" => event_id, "chunk" => chunk, "member_ids" => chunk_ids},
        opts
      )
    end)
  end

  defp insert_chunks!(member_ids, build_job) do
    member_ids
    |> Enum.chunk_every(@batch_size)
    |> Enum.with_index()
    |> Enum.map(fn {chunk_ids, chunk} -> chunk_ids |> build_job.(chunk) |> Oban.insert!() end)
  end

  @impl Oban.Worker
  def perform(%Oban.Job{meta: %{"snoozed" => snoozed}} = job) when snoozed >= @max_snoozes do
    %Oban.Job{id: id, args: %{"email" => kind, "event_id" => event_id}} = job

    Logger.warning(
      "Events.EmailWorker dropped job #{id} after #{snoozed} rate limit snoozes. email=#{kind} event_id=#{event_id}"
    )

    {:cancel, :rate_limited}
  end

  def perform(%Oban.Job{args: %{"email" => "confirmation"} = args}) do
    %{"event_id" => event_id, "member_id" => member_id} = args
    event = Events.get_event!(nil, event_id)

    case Accounts.get_member!(member_id) do
      %Member{left_at: nil} = member ->
        confirm(event, member, Events.get_rsvp_state(Scope.for_member(member), event))

      %Member{} ->
        {:cancel, :member_left}
    end
  end

  def perform(%Oban.Job{args: %{"email" => "changed"} = args}) do
    %{"event_id" => event_id, "member_ids" => member_ids} = args
    event = Events.get_event!(nil, event_id)

    if Events.rsvps_open?(event, DateTime.utc_now()) do
      deliver_notices(event, member_ids, &changed_email/2)
    else
      {:cancel, :event_not_open}
    end
  end

  def perform(%Oban.Job{args: %{"email" => "cancelled"} = args}) do
    %{"event_id" => event_id, "member_ids" => member_ids} = args
    %Event{state: :cancelled} = event = Events.get_event!(nil, event_id)

    deliver_notices(event, member_ids, &cancelled_email/2)
  end

  def perform(%Oban.Job{args: %{"email" => "announcement"} = args}) do
    %{"event_id" => event_id, "member_ids" => member_ids} = args
    event = Events.get_event!(nil, event_id)

    if Events.rsvps_open?(event, DateTime.utc_now()) do
      member_ids
      |> Accounts.list_announcement_recipients()
      |> deliver_to_members(event, &announcement_email/2)
    else
      {:cancel, :event_not_open}
    end
  end

  def perform(%Oban.Job{args: %{"email" => "reminder_sweep"}} = job) do
    Events.enqueue_reminders!(job.inserted_at)
  end

  def perform(%Oban.Job{args: %{"email" => "reminder"} = args}) do
    %{"event_id" => event_id, "date" => date, "member_ids" => member_ids} = args
    event = Events.get_event!(nil, event_id)
    now = DateTime.utc_now()

    cond do
      not Events.rsvps_open?(event, now) ->
        {:cancel, :event_not_open}

      not reminder_day?(event, Date.from_iso8601!(date), now) ->
        {:cancel, :wrong_day}

      true ->
        event
        |> Events.list_reminder_recipients(member_ids)
        |> deliver_to_members(event, &reminder_email/2)
    end
  end

  defp confirm(%Event{state: :published} = event, member, rsvp_state)
       when rsvp_state in [:going, :maybe] do
    member |> confirmation_email(event) |> Mailer.deliver() |> delivery_result()
  end

  defp confirm(%Event{state: :published}, _member, rsvp_state)
       when rsvp_state in [nil, :not_going] do
    {:cancel, :not_attending}
  end

  defp confirm(%Event{state: state}, _member, _rsvp_state) when state in [:draft, :cancelled] do
    {:cancel, :event_not_open}
  end

  defp deliver_notices(event, member_ids, build_email) do
    event
    |> Events.list_going_and_maybe_emails(member_ids)
    |> Enum.map(&build_email.(&1, event))
    |> deliver_batch()
  end

  defp reminder_day?(event, date, now) do
    event_date = event.starts_at |> MelbourneTime.to_local() |> DateTime.to_date()
    today = now |> MelbourneTime.to_local() |> DateTime.to_date()

    date == event_date and Date.add(today, 1) == event_date
  end

  defp deliver_to_members(members, event, build_email) do
    members
    |> Enum.map(&build_email.(&1, event))
    |> deliver_batch()
  end

  defp deliver_batch([]), do: :ok
  defp deliver_batch(emails), do: emails |> Mailer.deliver_many() |> delivery_result()

  defp delivery_result({:ok, _}), do: :ok

  defp delivery_result({:error, {429, _}}) do
    {:snooze, @snooze_base_s + :rand.uniform(@snooze_jitter_s)}
  end

  defp delivery_result({:error, _} = error), do: error

  defp confirmation_email(%Member{} = member, event) do
    ics = ICalendar.render([event])

    member.email
    |> base_email()
    |> subject("Your RSVP for #{single_line(event.title)}")
    |> text_body("""
    Thanks for your RSVP to #{event.title}.

    When: #{EventTime.range(event.starts_at, event.ends_at)}
    Where: #{venue_line(event)}

    Event page: #{event_url(event)}

    The calendar entry is attached.
    """)
    |> attachment(
      Swoosh.Attachment.new({:data, ics},
        filename: "elixir-melbourne-#{event.id}.ics",
        content_type: "text/calendar"
      )
    )
  end

  defp changed_email(address, event) do
    address
    |> base_email()
    |> subject("Changed: #{single_line(event.title)}")
    |> text_body("""
    The time or place of #{event.title} changed.

    When: #{EventTime.range(event.starts_at, event.ends_at)}
    Where: #{venue_line(event)}

    Event page: #{event_url(event)}
    """)
  end

  defp cancelled_email(address, event) do
    address
    |> base_email()
    |> subject("Cancelled: #{single_line(event.title)}")
    |> text_body("""
    #{event.title} on #{EventTime.moment(event.starts_at)} is cancelled.

    Event page: #{event_url(event)}
    """)
  end

  defp announcement_email(%Member{} = member, event) do
    unsubscribe_url = unsubscribe_url(member, :announcements)

    member.email
    |> base_email()
    |> unsubscribe_headers(unsubscribe_url)
    |> subject("New event: #{single_line(event.title)}")
    |> text_body("""
    #{event.title} is open for RSVPs.

    When: #{EventTime.range(event.starts_at, event.ends_at)}
    Where: #{event.venue.name}

    Event page: #{event_url(event)}

    You get this email because you are a Member of Elixir Melbourne with Announcements on. Unsubscribe from Announcements: #{unsubscribe_url}

    Elixir Melbourne
    """)
  end

  defp reminder_email(%Member{} = member, event) do
    unsubscribe_url = unsubscribe_url(member, :reminders)

    member.email
    |> base_email()
    |> unsubscribe_headers(unsubscribe_url)
    |> subject("Tomorrow: #{single_line(event.title)}")
    |> text_body("""
    #{event.title} is tomorrow.

    When: #{EventTime.range(event.starts_at, event.ends_at)}
    Where: #{venue_line(event)}
    Access: #{access_notes(event.venue)}

    Event page: #{event_url(event)}

    You get this email because you are a Member of Elixir Melbourne with Reminders on. Unsubscribe from Reminders: #{unsubscribe_url}

    Elixir Melbourne
    """)
  end

  defp unsubscribe_headers(email, unsubscribe_url) do
    email
    |> header("List-Unsubscribe", "<#{unsubscribe_url}>")
    |> header("List-Unsubscribe-Post", "List-Unsubscribe=One-Click")
  end

  defp unsubscribe_url(member, kind) do
    url(~p"/unsubscribe?#{[token: Accounts.unsubscribe_token(member, kind)]}")
  end

  defp access_notes(%{access_notes: nil}), do: "No access notes for this Venue."

  defp access_notes(%{access_notes: notes}), do: notes

  defp base_email(address) do
    Swoosh.Email.new()
    |> to(address)
    |> from(Mailer.from())
  end

  defp venue_line(event), do: "#{event.venue.name}, #{event.venue.address}"
  defp event_url(event), do: url(~p"/events/#{event.slug}")
  defp single_line(text), do: String.replace(text, ~r/\s+/, " ")
end

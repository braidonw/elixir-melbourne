defmodule ElixirMelbourne.Events.EmailWorker do
  @moduledoc false

  use Oban.Worker, queue: :mailers, max_attempts: 5
  use ElixirMelbourneWeb, :verified_routes

  import Swoosh.Email, except: [new: 0, new: 1]

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Mailer
  alias ElixirMelbourneWeb.EventTime
  alias ElixirMelbourneWeb.ICalendar

  @batch_size 100
  @max_snoozes 30
  @confirmation_unique_period_s 300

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
  Enqueues one change notice for an Event, sent to whoever is Going or Maybe when it runs.
  """
  @spec enqueue_changed!(integer()) :: Oban.Job.t()
  def enqueue_changed!(event_id) do
    %{"email" => "changed", "event_id" => event_id}
    |> new()
    |> Oban.insert!()
  end

  @doc """
  Enqueues one cancellation notice for an Event, sent to whoever is Going or Maybe when it runs.
  """
  @spec enqueue_cancelled!(integer()) :: Oban.Job.t()
  def enqueue_cancelled!(event_id) do
    %{"email" => "cancelled", "event_id" => event_id}
    |> new()
    |> Oban.insert!()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{meta: %{"snoozed" => snoozed}}) when snoozed >= @max_snoozes do
    {:cancel, :rate_limited}
  end

  def perform(%Oban.Job{args: %{"email" => "confirmation"} = args}) do
    %{"event_id" => event_id, "member_id" => member_id} = args
    event = Events.get_event!(nil, event_id)
    member = Accounts.get_member!(member_id)

    confirm(event, member, Events.get_rsvp_state(Scope.for_member(member), event))
  end

  def perform(%Oban.Job{args: %{"email" => "changed", "event_id" => event_id}}) do
    event = Events.get_event!(nil, event_id)

    if Events.rsvps_open?(event, DateTime.utc_now()) do
      deliver_notices(event, &changed_email/2)
    else
      {:cancel, :event_not_open}
    end
  end

  def perform(%Oban.Job{args: %{"email" => "cancelled", "event_id" => event_id}}) do
    %Event{state: :cancelled} = event = Events.get_event!(nil, event_id)

    deliver_notices(event, &cancelled_email/2)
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

  defp deliver_notices(event, build_email) do
    event
    |> Events.list_going_and_maybe_emails()
    |> Enum.map(&build_email.(&1, event))
    |> Enum.chunk_every(@batch_size)
    |> Enum.reduce_while(:ok, fn batch, :ok ->
      case batch |> Mailer.deliver_many() |> delivery_result() do
        :ok -> {:cont, :ok}
        other -> {:halt, other}
      end
    end)
  end

  defp delivery_result(result) do
    case result do
      {:ok, _} -> :ok
      {:error, {429, _}} -> {:snooze, 5 + :rand.uniform(25)}
      {:error, _} = error -> error
    end
  end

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

  defp base_email(address) do
    Swoosh.Email.new()
    |> to(address)
    |> from(Mailer.from())
  end

  defp venue_line(event), do: "#{event.venue.name}, #{event.venue.address}"
  defp event_url(event), do: url(~p"/events/#{event.id}")
  defp single_line(text), do: String.replace(text, ~r/\s+/, " ")
end

defmodule ElixirMelbourne.Events do
  @moduledoc """
  Events, the Venues that host them, the Talks given at them, and Members' RSVPs.

  Writes take the acting scope and are refused unless that Member is a Co-host in
  the database. A Draft Event, and its Talks, are visible only to Co-hosts and, for a Talk, its linked Speakers.
  """

  import Ecto.Query, warn: false

  alias Ecto.Changeset
  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events.EmailWorker
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.Events.Rsvp
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourne.Repo

  ## Venues

  @doc """
  Lists Venues by name, ignoring case.
  """
  @spec list_venues() :: [Venue.t()]
  def list_venues do
    Repo.all(from v in Venue, order_by: fragment("? COLLATE NOCASE", v.name))
  end

  @spec get_venue!(integer() | String.t()) :: Venue.t()
  def get_venue!(id), do: Repo.get!(Venue, id)

  @spec change_venue(Venue.t(), map()) :: Changeset.t()
  def change_venue(%Venue{} = venue, attrs \\ %{}), do: Venue.changeset(venue, attrs)

  @spec create_venue(Scope.t(), map()) ::
          {:ok, Venue.t()} | {:error, Changeset.t() | :not_co_host}
  def create_venue(%Scope{} = actor, attrs) do
    as_co_host(actor, fn ->
      %Venue{} |> Venue.changeset(attrs) |> Repo.insert()
    end)
  end

  @spec update_venue(Scope.t(), Venue.t(), map()) ::
          {:ok, Venue.t()} | {:error, Changeset.t() | :not_co_host}
  def update_venue(%Scope{} = actor, %Venue{} = venue, attrs) do
    as_co_host(actor, fn ->
      venue |> Venue.changeset(attrs) |> Repo.update()
    end)
  end

  ## Events

  @doc """
  Lists every Event, newest start first, with its Venue.
  """
  @spec list_events() :: [Event.t()]
  def list_events do
    Repo.all(from e in Event, order_by: [desc: e.starts_at], preload: :venue)
  end

  @doc """
  Gets an Event with its Venue. A Draft is returned only to a Co-host.

  Raises `Ecto.NoResultsError` when the Event does not exist or is hidden from the scope.
  """
  @spec get_event!(Scope.t() | nil, integer() | String.t()) :: Event.t()
  def get_event!(scope, id) do
    query = from e in Event, where: e.id == ^id, preload: :venue
    query |> visible_to(scope) |> Repo.one!()
  end

  @doc """
  Gets an Event by its slug, with its Venue. A Draft is returned only to a Co-host.

  Raises `Ecto.NoResultsError` when the Event does not exist or is hidden from the scope.
  """
  @spec get_event_by_slug!(Scope.t() | nil, String.t()) :: Event.t()
  def get_event_by_slug!(scope, slug) do
    query = from e in Event, where: e.slug == ^slug, preload: :venue
    query |> visible_to(scope) |> Repo.one!()
  end

  defp visible_to(query, scope) do
    if Scope.co_host?(scope), do: query, else: from(e in query, where: e.state != :draft)
  end

  @doc """
  Lists Published and Cancelled Events that have not ended, earliest start first.
  """
  @spec list_upcoming_events(DateTime.t()) :: [Event.t()]
  def list_upcoming_events(now \\ DateTime.utc_now()) do
    Repo.all(upcoming_query(now))
  end

  @doc """
  Lists Published and Cancelled Events that have ended, newest start first.
  """
  @spec list_past_events(DateTime.t()) :: [Event.t()]
  def list_past_events(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.all(
      from e in Event,
        where: e.state in [:published, :cancelled] and e.ends_at <= ^now,
        order_by: [desc: e.starts_at, desc: e.id],
        preload: :venue
    )
  end

  @calendar_window_days 365

  @doc """
  Lists the Events for the public calendar feed, earliest start first.

  Published and Cancelled Events that are upcoming or ended within the last 365 days. Never Drafts.
  """
  @spec list_calendar_events(DateTime.t()) :: [Event.t()]
  def list_calendar_events(now \\ DateTime.utc_now()) do
    now
    |> DateTime.add(-@calendar_window_days, :day)
    |> upcoming_query()
    |> Repo.all()
  end

  defp list_reminder_events(%Date{} = date, %DateTime{} = published_by) do
    {from_utc, to_utc} = MelbourneTime.day_range(date)

    Repo.all(
      from e in Event,
        where:
          e.state == :published and e.starts_at >= ^from_utc and e.starts_at < ^to_utc and
            e.published_at <= ^published_by,
        order_by: [asc: e.starts_at, asc: e.id],
        preload: :venue
    )
  end

  defp upcoming_query(now) do
    now = DateTime.truncate(now, :second)

    from e in Event,
      where: e.state in [:published, :cancelled] and e.ends_at > ^now,
      order_by: [asc: e.starts_at, asc: e.id],
      preload: :venue
  end

  @spec change_event(Event.t(), map()) :: Changeset.t()
  def change_event(%Event{} = event, attrs \\ %{}), do: Event.changeset(event, attrs)

  @spec create_event(Scope.t(), map()) ::
          {:ok, Event.t()} | {:error, Changeset.t() | :not_co_host}
  def create_event(%Scope{} = actor, attrs) do
    as_co_host(actor, fn ->
      %Event{}
      |> Event.changeset(attrs)
      |> validate_venue_exists()
      |> maybe_put_generated_slug()
      |> Repo.insert()
    end)
  end

  defp maybe_put_generated_slug(%Changeset{valid?: true} = changeset) do
    if Changeset.get_change(changeset, :slug) do
      changeset
    else
      date_local = Changeset.get_change(changeset, :date_local)
      Changeset.put_change(changeset, :slug, generate_slug(date_local))
    end
  end

  defp maybe_put_generated_slug(%Changeset{valid?: false} = changeset), do: changeset

  defp slugs_starting_with(base) do
    from e in Event, where: e.slug == ^base or like(e.slug, ^"#{base}-%"), select: e.slug
  end

  defp generate_slug(%Date{} = date_local) do
    base = date_local |> Calendar.strftime("%b-%Y") |> String.downcase()

    taken = MapSet.new(Repo.all(slugs_starting_with(base)))

    suffixed = Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{base}-#{&1}")
    Enum.find(Stream.concat([base], suffixed), &(&1 not in taken))
  end

  @spec update_event(Scope.t(), Event.t(), map()) ::
          {:ok, Event.t()} | {:error, Changeset.t() | :not_co_host}
  def update_event(%Scope{} = actor, %Event{id: id}, attrs) do
    as_co_host(actor, fn ->
      stored = Event |> Repo.get!(id) |> Repo.preload(:venue)
      changeset = stored |> Event.changeset(attrs) |> validate_venue_exists()

      with {:ok, updated} <- Repo.update(changeset) do
        maybe_enqueue_changed!(changeset, updated)
        {:ok, updated}
      end
    end)
  end

  @notice_fields [:starts_at, :ends_at, :venue_id]

  defp maybe_enqueue_changed!(changeset, %Event{id: id}) do
    changed? = Enum.any?(@notice_fields, &Map.has_key?(changeset.changes, &1))

    if changed? and rsvps_open?(Repo.get!(Event, id), DateTime.utc_now()) do
      EmailWorker.enqueue_changed!(id, list_going_and_maybe_member_ids(id))
    end
  end

  @doc """
  Whether a Proposal can be scheduled into an Event. A Draft or Published Event that has not ended can.
  """
  @spec schedulable?(Event.t(), DateTime.t()) :: boolean()
  def schedulable?(%Event{} = event, %DateTime{} = now) do
    event.state in [:draft, :published] and DateTime.compare(event.ends_at, now) == :gt
  end

  @doc """
  Lists the Draft and Published Events that have not ended, earliest start first.
  """
  @spec list_schedulable_events(DateTime.t()) :: [Event.t()]
  def list_schedulable_events(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.all(
      from e in Event,
        where: e.state in [:draft, :published] and e.ends_at > ^now,
        order_by: [asc: e.starts_at, asc: e.id]
    )
  end

  @doc """
  Moves a Draft Event to Published and records when.

  Queues one Announcement to every confirmed Member with Announcements on. Publishing happens once, so editing the Event never queues it again.
  """
  @spec publish_event(Scope.t(), Event.t()) ::
          {:ok, Event.t()} | {:error, :not_co_host | :not_draft}
  def publish_event(%Scope{} = actor, %Event{id: id}) do
    as_co_host(actor, fn ->
      case Repo.preload(Repo.get!(Event, id), :venue) do
        %Event{state: :draft} = event ->
          published =
            event
            |> Changeset.change(state: :published, published_at: DateTime.utc_now(:second))
            |> Repo.update!()

          EmailWorker.enqueue_announcements!(id, Accounts.list_announcement_member_ids())
          {:ok, published}

        %Event{state: state} when state in [:published, :cancelled] ->
          {:error, :not_draft}
      end
    end)
  end

  @reminder_time ~T[09:00:00]

  @doc """
  Queues a Reminder for each Published Event that starts tomorrow in Melbourne time, to the Members who are Going or Maybe.

  `now` is the time of the sweep. An Event Published after 9am Melbourne time on the day of the sweep gets no Reminder. Reminder preferences are checked when the Reminder is sent.
  """
  @spec enqueue_reminders!(DateTime.t()) :: :ok
  def enqueue_reminders!(%DateTime{} = now) do
    today = now |> MelbourneTime.to_local() |> DateTime.to_date()
    {:ok, reminder_time} = MelbourneTime.to_utc(NaiveDateTime.new!(today, @reminder_time))
    tomorrow = Date.add(today, 1)

    {:ok, :ok} =
      Repo.transact(fn ->
        for %Event{id: id} <- list_reminder_events(tomorrow, reminder_time) do
          EmailWorker.enqueue_reminders!(id, tomorrow, list_going_and_maybe_member_ids(id))
        end

        {:ok, :ok}
      end)

    :ok
  end

  @doc """
  Whether an Event can be Cancelled. Only a Published Event that has not ended can.
  """
  @spec cancellable?(Event.t(), DateTime.t()) :: boolean()
  def cancellable?(%Event{} = event, %DateTime{} = now) do
    event.state == :published and DateTime.compare(event.ends_at, now) == :gt
  end

  @doc """
  Moves a Published Event that has not ended to Cancelled and emails the Members who are Going or Maybe. RSVPs are kept.
  """
  @spec cancel_event(Scope.t(), Event.t()) ::
          {:ok, Event.t()} | {:error, :not_co_host | :not_published | :ended}
  def cancel_event(%Scope{} = actor, %Event{id: id}) do
    as_co_host(actor, fn ->
      now = DateTime.utc_now()

      case Repo.preload(Repo.get!(Event, id), :venue) do
        %Event{state: :published} = event ->
          if cancellable?(event, now) do
            cancel_and_notify(event)
          else
            {:error, :ended}
          end

        %Event{state: state} when state in [:draft, :cancelled] ->
          {:error, :not_published}
      end
    end)
  end

  defp cancel_and_notify(%Event{id: id} = event) do
    cancelled = event |> Changeset.change(state: :cancelled) |> Repo.update!()
    EmailWorker.enqueue_cancelled!(id, list_going_and_maybe_member_ids(id))
    {:ok, cancelled}
  end

  @duplicate_shift_days 28

  @doc """
  Builds an unsaved Event from an existing one, four weeks later in Melbourne time.

  Copies the title, description, Venue and stream link. Talks and RSVPs are not copied.
  """
  @spec duplicate_event(Event.t()) :: Event.t()
  def duplicate_event(%Event{} = event) do
    starts_local = MelbourneTime.to_local(event.starts_at)
    ends_local = MelbourneTime.to_local(event.ends_at)

    %Event{
      title: event.title,
      description: event.description,
      venue_id: event.venue_id,
      stream_url: event.stream_url,
      date_local: starts_local |> DateTime.to_date() |> Date.add(@duplicate_shift_days),
      starts_time_local: DateTime.to_time(starts_local),
      ends_time_local: DateTime.to_time(ends_local)
    }
  end

  ## Talks

  @doc """
  Gets a Talk with its Event, Venue and Speakers.

  A Co-host sees any Talk. A Member linked as a Speaker on the Talk sees it whatever its Event's state. Everyone else sees only Talks on Events that are not Drafts.

  Raises `Ecto.NoResultsError` when the Talk does not exist or is hidden from the scope.
  """
  @spec get_talk!(Scope.t() | nil, integer() | String.t()) :: Talk.t()
  def get_talk!(scope, id) do
    query =
      from t in Talk,
        as: :talk,
        join: e in assoc(t, :event),
        as: :event,
        where: t.id == ^id,
        preload: [event: :venue, speakers: :member]

    scope |> visible_talks(query) |> Repo.one!()
  end

  defp visible_talks(scope, query) do
    case {Scope.co_host?(scope), scope} do
      {true, _scope} ->
        query

      {false, %Scope{member: %Member{id: member_id}}} ->
        from [event: e] in query,
          where:
            e.state != :draft or
              exists(
                from s in Speaker,
                  where: s.talk_id == parent_as(:talk).id and s.member_id == ^member_id
              )

      {false, nil} ->
        from [event: e] in query, where: e.state != :draft
    end
  end

  @doc """
  Lists an Event's Talks in the order they were added, with their Speakers.
  """
  @spec list_talks_for_event(Event.t()) :: [Talk.t()]
  def list_talks_for_event(%Event{id: event_id}) do
    Repo.all(
      from t in Talk,
        where: t.event_id == ^event_id,
        order_by: [asc: t.id],
        preload: [speakers: :member]
    )
  end

  @doc """
  Lists the Talks on Published Events, newest Event first, with their Event and Speakers.
  """
  @spec list_archive_talks() :: [Talk.t()]
  def list_archive_talks do
    Repo.all(
      from t in Talk,
        join: e in assoc(t, :event),
        where: e.state == :published,
        order_by: [desc: e.starts_at, desc: e.id, asc: t.id],
        preload: [:event, speakers: :member]
    )
  end

  @doc """
  Lists up to `limit` Talks from Published Events that have ended, newest Event first.
  """
  @spec list_recent_talks(DateTime.t(), pos_integer()) :: [Talk.t()]
  def list_recent_talks(now, limit) do
    now = DateTime.truncate(now, :second)

    Repo.all(
      from t in Talk,
        join: e in assoc(t, :event),
        where: e.state == :published and e.ends_at <= ^now,
        order_by: [desc: e.starts_at, desc: e.id, asc: t.id],
        limit: ^limit,
        preload: [:event, speakers: :member]
    )
  end

  @spec change_talk(Talk.t(), map()) :: Changeset.t()
  def change_talk(%Talk{} = talk, attrs \\ %{}), do: Talk.co_host_changeset(talk, attrs)

  @spec change_talk_details(Talk.t(), map()) :: Changeset.t()
  def change_talk_details(%Talk{} = talk, attrs \\ %{}), do: Talk.details_changeset(talk, attrs)

  @doc """
  Whether the scope may edit a Talk's details. A Co-host, or a Member linked as a Speaker on the Talk. The Speakers must be preloaded.
  """
  @spec can_edit_talk?(Scope.t() | nil, Talk.t()) :: boolean()
  def can_edit_talk?(nil, %Talk{}), do: false

  def can_edit_talk?(%Scope{member: %Member{id: member_id}} = scope, %Talk{} = talk) do
    Scope.co_host?(scope) or speaker?(talk, member_id)
  end

  @doc """
  Updates a Talk's title, abstract, video URL and slides link.

  Allowed for a Co-host or a Member linked as a Speaker on the Talk. Both are checked against the database, not the passed Talk.
  """
  @spec update_talk_details(Scope.t(), Talk.t(), map()) ::
          {:ok, Talk.t()} | {:error, Changeset.t() | :not_allowed}
  def update_talk_details(%Scope{member: %Member{id: member_id}} = actor, %Talk{id: id}, attrs) do
    Repo.transact(fn ->
      stored = Talk |> Repo.get!(id) |> Repo.preload(:speakers)

      if Accounts.co_host?(actor) or speaker?(stored, member_id) do
        stored |> Talk.details_changeset(attrs) |> Repo.update()
      else
        {:error, :not_allowed}
      end
    end)
  end

  @doc """
  Turns every Speaker row of a Member into a guest under the given name, with no link.
  """
  @spec anonymise_speakers!(integer(), String.t()) :: :ok
  def anonymise_speakers!(member_id, name) do
    Repo.update_all(
      from(s in Speaker, where: s.member_id == ^member_id),
      set: [name: name, member_id: nil, link_url: nil]
    )

    :ok
  end

  defp speaker?(%Talk{speakers: speakers}, member_id) do
    Enum.any?(speakers, &(&1.member_id == member_id))
  end

  @media_window_days 28

  @doc """
  Whether a missing video or slides link should read "Coming soon". True for a Talk on a Published Event until four weeks after the Event ends. The Event must be preloaded.
  """
  @spec media_pending?(Talk.t(), DateTime.t()) :: boolean()
  def media_pending?(%Talk{event: %Event{} = event}, %DateTime{} = now) do
    deadline = DateTime.add(event.ends_at, @media_window_days, :day)
    event.state == :published and DateTime.compare(now, deadline) == :lt
  end

  @spec create_talk(Scope.t(), Event.t(), map()) ::
          {:ok, Talk.t()} | {:error, Changeset.t() | :not_co_host}
  def create_talk(%Scope{} = actor, %Event{id: event_id}, attrs) do
    as_co_host(actor, fn ->
      %Talk{event_id: event_id} |> Talk.co_host_changeset(attrs) |> Repo.insert()
    end)
  end

  @spec update_talk(Scope.t(), Talk.t(), map()) ::
          {:ok, Talk.t()} | {:error, Changeset.t() | :not_co_host}
  def update_talk(%Scope{} = actor, %Talk{} = talk, attrs) do
    as_co_host(actor, fn ->
      talk |> Talk.co_host_changeset(attrs) |> Repo.update()
    end)
  end

  @spec delete_talk(Scope.t(), Talk.t()) :: {:ok, Talk.t()} | {:error, :not_co_host}
  def delete_talk(%Scope{} = actor, %Talk{} = talk) do
    as_co_host(actor, fn -> Repo.delete(talk) end)
  end

  ## RSVPs

  @type attendee :: %{
          id: integer(),
          display_name: String.t(),
          role: String.t() | nil,
          hiring: boolean(),
          looking_for_work: boolean(),
          happy_to_mentor: boolean(),
          open_to_speaking: boolean()
        }

  @max_rsvp_check_delay_ms :timer.hours(24)

  @doc """
  Whether RSVPs are being taken. Only a Published Event that has not started takes them.
  """
  @spec rsvps_open?(Event.t(), DateTime.t()) :: boolean()
  def rsvps_open?(%Event{} = event, %DateTime{} = now) do
    event.state == :published and DateTime.compare(event.starts_at, now) == :gt
  end

  @doc """
  Milliseconds until the next check of whether RSVPs have closed, capped at 24 hours.
  """
  @spec rsvp_check_delay_ms(Event.t(), DateTime.t()) :: non_neg_integer()
  def rsvp_check_delay_ms(%Event{} = event, %DateTime{} = now) do
    event.starts_at
    |> DateTime.diff(now, :millisecond)
    |> max(0)
    |> min(@max_rsvp_check_delay_ms)
  end

  @doc """
  Records the Member's answer to an Event, replacing any earlier answer.

  Refused with `{:error, :rsvps_closed}` unless the stored Event is open at the moment of the call.

  Going or Maybe from no answer or Not going emails the Member a confirmation with the calendar entry.
  """
  @spec rsvp(Scope.t(), Event.t(), Rsvp.state()) :: {:ok, Rsvp.t()} | {:error, :rsvps_closed}
  def rsvp(%Scope{member: %Member{} = member} = scope, %Event{id: event_id} = event, state)
      when state in [:going, :maybe, :not_going] do
    Repo.transact(fn ->
      now = DateTime.utc_now()

      if rsvps_open?(Repo.get!(Event, event_id), now) do
        previous = get_rsvp_state(scope, event)

        rsvp =
          Repo.insert!(%Rsvp{event_id: event_id, member_id: member.id, state: state},
            on_conflict: {:replace, [:state, :updated_at]},
            conflict_target: [:event_id, :member_id]
          )

        maybe_enqueue_confirmation!(previous, rsvp)
        {:ok, rsvp}
      else
        {:error, :rsvps_closed}
      end
    end)
  end

  defp maybe_enqueue_confirmation!(previous, %Rsvp{state: state} = rsvp)
       when previous in [nil, :not_going] and state in [:going, :maybe] do
    EmailWorker.enqueue_confirmation!(rsvp.event_id, rsvp.member_id)
  end

  defp maybe_enqueue_confirmation!(previous, %Rsvp{state: state})
       when previous in [:going, :maybe] or state == :not_going do
    :ok
  end

  @doc """
  The signed-in Member's answer to an Event, or nil for a visitor or no answer.
  """
  @spec get_rsvp_state(Scope.t() | nil, Event.t()) :: Rsvp.state() | nil
  def get_rsvp_state(nil, %Event{}), do: nil

  def get_rsvp_state(%Scope{member: %Member{id: member_id}}, %Event{id: event_id}) do
    Repo.one(
      from r in Rsvp,
        where: r.event_id == ^event_id and r.member_id == ^member_id,
        select: r.state
    )
  end

  @doc """
  Counts the Going and Maybe RSVPs for an Event. Not going is counted nowhere.
  """
  @spec rsvp_totals(Event.t()) :: %{going: non_neg_integer(), maybe: non_neg_integer()}
  def rsvp_totals(%Event{id: event_id}) do
    counts =
      Repo.all(
        from r in Rsvp,
          where: r.event_id == ^event_id and r.state in [:going, :maybe],
          group_by: r.state,
          select: {r.state, count(r.id)}
      )

    Map.merge(%{going: 0, maybe: 0}, Map.new(counts))
  end

  @doc """
  Lists the ids of the Members who RSVPed Going or Maybe to an Event, in Member order.
  """
  @spec list_going_and_maybe_member_ids(integer()) :: [integer()]
  def list_going_and_maybe_member_ids(event_id) do
    Repo.all(
      from r in Rsvp,
        where: r.event_id == ^event_id and r.state in [:going, :maybe],
        order_by: r.member_id,
        select: r.member_id
    )
  end

  @doc """
  Lists the email addresses of those of the given Members who are still Going or Maybe and have not left, in Member order.
  """
  @spec list_going_and_maybe_emails(Event.t(), [integer()]) :: [String.t()]
  def list_going_and_maybe_emails(%Event{id: event_id}, member_ids) do
    Repo.all(
      from r in Rsvp,
        join: m in assoc(r, :member),
        where:
          r.event_id == ^event_id and r.state in [:going, :maybe] and r.member_id in ^member_ids and
            is_nil(m.left_at),
        order_by: m.id,
        select: m.email
    )
  end

  @doc """
  Lists those of the given Members who are still Going or Maybe, confirmed and have Reminders on, in Member order.
  """
  @spec list_reminder_recipients(Event.t(), [integer()]) :: [Member.t()]
  def list_reminder_recipients(%Event{id: event_id}, member_ids) do
    Repo.all(
      from r in Rsvp,
        join: m in assoc(r, :member),
        where:
          r.event_id == ^event_id and r.state in [:going, :maybe] and r.member_id in ^member_ids and
            not is_nil(m.confirmed_at) and m.reminders,
        order_by: m.id,
        select: m
    )
  end

  @doc """
  Lists the confirmed Visible Members who RSVPed Going or Maybe, by display name, ignoring case.

  Only signed-in Members may see it. Only the fields the Attendee List shows are loaded.
  """
  @spec list_attendees(Scope.t(), Event.t()) :: %{going: [attendee()], maybe: [attendee()]}
  def list_attendees(%Scope{member: %Member{}}, %Event{id: event_id}) do
    rows =
      Repo.all(
        from r in Rsvp,
          join: m in assoc(r, :member),
          where:
            r.event_id == ^event_id and r.state in [:going, :maybe] and m.visible and
              not is_nil(m.confirmed_at),
          order_by: [fragment("? COLLATE NOCASE", m.display_name), m.id],
          select:
            {r.state,
             %{
               id: m.id,
               display_name: m.display_name,
               role: m.role,
               hiring: m.hiring,
               looking_for_work: m.looking_for_work,
               happy_to_mentor: m.happy_to_mentor,
               open_to_speaking: m.open_to_speaking
             }}
      )

    grouped = Enum.group_by(rows, &elem(&1, 0), &elem(&1, 1))
    %{going: Map.get(grouped, :going, []), maybe: Map.get(grouped, :maybe, [])}
  end

  # SQLite reports foreign key failures without a constraint name, so assoc_constraint cannot match.
  defp validate_venue_exists(changeset) do
    venue_id = Changeset.get_change(changeset, :venue_id)

    if venue_id && !Repo.exists?(from v in Venue, where: v.id == ^venue_id) do
      Changeset.add_error(changeset, :venue_id, "does not exist")
    else
      changeset
    end
  end

  defp as_co_host(actor, fun) do
    Repo.transact(fn ->
      if Accounts.co_host?(actor), do: fun.(), else: {:error, :not_co_host}
    end)
  end
end

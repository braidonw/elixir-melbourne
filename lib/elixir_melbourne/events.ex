defmodule ElixirMelbourne.Events do
  @moduledoc """
  Events and the Venues that host them.

  Writes take the acting scope and are refused unless that Member is a Co-host in
  the database. A Draft Event is visible only to Co-hosts.
  """

  import Ecto.Query, warn: false

  alias Ecto.Changeset
  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events.Event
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

    if Scope.co_host?(scope) do
      Repo.one!(query)
    else
      Repo.one!(from e in query, where: e.state != :draft)
    end
  end

  @doc """
  Returns the earliest Published Event that has not ended, with its Venue, or nil.
  """
  @spec next_event(DateTime.t()) :: Event.t() | nil
  def next_event(now \\ DateTime.utc_now()) do
    Repo.one(from e in upcoming_query(now), limit: 1)
  end

  @doc """
  Lists Published Events that have not ended, earliest start first.
  """
  @spec list_upcoming_events(DateTime.t()) :: [Event.t()]
  def list_upcoming_events(now \\ DateTime.utc_now()) do
    Repo.all(upcoming_query(now))
  end

  @doc """
  Lists Published Events that have ended, newest start first.
  """
  @spec list_past_events(DateTime.t()) :: [Event.t()]
  def list_past_events(now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    Repo.all(
      from e in Event,
        where: e.state == :published and e.ends_at <= ^now,
        order_by: [desc: e.starts_at],
        preload: :venue
    )
  end

  defp upcoming_query(now) do
    now = DateTime.truncate(now, :second)

    from e in Event,
      where: e.state == :published and e.ends_at > ^now,
      order_by: [asc: e.starts_at],
      preload: :venue
  end

  @spec change_event(Event.t(), map()) :: Changeset.t()
  def change_event(%Event{} = event, attrs \\ %{}), do: Event.changeset(event, attrs)

  @spec create_event(Scope.t(), map()) ::
          {:ok, Event.t()} | {:error, Changeset.t() | :not_co_host}
  def create_event(%Scope{} = actor, attrs) do
    as_co_host(actor, fn ->
      %Event{} |> Event.changeset(attrs) |> validate_venue_exists() |> Repo.insert()
    end)
  end

  @spec update_event(Scope.t(), Event.t(), map()) ::
          {:ok, Event.t()} | {:error, Changeset.t() | :not_co_host}
  def update_event(%Scope{} = actor, %Event{} = event, attrs) do
    as_co_host(actor, fn ->
      event |> Event.changeset(attrs) |> validate_venue_exists() |> Repo.update()
    end)
  end

  @doc """
  Moves a Draft Event to Published and records when.
  """
  @spec publish_event(Scope.t(), Event.t()) ::
          {:ok, Event.t()} | {:error, :not_co_host | :not_draft}
  def publish_event(%Scope{} = actor, %Event{id: id}) do
    as_co_host(actor, fn ->
      case Repo.preload(Repo.get!(Event, id), :venue) do
        %Event{state: :draft} = event ->
          event
          |> Changeset.change(state: :published, published_at: DateTime.utc_now(:second))
          |> Repo.update()

        %Event{state: :published} ->
          {:error, :not_draft}
      end
    end)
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

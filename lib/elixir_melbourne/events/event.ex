defmodule ElixirMelbourne.Events.Event do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.Events.Venue

  schema "events" do
    field :title, :string
    field :slug, :string
    field :description, :string
    field :starts_at, :utc_datetime
    field :ends_at, :utc_datetime
    field :state, Ecto.Enum, values: [:draft, :published, :cancelled], default: :draft
    field :published_at, :utc_datetime
    field :stream_url, :string
    field :starts_at_local, :naive_datetime, virtual: true
    field :ends_at_local, :naive_datetime, virtual: true

    belongs_to :venue, Venue

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for the fields a Co-host edits.

  Times are entered as Melbourne wall-clock time in `starts_at_local` and
  `ends_at_local`, and stored as UTC. `state` and `published_at` are never cast.

  The slug is cast only while the Event is a Draft, because links to a Published Event are already out.
  """
  def changeset(event, attrs) do
    event
    |> prefill_local_times()
    |> cast(attrs, [
      :title,
      :description,
      :stream_url,
      :venue_id,
      :starts_at_local,
      :ends_at_local | slug_field(event)
    ])
    |> validate_required([:title, :description, :venue_id, :starts_at_local, :ends_at_local])
    |> validate_length(:title, max: 120)
    |> validate_length(:description, max: 10_000)
    |> validate_length(:stream_url, max: 500)
    |> validate_change(:stream_url, &validate_https_url/2)
    |> put_utc_time(:starts_at, :starts_at_local)
    |> put_utc_time(:ends_at, :ends_at_local)
    |> validate_end_after_start()
    |> validate_slug(event)
  end

  defp slug_field(%__MODULE__{state: :draft}), do: [:slug]
  defp slug_field(%__MODULE__{state: state}) when state in [:published, :cancelled], do: []

  defp validate_slug(changeset, event) do
    changeset
    |> validate_length(:slug, max: 60)
    |> validate_format(:slug, ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/,
      message: "use lowercase letters, numbers and single hyphens"
    )
    |> validate_format(:slug, ~r/[a-z]/, message: "must contain a letter")
    |> unique_constraint(:slug)
    |> require_persisted_slug(event)
  end

  defp require_persisted_slug(changeset, %__MODULE__{__meta__: %{state: :loaded}}) do
    validate_required(changeset, [:slug])
  end

  defp require_persisted_slug(changeset, %__MODULE__{__meta__: %{state: :built}}), do: changeset

  defp prefill_local_times(%__MODULE__{} = event) do
    %{
      event
      | starts_at_local: event.starts_at_local || local_naive(event.starts_at),
        ends_at_local: event.ends_at_local || local_naive(event.ends_at)
    }
  end

  defp local_naive(nil), do: nil
  defp local_naive(utc), do: utc |> MelbourneTime.to_local() |> DateTime.to_naive()

  defp put_utc_time(changeset, field, local_field) do
    case get_change(changeset, local_field) do
      %NaiveDateTime{} = naive ->
        case MelbourneTime.to_utc(naive) do
          {:ok, utc} ->
            put_change(changeset, field, utc)

          {:error, :daylight_saving} ->
            add_error(
              changeset,
              local_field,
              "falls in a daylight saving change, pick another time"
            )
        end

      nil ->
        changeset
    end
  end

  defp validate_end_after_start(changeset) do
    starts_at = get_field(changeset, :starts_at)
    ends_at = get_field(changeset, :ends_at)

    if time_errors?(changeset) or is_nil(starts_at) or is_nil(ends_at) or
         DateTime.compare(ends_at, starts_at) == :gt do
      changeset
    else
      add_error(changeset, :ends_at_local, "must be after the start")
    end
  end

  defp time_errors?(changeset) do
    Keyword.has_key?(changeset.errors, :starts_at_local) or
      Keyword.has_key?(changeset.errors, :ends_at_local)
  end

  defp validate_https_url(field, value) do
    if https_url?(value), do: [], else: [{field, "must be an https link"}]
  end

  defp https_url?(value) do
    match?(
      {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "",
      URI.new(value)
    )
  end
end

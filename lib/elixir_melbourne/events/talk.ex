defmodule ElixirMelbourne.Events.Talk do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Speaker

  schema "talks" do
    field :title, :string
    field :abstract, :string
    field :length, Ecto.Enum, values: [:lightning, :full]

    belongs_to :event, Event
    has_many :speakers, Speaker, on_replace: :delete, preload_order: [asc: :id]

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for the fields a Co-host edits.

  `event_id` is never cast. A Talk needs at least one Speaker.
  """
  def co_host_changeset(talk, attrs) do
    talk
    |> cast(attrs, [:title, :abstract, :length])
    |> validate_required([:title, :abstract, :length])
    |> validate_length(:title, max: 120)
    |> validate_length(:abstract, max: 5000)
    |> cast_assoc(:speakers,
      with: &Speaker.changeset/2,
      sort_param: :speakers_sort,
      drop_param: :speakers_drop,
      required: true
    )
  end

  @doc """
  The options for a length select.
  """
  @spec length_options() :: [{String.t(), atom()}]
  def length_options do
    [{"Lightning (about 10 minutes)", :lightning}, {"Full (about 25 minutes)", :full}]
  end
end

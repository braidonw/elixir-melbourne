defmodule ElixirMelbourne.Proposals.Proposal do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Events.Talk

  schema "proposals" do
    field :title, :string
    field :abstract, :string
    field :length, Ecto.Enum, values: [:lightning, :full]

    field :state, Ecto.Enum,
      values: [:submitted, :accepted, :declined, :withdrawn, :scheduled],
      default: :submitted

    field :notes, :string

    belongs_to :member, Member
    belongs_to :talk, Talk

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for the fields the author edits.

  `state`, `member_id` and `notes` are never cast.
  """
  def author_changeset(proposal, attrs) do
    proposal
    |> cast(attrs, [:title, :abstract, :length])
    |> validate_required([:title, :abstract, :length])
    |> validate_length(:title, max: 120)
    |> validate_length(:abstract, max: 5000)
  end

  @doc """
  A changeset for the notes only Co-hosts see.
  """
  def notes_changeset(proposal, attrs) do
    proposal
    |> cast(attrs, [:notes])
    |> validate_length(:notes, max: 5000)
  end
end

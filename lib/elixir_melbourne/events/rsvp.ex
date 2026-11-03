defmodule ElixirMelbourne.Events.Rsvp do
  use Ecto.Schema

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Events.Event

  schema "rsvps" do
    field :state, Ecto.Enum, values: [:going, :maybe, :not_going]

    belongs_to :event, Event
    belongs_to :member, Member

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}
  @type state :: :going | :maybe | :not_going
end

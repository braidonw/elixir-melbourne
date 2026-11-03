defmodule ElixirMelbourne.Accounts.MemberToken do
  @moduledoc false
  use Ecto.Schema

  alias ElixirMelbourne.Accounts.MemberToken

  @rand_size 32

  @type t :: %__MODULE__{}

  schema "members_tokens" do
    field :token, :binary
    field :context, :string
    belongs_to :member, ElixirMelbourne.Accounts.Member

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  Builds a random session token and its database record.
  """
  def build_session_token(member) do
    token = :crypto.strong_rand_bytes(@rand_size)
    {token, %MemberToken{token: token, context: "session", member_id: member.id}}
  end
end

defmodule ElixirMelbourne.Accounts.MemberToken do
  @moduledoc false
  use Ecto.Schema
  import Ecto.Query
  alias ElixirMelbourne.Accounts.MemberToken

  @rand_size 32
  @session_validity_in_days 14

  schema "members_tokens" do
    field :token, :binary
    field :context, :string
    field :authenticated_at, :utc_datetime
    belongs_to :member, ElixirMelbourne.Accounts.Member

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  Generates a session token to be stored in the signed session or cookie.

  Tokens are also stored in the database so individual sessions can be expired.
  """
  def build_session_token(member) do
    token = :crypto.strong_rand_bytes(@rand_size)
    dt = member.authenticated_at || DateTime.utc_now(:second)

    {token,
     %MemberToken{token: token, context: "session", member_id: member.id, authenticated_at: dt}}
  end

  @doc """
  Returns the query that finds the Member for a session token and the token's creation time.

  The token is valid if it matches the database and is younger than the session validity.
  """
  def verify_session_token_query(token) do
    query =
      from token in by_token_and_context_query(token, "session"),
        join: member in assoc(token, :member),
        where: token.inserted_at > ago(@session_validity_in_days, "day"),
        select: {%{member | authenticated_at: token.authenticated_at}, token.inserted_at}

    {:ok, query}
  end

  defp by_token_and_context_query(token, context) do
    from MemberToken, where: [token: ^token, context: ^context]
  end
end

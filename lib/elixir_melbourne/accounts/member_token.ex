defmodule ElixirMelbourne.Accounts.MemberToken do
  @moduledoc false
  use Ecto.Schema

  alias ElixirMelbourne.Accounts.MemberToken

  @rand_size 32

  schema "members_tokens" do
    field :token, :binary
    field :context, :string
    field :sent_to, :string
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

  @doc """
  Builds a random magic-link token and its database record.

  Returns the URL-safe token to send and the record holding only its SHA-256 hash.
  """
  def build_magic_link_token(member) do
    token = :crypto.strong_rand_bytes(@rand_size)

    {Base.url_encode64(token, padding: false),
     %MemberToken{
       token: :crypto.hash(:sha256, token),
       context: "login",
       sent_to: member.email,
       member_id: member.id
     }}
  end

  @doc """
  Decodes a URL-safe magic-link token to the hash stored in the database.
  """
  @spec magic_link_hash(term()) :: {:ok, binary()} | :error
  def magic_link_hash(encoded) when is_binary(encoded) do
    case Base.url_decode64(encoded, padding: false) do
      {:ok, token} when byte_size(token) == @rand_size -> {:ok, :crypto.hash(:sha256, token)}
      {:ok, _wrong_length} -> :error
      :error -> :error
    end
  end

  def magic_link_hash(_encoded), do: :error
end

defmodule ElixirMelbourne.AccountsFixtures do
  @moduledoc """
  Test helpers for creating Members.
  """

  import Ecto.Query

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Repo

  def unique_member_email, do: "member#{System.unique_integer([:positive])}@example.com"

  def member_fixture(attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        email: unique_member_email(),
        display_name: "Member #{System.unique_integer([:positive])}"
      })

    Repo.insert!(struct!(Member, attrs))
  end

  def member_scope_fixture(member \\ member_fixture()) do
    Scope.for_member(member)
  end

  def override_token_authenticated_at(token, authenticated_at) when is_binary(token) do
    Repo.update_all(
      from(t in Accounts.MemberToken, where: t.token == ^token),
      set: [authenticated_at: authenticated_at]
    )
  end

  def offset_member_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    Repo.update_all(
      from(ut in Accounts.MemberToken, where: ut.token == ^token),
      set: [inserted_at: dt, authenticated_at: dt]
    )
  end
end

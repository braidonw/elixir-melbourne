defmodule ElixirMelbourne.AccountsFixtures do
  @moduledoc """
  Test helpers for creating Members.
  """

  import Ecto.Query

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Repo

  def unique_member_email, do: "member#{System.unique_integer([:positive])}@example.com"

  def member_fixture(attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        email: unique_member_email(),
        display_name: "Member #{System.unique_integer([:positive])}",
        confirmed_at: DateTime.utc_now(:second)
      })

    Repo.insert!(struct!(Member, attrs))
  end

  def offset_member_token(token, amount_to_add, unit) do
    dt = DateTime.add(DateTime.utc_now(:second), amount_to_add, unit)

    Repo.update_all(
      from(ut in Accounts.MemberToken, where: ut.token == ^token),
      set: [inserted_at: dt]
    )
  end
end

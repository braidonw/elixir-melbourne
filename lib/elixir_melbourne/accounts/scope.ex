defmodule ElixirMelbourne.Accounts.Scope do
  @moduledoc """
  The caller of a request, carrying the signed-in Member.
  """

  alias ElixirMelbourne.Accounts.Member

  defstruct member: nil

  def for_member(%Member{} = member), do: %__MODULE__{member: member}
end

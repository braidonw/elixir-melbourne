defmodule ElixirMelbourne.Accounts.Scope do
  @moduledoc """
  The caller of a request, carrying the signed-in Member.
  """

  alias ElixirMelbourne.Accounts.Member

  defstruct member: nil

  @type t :: %__MODULE__{member: Member.t()}

  def for_member(%Member{} = member), do: %__MODULE__{member: member}

  @doc """
  Whether the scope's Member is a Co-host. Accepts a nil scope.
  """
  @spec co_host?(t() | nil) :: boolean()
  def co_host?(%__MODULE__{member: %Member{co_host: co_host}}), do: co_host
  def co_host?(nil), do: false
end

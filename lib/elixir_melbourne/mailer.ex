defmodule ElixirMelbourne.Mailer do
  use Swoosh.Mailer, otp_app: :elixir_melbourne

  @doc """
  The sender of every email the site sends.
  """
  @spec from() :: {String.t(), String.t()}
  def from, do: {"Elixir Melbourne", "hello@elixir.melbourne"}
end

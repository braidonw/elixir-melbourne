defmodule ElixirMelbourne.RateLimitedAdapter do
  @moduledoc """
  A Swoosh adapter that answers every delivery with Resend's 429 rate limit error.
  """

  use Swoosh.Adapter

  @error {:error, {429, %{"name" => "rate_limit_exceeded"}}}

  @impl Swoosh.Adapter
  def deliver(_email, _config), do: @error

  @impl Swoosh.Adapter
  def deliver_many(_emails, _config), do: @error
end

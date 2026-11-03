defmodule ElixirMelbourne.EventsFixtures do
  @moduledoc """
  Test helpers for creating Venues and Events.
  """

  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourne.Repo

  def venue_fixture(attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        name: "Venue #{System.unique_integer([:positive])}",
        address: "1 Collins Street, Melbourne VIC 3000"
      })

    Repo.insert!(struct!(Venue, attrs))
  end

  def event_fixture(attrs \\ %{}) do
    attrs =
      attrs
      |> Enum.into(%{
        title: "Event #{System.unique_integer([:positive])}",
        description: "An evening of Elixir.",
        starts_at: ~U[2026-11-18 07:00:00Z],
        ends_at: ~U[2026-11-18 10:00:00Z],
        state: :draft
      })
      |> Map.put_new_lazy(:venue_id, fn -> venue_fixture().id end)

    Repo.insert!(struct!(Event, attrs))
  end
end

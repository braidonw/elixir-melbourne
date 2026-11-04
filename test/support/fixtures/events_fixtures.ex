defmodule ElixirMelbourne.EventsFixtures do
  @moduledoc """
  Test helpers for creating Venues, Events, Talks and RSVPs.
  """

  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourne.Events.Rsvp
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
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
    {:ok, starts_at} =
      DateTime.utc_now()
      |> MelbourneTime.to_local()
      |> DateTime.to_date()
      |> Date.add(7)
      |> NaiveDateTime.new!(~T[18:00:00])
      |> MelbourneTime.to_utc()

    attrs =
      attrs
      |> Enum.into(%{
        title: "Event #{System.unique_integer([:positive])}",
        slug: "event-#{System.unique_integer([:positive])}",
        description: "An evening of Elixir.",
        starts_at: starts_at,
        ends_at: DateTime.add(starts_at, 3, :hour),
        state: :draft
      })
      |> Map.put_new_lazy(:venue_id, fn -> venue_fixture().id end)

    Repo.insert!(struct!(Event, attrs))
  end

  def talk_fixture(event, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        event_id: event.id,
        title: "Talk #{System.unique_integer([:positive])}",
        abstract: "All about Elixir.",
        length: :full,
        speakers: [%Speaker{name: "Guest #{System.unique_integer([:positive])}"}]
      })

    Talk |> struct!(attrs) |> Repo.insert!()
  end

  def rsvp_fixture(event, member, state) do
    Repo.insert!(%Rsvp{event_id: event.id, member_id: member.id, state: state})
  end
end

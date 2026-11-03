defmodule ElixirMelbourneWeb.ICalendar do
  @moduledoc """
  Renders Events as an iCalendar (RFC 5545) object.

  The feed and the single-Event download share this, so an Event's entry is the same in both.
  """

  use ElixirMelbourneWeb, :verified_routes

  alias ElixirMelbourne.Events.Event

  @uid_host "elixir.melbourne"
  @max_line_octets 75

  @doc """
  Renders a calendar holding one entry per Event. Each Event needs its Venue loaded.
  """
  @spec render([Event.t()]) :: String.t()
  def render(events) do
    lines =
      ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Elixir Melbourne//Events//EN"] ++
        ["X-WR-CALNAME:Elixir Melbourne"] ++
        Enum.flat_map(events, &event_lines/1) ++
        ["END:VCALENDAR"]

    Enum.map_join(lines, &(fold(&1) <> "\r\n"))
  end

  defp event_lines(%Event{} = event) do
    event_url = url(~p"/events/#{event.id}")

    [
      "BEGIN:VEVENT",
      "UID:event-#{event.id}@#{@uid_host}",
      "DTSTAMP:#{timestamp(last_modified(event))}",
      "DTSTART:#{timestamp(event.starts_at)}",
      "DTEND:#{timestamp(event.ends_at)}",
      "SUMMARY:#{escape(summary(event))}",
      "LOCATION:#{escape("#{event.venue.name}, #{event.venue.address}")}",
      "URL:#{event_url}",
      "DESCRIPTION:#{escape(event_url)}",
      "STATUS:#{status(event)}",
      "END:VEVENT"
    ]
  end

  defp last_modified(event), do: Enum.max([event.updated_at, event.venue.updated_at], DateTime)

  defp summary(%Event{state: :cancelled, title: title}), do: "Cancelled: " <> title
  defp summary(%Event{title: title}), do: title

  defp status(%Event{state: :cancelled}), do: "CANCELLED"
  defp status(%Event{state: state}) when state in [:draft, :published], do: "CONFIRMED"

  defp timestamp(datetime), do: Calendar.strftime(datetime, "%Y%m%dT%H%M%SZ")

  defp escape(text) do
    text
    |> String.replace(["\r\n", "\r"], "\n")
    |> String.replace("\\", "\\\\")
    |> String.replace(";", "\;")
    |> String.replace(",", "\\,")
    |> String.replace("\n", "\\n")
  end

  defp fold(line, limit \\ @max_line_octets)

  defp fold(line, limit) when byte_size(line) <= limit, do: line

  defp fold(line, limit) do
    {head, tail} = split_octets(line, limit)
    head <> "\r\n " <> fold(tail, @max_line_octets - 1)
  end

  defp split_octets(line, limit) do
    case line do
      <<_::binary-size(^limit), next, _::binary>> when next in 0x80..0xBF ->
        split_octets(line, limit - 1)

      <<head::binary-size(^limit), tail::binary>> ->
        {head, tail}
    end
  end
end

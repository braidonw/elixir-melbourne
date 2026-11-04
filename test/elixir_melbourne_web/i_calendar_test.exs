defmodule ElixirMelbourneWeb.ICalendarTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourneWeb.ICalendar

  defp venue(attrs \\ %{}) do
    struct!(
      %Venue{
        id: 3,
        name: "Fed Square Hub",
        address: "Federation Square, Melbourne VIC 3001",
        updated_at: ~U[2026-09-01 00:00:00Z]
      },
      attrs
    )
  end

  defp event(attrs \\ %{}) do
    struct!(
      %Event{
        id: 7,
        slug: "nov-2026",
        title: "November meetup",
        description: "Talks and pizza.",
        state: :published,
        starts_at: ~U[2026-11-18 07:00:00Z],
        ends_at: ~U[2026-11-18 10:00:00Z],
        updated_at: ~U[2026-10-01 03:04:05Z],
        venue: venue()
      },
      attrs
    )
  end

  defp lines(ics), do: ics |> String.split("\r\n") |> Enum.drop(-1)

  defp unfold(ics), do: String.replace(ics, "\r\n ", "")

  defp property(ics, name) do
    ics
    |> unfold()
    |> String.split("\r\n")
    |> Enum.find_value(fn line ->
      case String.split(line, ":", parts: 2) do
        [^name, value] -> value
        _ -> nil
      end
    end)
  end

  defp assert_valid(ics) do
    assert String.ends_with?(ics, "\r\n")
    refute String.replace(ics, "\r\n", "") =~ ~r/[\r\n]/

    for line <- lines(ics) do
      assert String.valid?(line)
      assert byte_size(line) <= 75
    end

    unfolded = ics |> unfold() |> String.split("\r\n") |> Enum.drop(-1)
    assert hd(unfolded) == "BEGIN:VCALENDAR"
    assert List.last(unfolded) == "END:VCALENDAR"
    assert "VERSION:2.0" in unfolded
    assert Enum.any?(unfolded, &String.starts_with?(&1, "PRODID:"))

    blocks =
      Regex.scan(~r/BEGIN:VEVENT\r\n(.*?)END:VEVENT\r\n/s, unfold(ics), capture: :all_but_first)

    assert Enum.count(unfolded, &(&1 == "BEGIN:VEVENT")) == length(blocks)
    assert Enum.count(unfolded, &(&1 == "END:VEVENT")) == length(blocks)

    for [block] <- blocks, name <- ~w(UID DTSTAMP DTSTART DTEND) do
      assert length(Regex.scan(~r/^#{name}:/m, block)) == 1
    end
  end

  test "renders a Published Event as exactly these lines" do
    assert ICalendar.render([event()]) ==
             Enum.join(
               [
                 "BEGIN:VCALENDAR",
                 "VERSION:2.0",
                 "PRODID:-//Elixir Melbourne//Events//EN",
                 "X-WR-CALNAME:Elixir Melbourne",
                 "BEGIN:VEVENT",
                 "UID:event-7@elixir.melbourne",
                 "DTSTAMP:20261001T030405Z",
                 "DTSTART:20261118T070000Z",
                 "DTEND:20261118T100000Z",
                 "SUMMARY:Elixir Melbourne: November meetup",
                 "LOCATION:Fed Square Hub\\, Federation Square\\, Melbourne VIC 3001",
                 "URL:http://localhost:4000/events/nov-2026",
                 "DESCRIPTION:http://localhost:4000/events/nov-2026",
                 "STATUS:CONFIRMED",
                 "END:VEVENT",
                 "END:VCALENDAR",
                 ""
               ],
               "\r\n"
             )
  end

  test "a multi-Event feed is valid iCalendar" do
    ics =
      ICalendar.render([
        event(),
        event(%{id: 8, slug: "social", title: "Social"}),
        event(%{id: 9, slug: "nov-2026-2"})
      ])

    assert_valid(ics)
    assert length(Regex.scan(~r/^BEGIN:VEVENT\r$/m, ics)) == 3
  end

  test "an empty feed is a calendar with no entries" do
    ics = ICalendar.render([])

    assert_valid(ics)
    refute ics =~ "VEVENT"
  end

  test "escapes commas, semicolons, backslashes and line breaks in text" do
    ics =
      ICalendar.render([
        event(%{title: "Elixir, OTP; and C:\\temp\r\nsecond\rthird\nfourth"}),
        event(%{id: 8, venue: venue(%{name: "Hall; East", address: "1 A St,\nMelbourne"})})
      ])

    assert_valid(ics)

    assert property(ics, "SUMMARY") ==
             "Elixir Melbourne: Elixir\\, OTP\\; and C:\\\\temp\\nsecond\\nthird\\nfourth"

    assert ics =~ "LOCATION:Hall\\; East\\, 1 A St\\,\\nMelbourne\r\n"
  end

  test "folds long lines at 75 octets without splitting a multi-byte character" do
    title = String.duplicate("é", 60) <> String.duplicate("😀", 30) <> String.duplicate("a", 100)
    ics = ICalendar.render([event(%{title: title})])

    assert_valid(ics)
    assert Enum.any?(lines(ics), &String.starts_with?(&1, " "))
    assert property(ics, "SUMMARY") == "Elixir Melbourne: " <> title
  end

  test "a Cancelled Event is marked cancelled and prefixed" do
    ics = ICalendar.render([event(%{state: :cancelled})])

    assert ics =~ "STATUS:CANCELLED\r\n"
    assert ics =~ "SUMMARY:Cancelled: Elixir Melbourne: November meetup\r\n"
    refute ics =~ "STATUS:CONFIRMED"
  end

  test "a title already starting with Elixir Melbourne is not prefixed twice" do
    for title <- ["Elixir Melbourne November", "elixir melbourne: Social"] do
      assert property(ICalendar.render([event(%{title: title})]), "SUMMARY") == title
    end

    ics = ICalendar.render([event(%{state: :cancelled, title: "Elixir Melbourne November"})])
    assert property(ics, "SUMMARY") == "Cancelled: Elixir Melbourne November"
  end

  test "DTSTAMP follows the later of the Event and Venue edits" do
    stale_venue = venue(%{updated_at: ~U[2026-09-01 00:00:00Z]})
    fresh_venue = venue(%{updated_at: ~U[2026-10-05 12:00:00Z]})

    assert property(ICalendar.render([event(%{venue: stale_venue})]), "DTSTAMP") ==
             "20261001T030405Z"

    assert property(ICalendar.render([event(%{venue: fresh_venue})]), "DTSTAMP") ==
             "20261005T120000Z"
  end

  test "the UID is unchanged after the Event is edited" do
    co_host = Scope.for_member(member_fixture(%{co_host: true}))
    event = event_fixture(%{state: :published})
    [before_edit] = Events.list_calendar_events()

    assert {:ok, _} =
             Events.update_event(co_host, event, %{
               "title" => "Renamed",
               "date_local" => "2026-12-01",
               "starts_time_local" => "18:00",
               "ends_time_local" => "21:00"
             })

    [after_edit] = Events.list_calendar_events()

    assert after_edit.title == "Renamed"
    assert property(ICalendar.render([after_edit]), "UID") == "event-#{event.id}@elixir.melbourne"

    assert property(ICalendar.render([before_edit]), "UID") ==
             property(ICalendar.render([after_edit]), "UID")
  end
end

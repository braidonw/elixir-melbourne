defmodule ElixirMelbourneWeb.EventTimeTest do
  use ExUnit.Case, async: true

  alias ElixirMelbourneWeb.EventTime

  describe "range/2" do
    test "formats a same-day Event in Melbourne time" do
      assert EventTime.range(~U[2026-11-18 07:00:00Z], ~U[2026-11-18 10:00:00Z]) ==
               "Wednesday 18 November 2026, 6:00pm to 9:00pm"
    end

    test "uses the winter offset outside daylight saving" do
      assert EventTime.range(~U[2026-06-16 08:00:00Z], ~U[2026-06-16 11:30:00Z]) ==
               "Tuesday 16 June 2026, 6:00pm to 9:30pm"
    end

    test "adds the end date when the end falls on a later Melbourne day" do
      assert EventTime.range(~U[2026-11-20 07:00:00Z], ~U[2026-11-20 13:30:00Z]) ==
               "Friday 20 November 2026, 6:00pm to Saturday 21 November 2026, 12:30am"
    end

    test "compares Melbourne dates rather than UTC dates" do
      assert EventTime.range(~U[2026-11-18 11:00:00Z], ~U[2026-11-18 13:00:00Z]) ==
               "Wednesday 18 November 2026, 10:00pm to Thursday 19 November 2026, 12:00am"
    end
  end

  test "moment/1 formats a single moment in Melbourne time" do
    assert EventTime.moment(~U[2026-11-18 02:05:00Z]) == "Wednesday 18 November 2026, 1:05pm"
  end

  test "date/1 formats the Melbourne date" do
    assert EventTime.date(~U[2026-11-18 14:00:00Z]) == "19 November 2026"
  end

  test "month/1 and day/1 use the Melbourne date" do
    assert EventTime.month(~U[2026-11-18 14:00:00Z]) == "Nov"
    assert EventTime.day(~U[2026-11-18 14:00:00Z]) == 19
  end
end

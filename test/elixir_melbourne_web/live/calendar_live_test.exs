defmodule ElixirMelbourneWeb.CalendarLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  alias ElixirMelbourneWeb.CalendarLive

  test "explains how to subscribe and links the feed", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/calendar")

    assert has_element?(view, "h1", "Calendar")
    assert has_element?(view, "#calendar-feed-url", "http://localhost:4000/calendar.ics")
    assert has_element?(view, ~s(#subscribe-webcal[href="webcal://localhost:4000/calendar.ics"]))

    assert has_element?(
             view,
             ~s(#subscribe-google[href="https://calendar.google.com/calendar/r?cid=webcal%3A%2F%2Flocalhost%3A4000%2Fcalendar.ics"])
           )

    assert html =~ ~s(href="/calendar")
  end

  test "subscribe links for a production feed URL drop the default port" do
    assert CalendarLive.subscribe_urls("https://elixir.melbourne/calendar.ics") == %{
             webcal: "webcal://elixir.melbourne/calendar.ics",
             google:
               "https://calendar.google.com/calendar/r?cid=webcal%3A%2F%2Felixir.melbourne%2Fcalendar.ics"
           }
  end
end

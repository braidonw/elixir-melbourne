defmodule ElixirMelbourneWeb.CalendarControllerTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.EventsFixtures

  defp vevent_blocks(body) do
    ~r/BEGIN:VEVENT\r\n.*?END:VEVENT\r\n/s |> Regex.scan(body) |> List.flatten()
  end

  describe "GET /calendar.ics" do
    test "serves the feed to a visitor as text/calendar", %{conn: conn} do
      event = event_fixture(%{state: :published, title: "November meetup"})
      event_fixture(%{title: "Secret draft"})

      conn = get(conn, ~p"/calendar.ics")

      assert response(conn, 200) =~ "UID:event-#{event.id}@elixir.melbourne"
      assert ["text/calendar; charset=utf-8"] = get_resp_header(conn, "content-type")
      assert [_] = vevent_blocks(conn.resp_body)
      refute conn.resp_body =~ "Secret draft"
    end

    test "serves the feed when the client only accepts text/calendar", %{conn: conn} do
      event_fixture(%{state: :published})

      conn = conn |> put_req_header("accept", "text/calendar") |> get(~p"/calendar.ics")

      assert response(conn, 200) =~ "BEGIN:VEVENT"
    end

    test "serves an empty calendar when there are no Events", %{conn: conn} do
      conn = get(conn, ~p"/calendar.ics")

      body = response(conn, 200)
      assert body =~ "BEGIN:VCALENDAR"
      refute body =~ "VEVENT"
    end
  end

  describe "GET /events/:id/calendar.ics" do
    test "downloads the same entry the feed carries", %{conn: conn} do
      event = event_fixture(%{state: :published})
      other = event_fixture(%{state: :published})

      feed = conn |> get(~p"/calendar.ics") |> response(200)
      conn = get(conn, ~p"/events/#{event.id}/calendar.ics")

      assert ["text/calendar; charset=utf-8"] = get_resp_header(conn, "content-type")

      assert get_resp_header(conn, "content-disposition") ==
               ["attachment; filename=\"elixir-melbourne-#{event.id}.ics\""]

      assert [block] = vevent_blocks(response(conn, 200))
      assert block in vevent_blocks(feed)
      assert block =~ "UID:event-#{event.id}@"
      refute conn.resp_body =~ "event-#{other.id}@"
    end

    test "downloads a Cancelled Event with its cancelled status", %{conn: conn} do
      event = event_fixture(%{state: :cancelled})

      conn = get(conn, ~p"/events/#{event.id}/calendar.ics")

      assert response(conn, 200) =~ "STATUS:CANCELLED"
    end

    test "a Draft is a 404", %{conn: conn} do
      draft = event_fixture()

      assert_error_sent 404, fn -> get(conn, ~p"/events/#{draft.id}/calendar.ics") end
    end
  end
end

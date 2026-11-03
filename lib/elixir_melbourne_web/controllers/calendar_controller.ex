defmodule ElixirMelbourneWeb.CalendarController do
  use ElixirMelbourneWeb, :controller

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.ICalendar

  def feed(conn, _params) do
    conn
    |> put_resp_content_type("text/calendar")
    |> send_resp(200, ICalendar.render(Events.list_calendar_events()))
  end

  def event(conn, %{"id" => id}) do
    event = Events.get_event!(nil, id)

    conn
    |> put_resp_content_type("text/calendar")
    |> put_resp_header(
      "content-disposition",
      ~s(attachment; filename="elixir-melbourne-#{event.id}.ics")
    )
    |> send_resp(200, ICalendar.render([event]))
  end
end

defmodule ElixirMelbourneWeb.HealthCheck do
  @moduledoc """
  Answers `GET /up` and `HEAD /up` before sessions, logging and the router, so the container health check never touches the database.
  """

  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{method: method, path_info: ["up"]} = conn, _opts)
      when method in ["GET", "HEAD"] do
    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(200, "ok")
    |> halt()
  end

  def call(conn, _opts), do: conn
end

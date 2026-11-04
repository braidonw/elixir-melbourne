defmodule ElixirMelbourneWeb.UnsubscribeController do
  use ElixirMelbourneWeb, :controller

  alias ElixirMelbourne.Accounts

  def create(conn, params) do
    Accounts.unsubscribe(params["token"])
    send_resp(conn, 200, "")
  end
end

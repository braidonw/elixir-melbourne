defmodule ElixirMelbourneWeb.PageController do
  use ElixirMelbourneWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end

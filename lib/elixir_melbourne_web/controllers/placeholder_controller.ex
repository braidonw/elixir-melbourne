defmodule ElixirMelbourneWeb.PlaceholderController do
  use ElixirMelbourneWeb, :controller

  def show(conn, _params) do
    render(conn, :show, page_title: "Nothing here yet")
  end
end

defmodule ElixirMelbourneWeb.JoinLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  test "shows the home page QR code and URL to a visitor", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/join")

    assert has_element?(view, "#join-qr svg")
    assert has_element?(view, "#join-url", url(~p"/"))
  end
end

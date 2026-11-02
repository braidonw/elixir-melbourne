defmodule ElixirMelbourneWeb.PageControllerTest do
  use ElixirMelbourneWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "Peace of mind from prototype to production"
  end
end

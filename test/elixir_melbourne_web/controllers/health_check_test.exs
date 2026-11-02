defmodule ElixirMelbourneWeb.HealthCheckTest do
  use ElixirMelbourneWeb.ConnCase

  test "GET /up returns 200", %{conn: conn} do
    assert conn |> get("/up") |> response(200) == "ok"
  end

  test "HEAD /up returns 200", %{conn: conn} do
    assert conn |> head("/up") |> response(200)
  end
end

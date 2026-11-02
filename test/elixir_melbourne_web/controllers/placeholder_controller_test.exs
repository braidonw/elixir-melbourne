defmodule ElixirMelbourneWeb.PlaceholderControllerTest do
  use ElixirMelbourneWeb.ConnCase

  for path <- ~w(/events /talks /members /propose /sign-in /calendar) do
    test "GET #{path} renders the placeholder with the navigation and footer", %{conn: conn} do
      doc = conn |> get(unquote(path)) |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query("h1") |> LazyHTML.text() == "Nothing here yet"

      assert doc |> LazyHTML.query(~s(nav[aria-label="Main"] a[href="/propose"])) |> Enum.count() ==
               1

      assert doc |> LazyHTML.query(~s(footer a[href="/calendar"])) |> Enum.count() == 1
    end
  end
end

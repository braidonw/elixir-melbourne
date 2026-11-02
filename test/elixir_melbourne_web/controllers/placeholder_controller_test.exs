defmodule ElixirMelbourneWeb.PlaceholderControllerTest do
  use ElixirMelbourneWeb.ConnCase

  for path <- ~w(/events /talks /members /propose /sign-in /calendar.ics) do
    test "GET #{path} renders the placeholder with the navigation and footer", %{conn: conn} do
      html = conn |> get(unquote(path)) |> html_response(200)

      assert html =~ "Nothing here yet"
      assert html =~ "Propose a talk"
      assert html =~ "Calendar feed"
    end
  end
end

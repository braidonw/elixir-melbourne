defmodule ElixirMelbourneWeb.SiteShellTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "home page" do
    test "renders the welcome and empty state with the navigation and footer", %{conn: conn} do
      {:ok, view, html} = live(conn, ~p"/")

      assert html =~ "The next event will be announced here."
      assert has_element?(view, "h1", "Elixir Melbourne")
      assert_shell(view)
    end
  end

  describe "code of conduct page" do
    test "renders the full code with the navigation and footer", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/code-of-conduct")

      assert has_element?(view, "h1", "Code of conduct")
      assert has_element?(view, "h2", "Our pledge")
      assert has_element?(view, "h2", "How to report")
      assert has_element?(view, "h2", "Attribution")
      assert_shell(view)
    end

    test "is reachable from the footer", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s(footer a[href="/code-of-conduct"]), "Code of conduct")
    end
  end

  defp assert_shell(view) do
    for {label, path} <- [
          {"Events", "/events"},
          {"Talks", "/talks"},
          {"Members", "/members"},
          {"Propose a talk", "/propose"}
        ] do
      assert has_element?(view, ~s(nav[aria-label="Main"] a[href="#{path}"]), label)
    end

    assert has_element?(view, ~s(header a[href="/sign-in"]), "Sign in")
    assert has_element?(view, ~s(footer a[href="/code-of-conduct"]), "Code of conduct")
    assert has_element?(view, ~s(footer a[href="/calendar.ics"]), "Calendar feed")
  end
end

defmodule ElixirMelbourneWeb.SignInLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  test "shows the GitHub sign-in button and the email note", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/sign-in")

    assert has_element?(view, "h1", "Sign in")

    assert has_element?(
             view,
             ~s(a#github-sign-in.btn.btn-primary[href="/auth/github"]),
             "Sign in with GitHub"
           )

    assert has_element?(view, "p", "Email sign-in is coming soon.")
  end
end

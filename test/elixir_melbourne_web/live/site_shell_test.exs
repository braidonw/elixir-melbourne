defmodule ElixirMelbourneWeb.SiteShellTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  describe "home page" do
    test "renders the welcome and empty state with the navigation and footer", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "p", "The Next Event will be announced here.")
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
  end

  describe "signed in" do
    setup :register_and_log_in_member

    test "home page shows the display name and a sign out button", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "header #current-member", member.display_name)
      assert has_element?(view, ~s(#desktop-sign-out[data-method="delete"]))
      refute has_element?(view, ~s(header a[href="/sign-in"]))
    end

    test "placeholder pages show the display name and a sign out button", %{
      conn: conn,
      member: member
    } do
      doc = conn |> get(~p"/members") |> html_response(200) |> LazyHTML.from_document()

      assert doc |> LazyHTML.query("header #current-member") |> LazyHTML.text() |> String.trim() ==
               member.display_name

      assert doc |> LazyHTML.query("#desktop-sign-out") |> Enum.count() == 1

      assert doc |> LazyHTML.query(~s(#mobile-menu-panel a[href="/sign-out"])) |> Enum.count() ==
               1

      assert doc |> LazyHTML.query(~s(header a[href="/sign-in"])) |> Enum.count() == 0
    end
  end

  describe "burger menu" do
    test "holds the nav links and Sign in for a visitor", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(
               view,
               ~s(header nav[aria-label="Main"] details#mobile-menu > summary[aria-label="Menu"])
             )

      assert has_element?(view, "#mobile-menu summary .hero-bars-3")

      for path <- ["/events", "/talks", "/members", "/propose"] do
        assert has_element?(view, ~s(#mobile-menu-panel a[href="#{path}"]))
      end

      assert has_element?(view, ~s(#mobile-menu-panel a[href="/sign-in"]), "Sign in")
      refute has_element?(view, ~s(#mobile-menu-panel a[href="/co-host/events"]))
      refute has_element?(view, ~s(#mobile-menu-panel a[href="/sign-out"]))
    end

    test "holds the display name and Sign out for a signed-in Member", %{conn: conn} do
      member = ElixirMelbourne.AccountsFixtures.member_fixture()
      {:ok, view, _html} = live(log_in_member(conn, member), ~p"/")

      assert has_element?(view, "#mobile-menu-panel #current-member-mobile", member.display_name)

      assert has_element?(
               view,
               ~s(#mobile-menu-panel a[href="/sign-out"][data-method="delete"]),
               "Sign out"
             )

      refute has_element?(view, ~s(#mobile-menu-panel a[href="/sign-in"]))
      refute has_element?(view, ~s(#mobile-menu-panel a[href="/co-host/events"]))
    end

    test "holds the Co-host link for a Co-host", %{conn: conn} do
      conn =
        log_in_member(conn, ElixirMelbourne.AccountsFixtures.member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s(#mobile-menu-panel a[href="/co-host/events"]), "Co-host")
    end
  end

  describe "Co-host navigation" do
    test "shows the Co-host link to a Co-host", %{conn: conn} do
      conn =
        log_in_member(conn, ElixirMelbourne.AccountsFixtures.member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s(#desktop-nav a[href="/co-host/events"]))
    end

    test "hides the Co-host link from a plain Member", %{conn: conn} do
      conn = log_in_member(conn, ElixirMelbourne.AccountsFixtures.member_fixture())
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, ~s(a[href="/co-host/events"]))
    end

    test "hides the Co-host link from a visitor", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, ~s(a[href="/co-host/events"]))
    end
  end

  defp assert_shell(view) do
    for {label, path} <- [
          {"Events", "/events"},
          {"Talks", "/talks"},
          {"Members", "/members"},
          {"Propose a talk", "/propose"}
        ] do
      assert has_element?(view, ~s(#desktop-nav a[href="#{path}"]), label)
    end

    assert has_element?(view, "#desktop-sign-in")
    assert has_element?(view, ~s(footer a[href="/code-of-conduct"]), "Code of conduct")
    assert has_element?(view, ~s(footer a[href="/calendar"]), "Calendar feed")
  end
end

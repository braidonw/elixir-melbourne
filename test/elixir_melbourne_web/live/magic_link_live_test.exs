defmodule ElixirMelbourneWeb.MagicLinkLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures
  import Phoenix.LiveViewTest

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Repo

  @remember_me_cookie "_elixir_melbourne_web_member_remember_me"

  describe "confirm page" do
    test "shows who the link signs in and a Sign in button", %{conn: conn} do
      member = member_fixture(%{email: "ada@example.com"})
      token = Accounts.generate_magic_link_token(member)

      {:ok, view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")

      assert has_element?(view, "#magic-link-member", "Sign in as ada@example.com")
      assert has_element?(view, ~s(form#magic-link-form[action="/sign-in"][method="post"]))
      assert has_element?(view, "#magic-link-form button", "Sign in")
    end

    test "opening the page does not use the token up", %{conn: conn} do
      member = member_fixture()
      token = Accounts.generate_magic_link_token(member)

      {:ok, _view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")
      {:ok, _view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")

      assert Accounts.get_member_by_magic_link_token(token)
    end

    test "pressing Sign in signs the Member in and confirms their email", %{conn: conn} do
      member = member_fixture(%{display_name: "Ada", confirmed_at: nil})
      token = Accounts.generate_magic_link_token(member)
      {:ok, view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")

      conn = submit_form(form(view, "#magic-link-form"), conn)

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :member_token)
      assert conn.resp_cookies[@remember_me_cookie]
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Signed in as Ada."
      assert Repo.get!(Member, member.id).confirmed_at

      conn = conn |> recycle() |> get(~p"/")
      assert html_response(conn, 200) =~ "Ada"
    end

    test "the link works once", %{conn: conn} do
      member = member_fixture()
      token = Accounts.generate_magic_link_token(member)

      first = post(conn, ~p"/sign-in", %{"token" => token})
      assert redirected_to(first) == ~p"/"

      second = post(build_conn(), ~p"/sign-in", %{"token" => token})
      assert redirected_to(second) == ~p"/sign-in"
      refute get_session(second, :member_token)
    end

    test "an unknown or malformed token shows the expired message", %{conn: conn} do
      for token <- ["oops", Base.url_encode64("short", padding: false)] do
        {:ok, view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")

        assert has_element?(view, "#magic-link-expired", "expired or was already used")
        assert has_element?(view, ~s(#magic-link-expired a[href="/sign-in"]))
        refute has_element?(view, "#magic-link-form")
      end
    end

    test "a missing token shows the expired message", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/sign-in/link")

      assert has_element?(view, "#magic-link-expired")
    end

    test "an expired token shows the expired message", %{conn: conn} do
      member = member_fixture()
      token = Accounts.generate_magic_link_token(member)
      {:ok, hash} = Accounts.MemberToken.magic_link_hash(token)
      offset_member_token(hash, -16, :minute)

      {:ok, view, _html} = live(conn, ~p"/sign-in/link?#{[token: token]}")

      assert has_element?(view, "#magic-link-expired")
    end
  end

  describe "POST /sign-in" do
    test "an invalid token does not sign in", %{conn: conn} do
      conn = post(conn, ~p"/sign-in", %{"token" => "oops"})

      assert redirected_to(conn) == ~p"/sign-in"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "expired or was already used"
      refute get_session(conn, :member_token)
      refute conn.resp_cookies[@remember_me_cookie]
    end

    test "a missing or non-string token does not sign in", %{conn: conn} do
      assert conn |> post(~p"/sign-in", %{}) |> redirected_to() == ~p"/sign-in"

      assert build_conn() |> post(~p"/sign-in", %{"token" => ["a"]}) |> redirected_to() ==
               ~p"/sign-in"
    end
  end
end

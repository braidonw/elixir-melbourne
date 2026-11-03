defmodule ElixirMelbourneWeb.GitHubAuthControllerTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures
  import ExUnit.CaptureLog

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.GitHubMock
  alias ElixirMelbourne.Repo

  @remember_me_cookie "_elixir_melbourne_web_member_remember_me"
  @callback_url "http://localhost:4000/auth/github/callback"

  defp identity(attrs \\ %{}) do
    Map.merge(
      %{
        id: 1001,
        login: "octocat",
        name: "Octo Cat",
        html_url: "https://github.com/octocat",
        emails: [%{email: "octo@example.com", verified: true, primary: true}]
      },
      attrs
    )
  end

  defp with_state(conn, state \\ "good-state") do
    init_test_session(conn, %{github_oauth_state: state})
  end

  defp assert_sign_in_error(conn, message) do
    assert redirected_to(conn) == ~p"/sign-in"
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ message
    refute get_session(conn, :member_token)
  end

  describe "GET /auth/github" do
    test "stores a random state and redirects to GitHub with it", %{conn: conn} do
      conn = get(conn, ~p"/auth/github")

      state = get_session(conn, :github_oauth_state)
      assert byte_size(state) >= 43

      assert %URI{host: "github.com", path: "/login/oauth/authorize", query: query} =
               conn |> redirected_to() |> URI.parse()

      assert URI.decode_query(query) == %{
               "client_id" => "test-client-id",
               "redirect_uri" => @callback_url,
               "scope" => "user:email",
               "state" => state
             }
    end

    test "uses a new state each time", %{conn: conn} do
      first = conn |> get(~p"/auth/github") |> get_session(:github_oauth_state)
      second = conn |> get(~p"/auth/github") |> get_session(:github_oauth_state)

      assert first != second
    end
  end

  describe "GET /auth/github/callback" do
    test "rejects a state that does not match the session", %{conn: conn} do
      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=other-state")

      assert_sign_in_error(conn, "Sign-in failed")
      refute get_session(conn, :github_oauth_state)
    end

    test "rejects a callback with no state in the session", %{conn: conn} do
      conn = conn |> init_test_session(%{}) |> get(~p"/auth/github/callback?code=abc&state=x")

      assert_sign_in_error(conn, "Sign-in failed")
    end

    test "rejects a callback with no state param", %{conn: conn} do
      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc")

      assert_sign_in_error(conn, "Sign-in failed")
      refute get_session(conn, :github_oauth_state)
    end

    test "rejects a callback with no code", %{conn: conn} do
      conn = conn |> with_state() |> get(~p"/auth/github/callback?state=good-state")

      assert_sign_in_error(conn, "Sign-in failed")
    end

    test "handles the user denying access", %{conn: conn} do
      conn =
        conn
        |> with_state()
        |> get(~p"/auth/github/callback?error=access_denied&state=good-state")

      assert_sign_in_error(conn, "cancelled")
      refute get_session(conn, :github_oauth_state)
    end

    test "redirects to sign in when GitHub fails", %{conn: conn} do
      expect(GitHubMock, :fetch_identity, fn "abc", @callback_url -> {:error, :timeout} end)

      log =
        capture_log(fn ->
          conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")
          assert_sign_in_error(conn, "Sign-in failed")
        end)

      assert log =~ "GitHub sign in failed: :timeout"
    end

    test "signs in a Member linked to the GitHub identity and remembers them", %{conn: conn} do
      member = member_fixture(%{github_id: 1001})
      expect(GitHubMock, :fetch_identity, fn "abc", @callback_url -> {:ok, identity()} end)

      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")

      assert redirected_to(conn) == ~p"/"
      assert token = get_session(conn, :member_token)
      assert {signed_in, _} = ElixirMelbourne.Accounts.get_member_by_session_token(token)
      assert signed_in.id == member.id
      assert %{max_age: max_age} = conn.resp_cookies[@remember_me_cookie]
      assert max_age == 14 * 24 * 60 * 60
      refute get_session(conn, :github_oauth_state)
    end

    test "sends a new GitHub identity to the sign up step without creating a Member", %{
      conn: conn
    } do
      expect(GitHubMock, :fetch_identity, fn "abc", @callback_url -> {:ok, identity()} end)

      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")

      assert redirected_to(conn) == ~p"/sign-up/github"

      assert {:ok, %{email: "octo@example.com", github_id: 1001}} =
               ElixirMelbourneWeb.MemberAuth.fetch_github_prefill(get_session(conn))

      refute get_session(conn, :member_token)
      assert Repo.aggregate(Member, :count) == 0
    end

    test "refuses a GitHub account with no verified primary email", %{conn: conn} do
      emails = [%{email: "octo@example.com", verified: false, primary: true}]

      expect(GitHubMock, :fetch_identity, fn _code, _uri -> {:ok, identity(%{emails: emails})} end)

      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")

      assert_sign_in_error(conn, "verified primary email")
      assert Repo.aggregate(Member, :count) == 0
    end

    test "refuses an email that belongs to a Member linked to another GitHub account", %{
      conn: conn
    } do
      member_fixture(%{email: "octo@example.com", github_id: 2002})
      expect(GitHubMock, :fetch_identity, fn _code, _uri -> {:ok, identity()} end)

      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")

      assert_sign_in_error(conn, "another GitHub account")
      assert Repo.aggregate(Member, :count) == 1
    end

    test "refuses an ambiguous email match", %{conn: conn} do
      member_fixture(%{email: "one@example.com"})
      member_fixture(%{email: "two@example.com"})

      emails = [
        %{email: "one@example.com", verified: true, primary: true},
        %{email: "two@example.com", verified: true, primary: false}
      ]

      expect(GitHubMock, :fetch_identity, fn _code, _uri -> {:ok, identity(%{emails: emails})} end)

      conn = conn |> with_state() |> get(~p"/auth/github/callback?code=abc&state=good-state")

      assert_sign_in_error(conn, "more than one Member")
    end
  end

  describe "POST /sign-up/github" do
    defp prefill do
      %{
        github_id: 1001,
        email: "octo@example.com",
        display_name: "Octo Cat",
        github_url: "https://github.com/octocat"
      }
    end

    defp with_prefill(conn, issued_at \\ System.os_time(:second)) do
      init_test_session(conn, %{github_prefill: {issued_at, prefill()}})
    end

    test "creates the Member, signs them in and clears the prefill", %{conn: conn} do
      params = %{
        "member" => %{"display_name" => "Octo", "github_url" => "https://github.com/octo"}
      }

      conn = conn |> with_prefill() |> post(~p"/sign-up/github", params)

      assert redirected_to(conn) == ~p"/"
      assert get_session(conn, :member_token)
      refute get_session(conn, :github_prefill)
      assert %{max_age: _} = conn.resp_cookies[@remember_me_cookie]

      assert %Member{display_name: "Octo", github_id: 1001, email: "octo@example.com"} =
               Repo.get_by!(Member, github_id: 1001)
    end

    test "ignores email and GitHub id in the form params", %{conn: conn} do
      params = %{
        "member" => %{"display_name" => "Octo", "email" => "x@example.com", "github_id" => "5"}
      }

      post(with_prefill(conn), ~p"/sign-up/github", params)

      assert %Member{email: "octo@example.com"} = Repo.get_by!(Member, github_id: 1001)
    end

    test "redirects to sign in when there is no prefill", %{conn: conn} do
      conn =
        conn
        |> init_test_session(%{})
        |> post(~p"/sign-up/github", %{"member" => %{"display_name" => "Octo"}})

      assert_sign_in_error(conn, "expired")
      assert Repo.aggregate(Member, :count) == 0
    end

    test "redirects to sign in when the prefill is older than 15 minutes", %{conn: conn} do
      issued_at = System.os_time(:second) - 16 * 60

      conn =
        conn
        |> with_prefill(issued_at)
        |> post(~p"/sign-up/github", %{"member" => %{"display_name" => "Octo"}})

      assert_sign_in_error(conn, "expired")
      assert Repo.aggregate(Member, :count) == 0
    end

    test "redirects to sign in when the POST has no member params", %{conn: conn} do
      conn = conn |> with_prefill() |> post(~p"/sign-up/github", %{})

      assert_sign_in_error(conn, "Sign-in failed")
      assert Repo.aggregate(Member, :count) == 0
    end

    test "logs and redirects to sign in when the email was taken in the meantime", %{conn: conn} do
      member_fixture(%{email: "octo@example.com", github_id: 2002})

      log =
        capture_log(fn ->
          conn =
            conn
            |> with_prefill()
            |> post(~p"/sign-up/github", %{"member" => %{"display_name" => "Octo"}})

          assert_sign_in_error(conn, "could not create")
          refute get_session(conn, :github_prefill)
        end)

      assert log =~ "GitHub sign up failed:"
      assert log =~ "email"
      assert Repo.aggregate(Member, :count) == 1
    end
  end

  describe "DELETE /sign-out" do
    setup :register_and_log_in_member

    test "signs the Member out", %{conn: conn} do
      token = get_session(conn, :member_token)

      conn = delete(conn, ~p"/sign-out")

      assert redirected_to(conn) == ~p"/"
      refute get_session(conn, :member_token)
      refute ElixirMelbourne.Accounts.get_member_by_session_token(token)
    end
  end
end

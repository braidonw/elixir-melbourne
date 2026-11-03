defmodule ElixirMelbourneWeb.GitHubAuthController do
  use ElixirMelbourneWeb, :controller

  require Logger

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.GitHub
  alias ElixirMelbourneWeb.MemberAuth

  @github_client Application.compile_env!(:elixir_melbourne, :github_client)
  @sign_in_failed "Sign-in failed, please try again."

  def request(conn, _params) do
    state = 32 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

    conn
    |> put_session(:github_oauth_state, state)
    |> redirect(external: GitHub.authorize_url(state, callback_url()))
  end

  def callback(conn, %{"error" => "access_denied"}) do
    conn
    |> delete_session(:github_oauth_state)
    |> sign_in_failed("Sign-in with GitHub was cancelled.")
  end

  def callback(conn, %{"state" => state, "code" => code})
      when is_binary(state) and is_binary(code) do
    expected_state = get_session(conn, :github_oauth_state)
    conn = delete_session(conn, :github_oauth_state)

    if is_binary(expected_state) and Plug.Crypto.secure_compare(state, expected_state) do
      sign_in(conn, code)
    else
      sign_in_failed(conn, @sign_in_failed)
    end
  end

  def callback(conn, _params) do
    conn
    |> delete_session(:github_oauth_state)
    |> sign_in_failed(@sign_in_failed)
  end

  def create(conn, %{"member" => member_params}) do
    case MemberAuth.fetch_github_prefill(get_session(conn)) do
      {:ok, prefill} -> register(conn, prefill, member_params)
      :error -> sign_in_failed(conn, "Your sign up expired. Please sign in with GitHub again.")
    end
  end

  def create(conn, _params), do: sign_in_failed(conn, @sign_in_failed)

  defp sign_in(conn, code) do
    case @github_client.fetch_identity(code, callback_url()) do
      {:ok, identity} ->
        handle_sign_in(conn, Accounts.sign_in_with_github(identity))

      {:error, reason} ->
        Logger.warning("GitHub sign in failed: #{inspect(reason)}")
        sign_in_failed(conn, @sign_in_failed)
    end
  end

  defp handle_sign_in(conn, {:ok, member}) do
    conn
    |> put_flash(:info, "Welcome back, #{member.display_name}.")
    |> MemberAuth.log_in_member(member, %{"remember_me" => "true"})
  end

  defp handle_sign_in(conn, {:sign_up, prefill}) do
    conn
    |> MemberAuth.put_github_prefill(prefill)
    |> redirect(to: ~p"/sign-up/github")
  end

  defp handle_sign_in(conn, {:error, :no_verified_email}) do
    sign_in_failed(
      conn,
      "GitHub has no verified primary email on your account. Verify one on GitHub and try again."
    )
  end

  defp handle_sign_in(conn, {:error, :email_taken}) do
    sign_in_failed(
      conn,
      "That email already belongs to a Member signed in with another GitHub account."
    )
  end

  defp handle_sign_in(conn, {:error, :ambiguous_email}) do
    sign_in_failed(
      conn,
      "Your GitHub emails match more than one Member. Please contact a Co-host."
    )
  end

  defp register(conn, prefill, member_params) do
    conn = delete_session(conn, :github_prefill)

    case Accounts.register_github_member(prefill, member_params) do
      {:ok, member} ->
        conn
        |> put_flash(:info, "Welcome to Elixir Melbourne, #{member.display_name}.")
        |> MemberAuth.log_in_member(member, %{"remember_me" => "true"})

      {:error, %Ecto.Changeset{} = changeset} ->
        Logger.warning("GitHub sign up failed: #{inspect(changeset.errors)}")

        sign_in_failed(
          conn,
          "We could not create your account. Please sign in with GitHub again."
        )
    end
  end

  defp sign_in_failed(conn, message) do
    conn
    |> put_flash(:error, message)
    |> redirect(to: ~p"/sign-in")
  end

  defp callback_url, do: url(~p"/auth/github/callback")
end

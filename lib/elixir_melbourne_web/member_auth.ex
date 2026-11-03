defmodule ElixirMelbourneWeb.MemberAuth do
  use ElixirMelbourneWeb, :verified_routes

  import Plug.Conn
  import Phoenix.Controller

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope

  # Matches the session token validity in Accounts.
  @max_cookie_age_in_days 14
  @remember_me_cookie "_elixir_melbourne_web_member_remember_me"
  @remember_me_options [
    sign: true,
    max_age: @max_cookie_age_in_days * 24 * 60 * 60,
    same_site: "Lax"
  ]

  # Active Members get a fresh session token after this many days.
  @session_reissue_age_in_days 7

  @github_prefill_ttl_seconds 15 * 60

  @doc """
  Logs the member in.

  Redirects to the session's `:member_return_to` path
  or falls back to the home page.
  """
  def log_in_member(conn, member, params \\ %{}) do
    member_return_to = get_session(conn, :member_return_to)

    conn
    |> create_or_extend_session(member, params)
    |> delete_session(:member_return_to)
    |> redirect(to: member_return_to || ~p"/")
  end

  @doc """
  Logs the member out.

  It clears all session data for safety. See renew_session.
  """
  def log_out_member(conn) do
    member_token = get_session(conn, :member_token)
    member_token && Accounts.delete_member_session_token(member_token)

    if live_socket_id = get_session(conn, :live_socket_id) do
      ElixirMelbourneWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session(nil)
    |> delete_resp_cookie(@remember_me_cookie, @remember_me_options)
    |> redirect(to: ~p"/")
  end

  @doc """
  Authenticates the member by looking into the session and remember me token.

  Will reissue the session token if it is older than the configured age.
  """
  def fetch_current_scope_for_member(conn, _opts) do
    case ensure_member_token(conn) do
      {token, token_conn} ->
        case Accounts.get_member_by_session_token(token) do
          {member, token_inserted_at} ->
            token_conn
            |> assign(:current_scope, Scope.for_member(member))
            |> maybe_reissue_member_session_token(member, token_inserted_at)

          nil ->
            assign(conn, :current_scope, nil)
        end

      nil ->
        assign(conn, :current_scope, nil)
    end
  end

  defp ensure_member_token(conn) do
    if token = get_session(conn, :member_token) do
      {token, conn}
    else
      conn = fetch_cookies(conn, signed: [@remember_me_cookie])

      if token = conn.cookies[@remember_me_cookie] do
        {token, conn |> put_token_in_session(token) |> put_session(:member_remember_me, true)}
      else
        nil
      end
    end
  end

  defp maybe_reissue_member_session_token(conn, member, token_inserted_at) do
    token_age = DateTime.diff(DateTime.utc_now(:second), token_inserted_at, :day)

    if token_age >= @session_reissue_age_in_days do
      create_or_extend_session(conn, member, %{})
    else
      conn
    end
  end

  defp create_or_extend_session(conn, member, params) do
    token = Accounts.generate_member_session_token(member)
    remember_me = get_session(conn, :member_remember_me)

    conn
    |> renew_session(member)
    |> put_token_in_session(token)
    |> maybe_write_remember_me_cookie(token, params, remember_me)
  end

  # Keep the session when the Member is already signed in so open tabs keep working.
  defp renew_session(conn, member) when conn.assigns.current_scope.member.id == member.id do
    conn
  end

  # Clearing the session on sign in prevents session fixation.
  defp renew_session(conn, _member) do
    delete_csrf_token()

    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp maybe_write_remember_me_cookie(conn, token, %{"remember_me" => "true"}, _),
    do: write_remember_me_cookie(conn, token)

  defp maybe_write_remember_me_cookie(conn, token, _params, true),
    do: write_remember_me_cookie(conn, token)

  defp maybe_write_remember_me_cookie(conn, _token, _params, _), do: conn

  defp write_remember_me_cookie(conn, token) do
    conn
    |> put_session(:member_remember_me, true)
    |> put_resp_cookie(@remember_me_cookie, token, @remember_me_options)
  end

  defp put_token_in_session(conn, token) do
    conn
    |> put_session(:member_token, token)
    |> put_session(:live_socket_id, member_session_topic(token))
  end

  defp member_session_topic(token), do: "members_sessions:#{Base.url_encode64(token)}"

  @doc """
  Disconnects every open LiveView on the given session tokens so each remounts.
  """
  def disconnect_sessions(tokens) do
    for token <- tokens do
      ElixirMelbourneWeb.Endpoint.broadcast(member_session_topic(token), "disconnect", %{})
    end

    :ok
  end

  @doc """
  LiveView `on_mount` hooks. `:mount_current_scope` assigns the current scope, and
  `:redirect_if_authenticated` sends a signed-in Member home. `:require_authenticated` also redirects to the sign in page when nobody is signed in.
  `:require_co_host` runs after it and sends a signed-in Member who is not a Co-host home.
  """
  def on_mount(:mount_current_scope, _params, session, socket) do
    {:cont, mount_current_scope(socket, session)}
  end

  def on_mount(:redirect_if_authenticated, _params, _session, socket) do
    if socket.assigns.current_scope do
      {:halt, Phoenix.LiveView.redirect(socket, to: ~p"/")}
    else
      {:cont, socket}
    end
  end

  def on_mount(:require_authenticated, _params, session, socket) do
    socket = mount_current_scope(socket, session)

    if socket.assigns.current_scope && socket.assigns.current_scope.member do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, "You must sign in to access this page.")
        |> Phoenix.LiveView.redirect(to: ~p"/sign-in")

      {:halt, socket}
    end
  end

  def on_mount(:require_co_host, _params, _session, socket) do
    if Scope.co_host?(socket.assigns.current_scope) do
      {:cont, socket}
    else
      socket =
        socket
        |> Phoenix.LiveView.put_flash(:error, "Only Co-hosts can open that page.")
        |> Phoenix.LiveView.redirect(to: ~p"/")

      {:halt, socket}
    end
  end

  @doc """
  Flashes the Co-host refusal and sends the LiveView home.
  """
  def refuse_not_co_host(socket) do
    socket
    |> Phoenix.LiveView.put_flash(:error, "Only Co-hosts can open that page.")
    |> Phoenix.LiveView.push_navigate(to: ~p"/")
  end

  defp mount_current_scope(socket, session) do
    Phoenix.Component.assign_new(socket, :current_scope, fn ->
      current_scope(session["member_token"])
    end)
  end

  defp current_scope(nil), do: nil

  defp current_scope(member_token) do
    case Accounts.get_member_by_session_token(member_token) do
      {member, _token_inserted_at} -> Scope.for_member(member)
      nil -> nil
    end
  end

  @doc """
  Keeps a GitHub sign-up prefill in the session until the Member finishes signing up.
  """
  def put_github_prefill(conn, prefill) do
    put_session(conn, :github_prefill, {System.os_time(:second), prefill})
  end

  @doc """
  Fetches the GitHub sign-up prefill from a session map unless it is missing or expired.
  """
  def fetch_github_prefill(%{"github_prefill" => {issued_at, prefill}}) do
    if System.os_time(:second) - issued_at <= @github_prefill_ttl_seconds do
      {:ok, prefill}
    else
      :error
    end
  end

  def fetch_github_prefill(_session), do: :error

  @doc """
  Plug for routes that require the member to be authenticated.
  """
  def require_authenticated_member(conn, _opts) do
    if conn.assigns.current_scope && conn.assigns.current_scope.member do
      conn
    else
      conn
      |> put_flash(:error, "You must sign in to access this page.")
      |> maybe_store_return_to()
      |> redirect(to: ~p"/sign-in")
      |> halt()
    end
  end

  defp maybe_store_return_to(%{method: "GET"} = conn) do
    put_session(conn, :member_return_to, current_path(conn))
  end

  defp maybe_store_return_to(conn), do: conn
end

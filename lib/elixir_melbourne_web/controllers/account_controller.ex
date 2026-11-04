defmodule ElixirMelbourneWeb.AccountController do
  use ElixirMelbourneWeb, :controller

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourneWeb.MemberAuth

  def delete(conn, _params) do
    conn = put_flash(conn, :info, "You have left Elixir Melbourne.")

    case Accounts.leave(conn.assigns.current_scope) do
      {:ok, session_tokens} ->
        MemberAuth.disconnect_sessions(session_tokens)
        MemberAuth.log_out_member(conn)

      {:error, :already_left} ->
        MemberAuth.log_out_member(conn)
    end
  end
end

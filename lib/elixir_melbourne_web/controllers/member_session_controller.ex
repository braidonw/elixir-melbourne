defmodule ElixirMelbourneWeb.MemberSessionController do
  use ElixirMelbourneWeb, :controller

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourneWeb.MemberAuth

  @invalid_link "That sign-in link has expired or was already used."

  def create(conn, %{"token" => token}) do
    case Accounts.sign_in_with_magic_link(token) do
      {:ok, member} ->
        conn
        |> put_flash(:info, "Welcome back, #{member.display_name}.")
        |> MemberAuth.log_in_member(member, %{"remember_me" => "true"})

      :error ->
        conn
        |> put_flash(:error, @invalid_link)
        |> redirect(to: ~p"/sign-in")
    end
  end

  def create(conn, _params) do
    conn
    |> put_flash(:error, @invalid_link)
    |> redirect(to: ~p"/sign-in")
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Signed out.")
    |> MemberAuth.log_out_member()
  end
end

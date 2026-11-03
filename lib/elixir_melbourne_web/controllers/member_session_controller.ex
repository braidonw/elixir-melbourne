defmodule ElixirMelbourneWeb.MemberSessionController do
  use ElixirMelbourneWeb, :controller

  alias ElixirMelbourneWeb.MemberAuth

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Signed out.")
    |> MemberAuth.log_out_member()
  end
end

defmodule ElixirMelbourneWeb.UnsubscribeControllerTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures

  alias ElixirMelbourne.Accounts

  test "a one-click POST without a CSRF token switches the email off", %{conn: conn} do
    member = member_fixture()
    token = Accounts.unsubscribe_token(member, :announcements)

    conn = post(conn, ~p"/unsubscribe?#{[token: token]}", %{"List-Unsubscribe" => "One-Click"})

    assert response(conn, 200) == ""
    assert %{announcements: false, reminders: true} = Accounts.get_member!(member.id)
  end

  test "an invalid or missing token still answers 200", %{conn: conn} do
    assert conn |> post(~p"/unsubscribe?token=nonsense") |> response(200) == ""
    assert conn |> post(~p"/unsubscribe") |> response(200) == ""
    assert conn |> post(~p"/unsubscribe?token[]=a") |> response(200) == ""
  end
end

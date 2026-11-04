defmodule ElixirMelbourneWeb.UnsubscribeLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures
  import Phoenix.LiveViewTest

  alias ElixirMelbourne.Accounts

  test "a request without JavaScript changes nothing", %{conn: conn} do
    member = member_fixture()
    token = Accounts.unsubscribe_token(member, :announcements)

    html = conn |> get(~p"/unsubscribe?#{[token: token]}") |> html_response(200)

    assert html =~ "Unsubscribing..."
    assert Accounts.get_member!(member.id).announcements
  end

  test "a connected browser switches off that one email for that one Member, signed out", %{
    conn: conn
  } do
    member = member_fixture()
    other = member_fixture()
    token = Accounts.unsubscribe_token(member, :announcements)

    {:ok, view, _html} = live(conn, ~p"/unsubscribe?#{[token: token]}")

    assert has_element?(view, "#unsubscribe-done", "You will no longer get Announcements.")
    assert has_element?(view, ~s(#unsubscribe-preferences-link[href="/profile"]))
    assert %{announcements: false, reminders: true} = Accounts.get_member!(member.id)
    assert %{announcements: true, reminders: true} = Accounts.get_member!(other.id)
  end

  test "a Reminders link switches off Reminders only", %{conn: conn} do
    member = member_fixture()
    token = Accounts.unsubscribe_token(member, :reminders)

    {:ok, view, _html} = live(conn, ~p"/unsubscribe?#{[token: token]}")

    assert has_element?(view, "#unsubscribe-done", "You will no longer get Reminders.")
    assert %{announcements: true, reminders: false} = Accounts.get_member!(member.id)
  end

  test "an invalid or missing token shows the error page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/unsubscribe?token=nonsense")
    assert has_element?(view, "#unsubscribe-invalid", "That link is not valid.")

    {:ok, view, _html} = live(conn, ~p"/unsubscribe")
    assert has_element?(view, "#unsubscribe-invalid")
  end
end

defmodule ElixirMelbourneWeb.AccountControllerTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Repo

  @remember_me_cookie "_elixir_melbourne_web_member_remember_me"

  test "sends a visitor to sign in and leaves nothing changed", %{conn: conn} do
    member = member_fixture()

    conn = delete(conn, ~p"/account")

    assert redirected_to(conn) == ~p"/sign-in"
    assert Repo.get!(Member, member.id).left_at == nil
  end

  describe "signed in" do
    setup :register_and_log_in_member

    test "leaves, signs out and shows the flash", %{conn: conn, member: member} do
      token = get_session(conn, :member_token)
      other_token = Accounts.generate_member_session_token(member)
      topic = "members_sessions:" <> Base.url_encode64(other_token)
      ElixirMelbourneWeb.Endpoint.subscribe(topic)

      conn = delete(conn, ~p"/account")

      assert redirected_to(conn) == ~p"/"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) == "You have left Elixir Melbourne."
      refute get_session(conn, :member_token)
      assert %{max_age: 0} = conn.resp_cookies[@remember_me_cookie]
      assert %Member{left_at: %DateTime{}} = Repo.get!(Member, member.id)
      refute Accounts.get_member_by_session_token(token)
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect", topic: ^topic}
    end

    test "the Talk page still credits the old name", %{conn: conn} do
      member = member_fixture(%{display_name: "Ada Lovelace"})
      conn = log_in_member(conn, member)

      talk =
        talk_fixture(event_fixture(%{state: :published}), %{
          speakers: [%Speaker{member_id: member.id}]
        })

      delete(conn, ~p"/account")

      {:ok, view, _html} = live(build_conn(), ~p"/talks/#{talk.id}")
      assert has_element?(view, "#talk-speakers", "Ada Lovelace")
      refute has_element?(view, "#talk-speakers", "Former Member")
    end
  end
end

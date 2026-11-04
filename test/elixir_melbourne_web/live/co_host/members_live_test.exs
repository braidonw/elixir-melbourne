defmodule ElixirMelbourneWeb.CoHost.MembersLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Repo

  defp co_host_conn(conn) do
    co_host = member_fixture(%{co_host: true})
    %{conn: log_in_member(conn, co_host), co_host: co_host}
  end

  describe "access" do
    setup do
      %{target: member_fixture()}
    end

    test "sends a visitor to sign in", %{conn: conn, target: target} do
      for path <- [~p"/co-host/members", ~p"/co-host/members/#{target.id}"] do
        assert {:error, {:redirect, %{to: "/sign-in", flash: flash}}} = live(conn, path)
        assert flash["error"] == "You must sign in to access this page."
      end
    end

    test "sends a signed-in non-Co-host home", %{conn: conn, target: target} do
      conn = log_in_member(conn, member_fixture())

      for path <- [~p"/co-host/members", ~p"/co-host/members/#{target.id}"] do
        assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, path)
        assert flash["error"] == "Only Co-hosts can open that page."
      end
    end
  end

  describe "index" do
    setup %{conn: conn}, do: co_host_conn(conn)

    test "lists Members by name with a badge for Co-hosts", %{conn: conn, co_host: co_host} do
      plain = member_fixture(%{display_name: "Aaron Plain"})

      {:ok, view, _html} = live(conn, ~p"/co-host/members")

      assert has_element?(view, "h1", "Members")

      assert has_element?(
               view,
               ~s(#members a[href="/co-host/members/#{plain.id}"]),
               "Aaron Plain"
             )

      assert has_element?(view, "#members td", plain.email)
      assert has_element?(view, "#members td", co_host.email)
      assert has_element?(view, "#co-host-badge-#{co_host.id}", "Co-host")
      refute has_element?(view, "#co-host-badge-#{plain.id}")
    end
  end

  describe "show" do
    setup %{conn: conn}, do: co_host_conn(conn)

    test "shows the Member's details", %{conn: conn} do
      member =
        member_fixture(%{display_name: "Dana", github_url: "https://github.com/dana"})

      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{member.id}")

      assert has_element?(view, "#member-name", "Dana")
      assert has_element?(view, "#member-email", member.email)
      assert has_element?(view, ~s(#member-github[href="https://github.com/dana"]))
      refute has_element?(view, "#co-host-badge")
    end

    test "grants the flag and updates the badge", %{conn: conn} do
      member = member_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{member.id}")

      refute has_element?(view, "#revoke-co-host")
      view |> element("#grant-co-host", "Make Co-host") |> render_click()

      assert has_element?(view, "#co-host-badge", "Co-host")
      assert has_element?(view, "#revoke-co-host", "Remove Co-host")
      refute has_element?(view, "#grant-co-host")
      assert Repo.get!(Member, member.id).co_host
    end

    test "refuses to make a Member who has left a Co-host", %{conn: conn} do
      member = member_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{member.id}")
      {:ok, _} = Accounts.leave(Scope.for_member(member))

      view |> element("#grant-co-host") |> render_click()

      assert has_element?(view, "#flash-error", "That Member has left.")
      refute Repo.get!(Member, member.id).co_host
    end

    test "revokes another Co-host's flag and disconnects their sessions", %{conn: conn} do
      member = member_fixture(%{co_host: true})
      token = Accounts.generate_member_session_token(member)
      ElixirMelbourneWeb.Endpoint.subscribe("members_sessions:#{Base.url_encode64(token)}")

      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{member.id}")

      assert has_element?(view, "#revoke-co-host[data-confirm]")
      view |> element("#revoke-co-host") |> render_click()

      refute has_element?(view, "#co-host-badge")
      assert has_element?(view, "#grant-co-host", "Make Co-host")
      refute Repo.get!(Member, member.id).co_host
      assert Accounts.get_member_by_session_token(token)

      topic = "members_sessions:#{Base.url_encode64(token)}"
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect", topic: ^topic}
    end

    test "self-revoke clears the flag and disconnects the actor's sessions", %{
      conn: conn,
      co_host: co_host
    } do
      token = Plug.Conn.get_session(conn, :member_token)
      topic = "members_sessions:#{Base.url_encode64(token)}"
      ElixirMelbourneWeb.Endpoint.subscribe(topic)

      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{co_host.id}")
      view |> element("#revoke-co-host") |> render_click()

      refute Repo.get!(Member, co_host.id).co_host
      assert_receive %Phoenix.Socket.Broadcast{event: "disconnect", topic: ^topic}
    end

    test "a revoked Co-host with a stale page is refused", %{conn: conn, co_host: co_host} do
      target = member_fixture()
      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{target.id}")

      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      view |> element("#grant-co-host") |> render_click()

      {path, flash} = assert_redirect(view)
      assert path == "/"
      assert flash["error"] == "Only Co-hosts can open that page."
      refute Repo.get!(Member, target.id).co_host
    end

    test "a revoked Co-host with a stale revoke page is refused", %{conn: conn, co_host: co_host} do
      target = member_fixture(%{co_host: true})
      {:ok, view, _html} = live(conn, ~p"/co-host/members/#{target.id}")

      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      view |> element("#revoke-co-host") |> render_click()

      {path, flash} = assert_redirect(view)
      assert path == "/"
      assert flash["error"] == "Only Co-hosts can open that page."
      assert Repo.get!(Member, target.id).co_host
    end

    test "a revoked Co-host can no longer open the pages", %{conn: conn, co_host: co_host} do
      other = member_fixture(%{co_host: true})
      assert {:ok, _} = Accounts.revoke_co_host(Scope.for_member(other), co_host)

      assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, ~p"/co-host/members")
      assert flash["error"] == "Only Co-hosts can open that page."
    end
  end
end

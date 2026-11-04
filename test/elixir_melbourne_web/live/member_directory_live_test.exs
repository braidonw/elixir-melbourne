defmodule ElixirMelbourneWeb.MemberDirectoryLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures

  test "sends a visitor to sign in and back to the Directory afterwards", %{conn: conn} do
    conn = get(conn, ~p"/members")

    assert redirected_to(conn) == ~p"/sign-in"
    assert get_session(conn, :member_return_to) == "/members"
  end

  describe "signed in" do
    setup :register_and_log_in_member

    test "lists Visible Members and not a hidden one", %{conn: conn} do
      visible = member_fixture(%{visible: true, role: "Engineer", company: "Acme", hiring: true})
      hidden = member_fixture(%{visible: false})
      {:ok, view, _html} = live(conn, ~p"/members")

      assert has_element?(view, "#directory-member-#{visible.id}", visible.display_name)
      assert has_element?(view, "#directory-member-#{visible.id}", "Engineer at Acme")
      assert has_element?(view, "#directory-member-#{visible.id}", "Hiring")
      assert has_element?(view, "#directory-count", "1 Member")
      refute has_element?(view, "#directory-member-#{hidden.id}")
    end

    test "shows an empty state when no one is visible", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/members")

      assert has_element?(view, "#directory-empty", "No Members to show yet.")
      assert has_element?(view, "#directory-count", "0 Members")
    end

    test "renders only the links that are set", %{conn: conn} do
      member =
        member_fixture(%{
          visible: true,
          github_url: "https://github.com/ada",
          website_url: "https://ada.example.com"
        })

      {:ok, view, _html} = live(conn, ~p"/members")
      card = "#directory-member-#{member.id}"

      assert has_element?(
               view,
               ~s(#{card} a[href="https://github.com/ada"][rel="noopener noreferrer"])
             )

      assert has_element?(view, ~s(#{card} a[href="https://ada.example.com"]), "Website")
      refute has_element?(view, "#{card} a", "LinkedIn")
      refute has_element?(view, "#{card} a", "Bluesky or Mastodon")
    end

    test "a Status filter patches the URL and narrows the list", %{conn: conn} do
      hiring = member_fixture(%{visible: true, hiring: true})
      other = member_fixture(%{visible: true, open_to_speaking: true})
      {:ok, view, _html} = live(conn, ~p"/members")

      assert has_element?(view, "#directory-member-#{other.id}")
      assert has_element?(view, "#status-filter-all[aria-current]")

      view |> element("#status-filter-hiring") |> render_click()

      assert_patch(view, ~p"/members?status=hiring")
      assert has_element?(view, "#directory-member-#{hiring.id}")
      refute has_element?(view, "#directory-member-#{other.id}")
      assert has_element?(view, "#status-filter-hiring[aria-current]")
      refute has_element?(view, "#status-filter-all[aria-current]")
    end

    test "says so when no Member has the filtered Status", %{conn: conn} do
      member_fixture(%{visible: true})
      {:ok, view, _html} = live(conn, ~p"/members?status=happy_to_mentor")

      assert has_element?(view, "#directory-empty", "No Members with that Status yet.")
    end

    test "an unknown status shows everyone", %{conn: conn} do
      member = member_fixture(%{visible: true})
      {:ok, view, _html} = live(conn, ~p"/members?status=bogus")

      assert has_element?(view, "#directory-member-#{member.id}")
      assert has_element?(view, "#status-filter-all[aria-current]")
    end
  end
end

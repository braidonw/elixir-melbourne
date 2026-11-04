defmodule ElixirMelbourneWeb.ProfileLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope

  test "sends a visitor to sign in and back to the profile afterwards", %{conn: conn} do
    conn = get(conn, ~p"/profile")

    assert redirected_to(conn) == ~p"/sign-in"
    assert get_session(conn, :member_return_to) == "/profile"
  end

  describe "signed in" do
    setup :register_and_log_in_member

    test "edits fields and Statuses and updates the header name", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> form("#profile-form",
        member: %{
          display_name: "Ada Lovelace",
          role: "Engineer",
          company: "Analytical Engines",
          website_url: "https://ada.example.com",
          hiring: "true",
          open_to_speaking: "true"
        }
      )
      |> render_submit()

      assert has_element?(view, "#flash-info", "Profile saved.")
      assert has_element?(view, "header #current-member", "Ada Lovelace")

      saved = Accounts.get_member!(member.id)
      assert saved.role == "Engineer"
      assert saved.company == "Analytical Engines"
      assert saved.website_url == "https://ada.example.com"
      assert Accounts.Member.status_labels(saved) == ["Hiring", "Open to speaking"]
      refute saved.visible
    end

    test "flips visibility on", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "label", "Show my profile to other Members")
      assert has_element?(view, "#profile-form input.toggle")

      view |> form("#profile-form", member: %{visible: "true"}) |> render_submit()

      assert Accounts.get_member!(member.id).visible
    end

    test "shows validation errors and keeps the saved profile", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> form("#profile-form", member: %{display_name: "", linkedin_url: "http://x.example"})
      |> render_submit()

      assert has_element?(view, "#profile-form", "can't be blank")
      assert has_element?(view, "#profile-form", "must be a https:// link")
      assert Accounts.get_member!(member.id).display_name == member.display_name
    end

    test "switches Announcements and Reminders off and on separately", %{
      conn: conn,
      member: member
    } do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#email-preferences label", "Announcements of new Events")

      assert has_element?(
               view,
               "#email-preferences label",
               "Reminders the day before an Event I've RSVPed Going or Maybe to"
             )

      assert has_element?(view, "#save-email-preferences")

      view
      |> form("#email-preferences", email_preferences: %{announcements: "false"})
      |> render_submit()

      assert has_element?(view, "#flash-info", "Email preferences saved.")
      assert %{announcements: false, reminders: true} = Accounts.get_member!(member.id)

      view
      |> form("#email-preferences",
        email_preferences: %{announcements: "true", reminders: "false"}
      )
      |> render_submit()

      assert %{announcements: true, reminders: false} = Accounts.get_member!(member.id)
    end

    test "an invalid preference value re-renders the form and saves nothing", %{
      conn: conn,
      member: member
    } do
      {:ok, view, _html} = live(conn, ~p"/profile")

      html =
        render_submit(view, "save_preferences", %{"email_preferences" => %{"reminders" => "nope"}})

      assert html =~ "is invalid"
      refute has_element?(view, "#flash-info")
      assert %{announcements: true, reminders: true} = Accounts.get_member!(member.id)
    end

    test "saving email preferences leaves the profile alone", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view
      |> form("#email-preferences", email_preferences: %{reminders: "false"})
      |> render_submit()

      saved = Accounts.get_member!(member.id)
      assert saved.display_name == member.display_name
      refute saved.visible
    end

    test "saving the profile leaves the email preferences alone", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      view |> form("#profile-form", member: %{role: "Engineer"}) |> render_submit()

      assert %{announcements: true, reminders: true, role: "Engineer"} =
               Accounts.get_member!(member.id)
    end

    test "the header links to the profile", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, ~s(header a#current-member[href="/profile"]))

      assert has_element?(
               view,
               ~s(#mobile-menu-panel a#mobile-profile[href="/profile"]),
               "Profile"
             )
    end

    test "shows the leave section", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/profile")

      assert has_element?(view, "#leave-section h2", "Leave Elixir Melbourne")
      assert has_element?(view, ~s(#leave-form[action="/account"] #leave-site[data-confirm]))
    end

    test "a profile save after leaving redirects home and writes nothing", %{
      conn: conn,
      member: member
    } do
      {:ok, view, _html} = live(conn, ~p"/profile")
      {:ok, _} = Accounts.leave(Scope.for_member(member))

      view
      |> form("#profile-form", member: %{display_name: "Ada", visible: "true"})
      |> render_submit()

      assert_redirect(view, ~p"/")
      assert %{display_name: "Former Member", visible: false} = Accounts.get_member!(member.id)
    end

    test "an email preferences save after leaving redirects home", %{conn: conn, member: member} do
      {:ok, view, _html} = live(conn, ~p"/profile")
      {:ok, _} = Accounts.leave(Scope.for_member(member))

      view
      |> form("#email-preferences", email_preferences: %{announcements: "true"})
      |> render_submit()

      assert_redirect(view, ~p"/")
      assert %{announcements: false} = Accounts.get_member!(member.id)
    end
  end
end

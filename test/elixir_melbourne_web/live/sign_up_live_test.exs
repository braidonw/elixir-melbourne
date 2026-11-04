defmodule ElixirMelbourneWeb.SignUpLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures
  import Phoenix.LiveViewTest

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.SignInEmailWorker
  alias ElixirMelbourne.Repo

  test "shows the email and display name fields, the notification note and no password", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/sign-up")

    assert has_element?(view, "h1", "Sign up")
    assert has_element?(view, ~s(#sign-up-form input[name="member[email]"]))
    assert has_element?(view, ~s(#sign-up-form input[name="member[display_name]"]))
    refute has_element?(view, ~s(input[type="password"]))

    assert has_element?(
             view,
             "p",
             "Announcements of new Events and a Reminder the day before are on. You can switch them off at any time."
           )
  end

  test "validates on change", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/sign-up")

    html =
      view
      |> form("#sign-up-form", member: %{email: "nope", display_name: ""})
      |> render_change()

    assert html =~ "must be an email address"
    assert html =~ "can&#39;t be blank"
  end

  test "signs up a new visitor and tells them to check their email", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/sign-up")

    html =
      view
      |> form("#sign-up-form", member: %{email: "new@example.com", display_name: "Newbie"})
      |> render_submit()

    assert html =~ "Check your email"
    assert %Member{confirmed_at: nil} = Repo.get_by!(Member, email: "new@example.com")
    assert [_job] = all_enqueued(worker: SignInEmailWorker)
  end

  test "shows the same message for an email that already belongs to a Member", %{conn: conn} do
    member = member_fixture()
    {:ok, view, _html} = live(conn, ~p"/sign-up")

    html =
      view
      |> form("#sign-up-form", member: %{email: member.email, display_name: "Someone"})
      |> render_submit()

    assert html =~ "Check your email"
    refute html =~ "already been taken"
    assert Repo.aggregate(Member, :count) == 1
    assert [job] = all_enqueued(worker: SignInEmailWorker)
    assert job.args == %{"member_id" => member.id}
  end

  test "sends a signed-in Member home", %{conn: conn} do
    conn = log_in_member(conn, member_fixture())

    assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/sign-up")
  end
end

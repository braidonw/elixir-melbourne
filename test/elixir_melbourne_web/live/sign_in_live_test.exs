defmodule ElixirMelbourneWeb.SignInLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import ElixirMelbourne.AccountsFixtures
  import Phoenix.LiveViewTest

  alias ElixirMelbourne.Accounts.SignInEmailWorker

  @sent "If that address belongs to a Member, a sign-in link is on its way."

  test "shows the GitHub button and the email form with no password field", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/sign-in")

    assert has_element?(view, "h1", "Sign in")

    assert has_element?(
             view,
             ~s(a#github-sign-in.btn.btn-primary[href="/auth/github"]),
             "Sign in with GitHub"
           )

    assert has_element?(view, ~s(#sign-in-form input[name="sign_in[email]"]))
    refute has_element?(view, ~s(input[type="password"]))
    assert has_element?(view, ~s(a[href="/sign-up"]), "Sign up")
  end

  test "shows the same message and enqueues a job for a known email", %{conn: conn} do
    member = member_fixture()
    {:ok, view, _html} = live(conn, ~p"/sign-in")

    html = view |> form("#sign-in-form", sign_in: %{email: member.email}) |> render_submit()

    assert html =~ @sent
    assert [job] = all_enqueued(worker: SignInEmailWorker)
    assert job.args == %{"member_id" => member.id}
  end

  test "shows the same message and enqueues nothing for an unknown email", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/sign-in")

    html =
      view |> form("#sign-in-form", sign_in: %{email: "nobody@example.com"}) |> render_submit()

    assert html =~ @sent
    assert all_enqueued(worker: SignInEmailWorker) == []
  end

  test "sends a signed-in Member home", %{conn: conn} do
    conn = log_in_member(conn, member_fixture())

    assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/sign-in")
  end
end

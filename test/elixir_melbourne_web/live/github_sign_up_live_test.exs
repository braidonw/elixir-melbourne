defmodule ElixirMelbourneWeb.GitHubSignUpLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest

  @prefill %{
    github_id: 1001,
    email: "octo@example.com",
    display_name: "Octo Cat",
    github_url: "https://github.com/octocat"
  }

  defp with_prefill(conn, issued_at \\ System.os_time(:second)) do
    init_test_session(conn, %{github_prefill: {issued_at, @prefill}})
  end

  test "shows the prefilled form and the notification note", %{conn: conn} do
    {:ok, view, _html} = conn |> with_prefill() |> live(~p"/sign-up/github")

    assert has_element?(
             view,
             ~s(#github-sign-up-form input[name="member[display_name]"][value="Octo Cat"])
           )

    assert has_element?(
             view,
             ~s(#github-sign-up-form input[name="member[github_url]"][value="https://github.com/octocat"])
           )

    assert has_element?(
             view,
             "p",
             "Announcements and Reminders are on. You can switch them off later."
           )
  end

  test "validates on change", %{conn: conn} do
    {:ok, view, _html} = conn |> with_prefill() |> live(~p"/sign-up/github")

    html =
      view
      |> form("#github-sign-up-form",
        member: %{display_name: "", github_url: "javascript:alert(1)"}
      )
      |> render_change()

    assert html =~ "can&#39;t be blank"
    assert html =~ "must be a https://github.com link"
  end

  test "does not submit while the form is invalid", %{conn: conn} do
    {:ok, view, _html} = conn |> with_prefill() |> live(~p"/sign-up/github")

    html =
      view
      |> form("#github-sign-up-form", member: %{display_name: ""})
      |> render_submit()

    assert html =~ "can&#39;t be blank"
    refute html =~ "phx-trigger-action"
  end

  test "posts the form and signs the new Member in when it is valid", %{conn: conn} do
    conn = with_prefill(conn)
    {:ok, view, _html} = live(conn, ~p"/sign-up/github")

    form = form(view, "#github-sign-up-form", member: %{display_name: "Octo"})
    render_submit(form)
    conn = follow_trigger_action(form, conn)

    assert redirected_to(conn) == ~p"/"
    assert get_session(conn, :member_token)

    assert %{display_name: "Octo"} =
             ElixirMelbourne.Repo.get_by!(ElixirMelbourne.Accounts.Member, github_id: 1001)
  end

  test "redirects to sign in without a prefill", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/sign-in"}}} = live(conn, ~p"/sign-up/github")
  end

  test "redirects to sign in when the prefill has expired", %{conn: conn} do
    conn = with_prefill(conn, System.os_time(:second) - 16 * 60)

    assert {:error, {:live_redirect, %{to: "/sign-in"}}} = live(conn, ~p"/sign-up/github")
  end
end

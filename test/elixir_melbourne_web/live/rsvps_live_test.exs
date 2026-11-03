defmodule ElixirMelbourneWeb.RsvpsLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Ecto.Query
  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourne.Repo

  defp start_in_the_past(event) do
    past = DateTime.add(DateTime.utc_now(:second), -1, :hour)
    Repo.update_all(from(e in Event, where: e.id == ^event.id), set: [starts_at: past])
  end

  for {name, path} <- [home: "/", event: "/events/:id"] do
    describe "#{name} RSVP panel" do
      setup do
        event = event_fixture(%{state: :published})
        %{event: event, path: String.replace(unquote(path), ":id", to_string(event.id))}
      end

      test "a Member changes their answer and the totals follow", ctx do
        %{conn: conn, event: event, path: path} = ctx
        member = member_fixture()
        rsvp_fixture(event, member_fixture(), :going)
        {:ok, view, _html} = live(log_in_member(conn, member), path)

        assert has_element?(view, "#rsvp-totals", "1 going, 0 maybe")
        refute has_element?(view, ~s(#rsvp-going[aria-pressed="true"]))

        view |> element("#rsvp-going") |> render_click()
        assert has_element?(view, ~s(#rsvp-going[aria-pressed="true"]))
        assert has_element?(view, ~s(#rsvp-maybe[aria-pressed="false"]))
        assert has_element?(view, "#rsvp-totals", "2 going, 0 maybe")

        view |> element("#rsvp-maybe") |> render_click()
        assert has_element?(view, ~s(#rsvp-maybe[aria-pressed="true"]))
        assert has_element?(view, ~s(#rsvp-going[aria-pressed="false"]))
        assert has_element?(view, "#rsvp-totals", "1 going, 1 maybe")

        view |> element("#rsvp-not-going") |> render_click()
        assert has_element?(view, ~s(#rsvp-not-going[aria-pressed="true"]))
        assert has_element?(view, "#rsvp-totals", "1 going, 0 maybe")
        assert Events.get_rsvp_state(Scope.for_member(member), event) == :not_going
      end

      test "a Member sees their saved answer on load", ctx do
        %{conn: conn, event: event, path: path} = ctx
        member = member_fixture()
        rsvp_fixture(event, member, :maybe)

        {:ok, view, _html} = live(log_in_member(conn, member), path)

        assert has_element?(view, ~s(#rsvp-maybe[aria-pressed="true"]))
      end

      test "an Event that has started shows the closed panel with the fixed answer", ctx do
        %{conn: conn, event: event, path: path} = ctx
        member = member_fixture()
        rsvp_fixture(event, member, :going)
        start_in_the_past(event)

        {:ok, view, _html} = live(log_in_member(conn, member), path)

        assert has_element?(view, "#rsvp-closed", "RSVPs are not open")
        assert has_element?(view, "#rsvp-answer", "Going")
        assert has_element?(view, "#rsvp-totals", "1 going, 0 maybe")
        refute has_element?(view, "#rsvp-going")
      end

      test "the panel closes when the Event starts", ctx do
        %{conn: conn, event: event, path: path} = ctx
        {:ok, view, _html} = live(log_in_member(conn, member_fixture()), path)
        assert has_element?(view, "#rsvp-going")

        start_in_the_past(event)
        send(view.pid, :check_rsvps_open)

        assert has_element?(view, "#rsvp-closed")
        refute has_element?(view, "#rsvp-going")
      end

      test "a visitor sees the totals and a sign-in prompt, no buttons", ctx do
        %{conn: conn, event: event, path: path} = ctx
        rsvp_fixture(event, member_fixture(), :maybe)

        {:ok, view, _html} = live(conn, path)

        assert has_element?(view, "#rsvp-totals", "0 going, 1 maybe")
        assert has_element?(view, ~s(#rsvp-sign-in[href="/sign-in"]), "Sign in to RSVP")
        refute has_element?(view, "#rsvp-going")
        refute has_element?(view, "#rsvp-closed")
      end

      test "a visitor on a started Event sees the closed panel, not the sign-in prompt", ctx do
        %{conn: conn, event: event, path: path} = ctx
        start_in_the_past(event)

        {:ok, view, _html} = live(conn, path)

        assert has_element?(view, "#rsvp-closed")
        refute has_element?(view, "#rsvp-sign-in")
        refute has_element?(view, "#rsvp-going")
      end

      test "a click after the Event started is refused and closes the panel", ctx do
        %{conn: conn, event: event, path: path} = ctx
        member = member_fixture()
        {:ok, view, _html} = live(log_in_member(conn, member), path)

        start_in_the_past(event)
        view |> element("#rsvp-going") |> render_click()

        assert has_element?(view, "#rsvp-closed")
        refute has_element?(view, "#rsvp-going")
        assert has_element?(view, "#flash-error", "RSVPs have closed for this Event.")
        assert Events.get_rsvp_state(Scope.for_member(member), event) == nil
      end
    end
  end

  test "a Co-host previewing a Draft sees the closed panel", %{conn: conn} do
    draft = event_fixture()
    conn = log_in_member(conn, member_fixture(%{co_host: true}))

    {:ok, view, _html} = live(conn, ~p"/events/#{draft.id}")

    assert has_element?(view, "#rsvp-closed")
    refute has_element?(view, "#rsvp-going")
  end

  test "Home shows the panel only for the Next Event", %{conn: conn} do
    event_fixture(%{state: :published})

    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#next-event #rsvp-panel")

    Repo.delete_all(Event)
    {:ok, empty, _html} = live(conn, ~p"/")
    refute has_element?(empty, "#rsvp-panel")
  end
end

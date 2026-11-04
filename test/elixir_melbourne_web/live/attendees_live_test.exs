defmodule ElixirMelbourneWeb.AttendeesLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  setup do
    %{event: event_fixture(%{state: :published})}
  end

  defp attendee(event, state, attrs \\ %{}) do
    member = member_fixture(Map.put_new(attrs, :visible, true))
    rsvp_fixture(event, member, state)
    member
  end

  describe "Event page" do
    test "shows no Attendee List to a visitor", %{conn: conn, event: event} do
      attendee(event, :going)
      {:ok, view, _html} = live(conn, ~p"/events/#{event.slug}")

      refute has_element?(view, "#attendee-list")
      assert has_element?(view, "#rsvp-totals", "1 going, 0 maybe")
    end

    test "shows Visible Going and Maybe Members to a signed-in Member", %{
      conn: conn,
      event: event
    } do
      going = attendee(event, :going, %{role: "Engineer", looking_for_work: true})
      maybe = attendee(event, :maybe)
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/events/#{event.slug}")

      assert has_element?(view, "#attendees-going #attendee-#{going.id}", going.display_name)
      assert has_element?(view, "#attendee-#{going.id}", "Engineer")
      assert has_element?(view, "#attendee-#{going.id}", "Looking for work")
      assert has_element?(view, "#attendees-maybe #attendee-#{maybe.id}", maybe.display_name)
      refute has_element?(view, "#attendees-going #attendee-#{maybe.id}")
    end

    test "names no hidden Member but still counts them", %{conn: conn, event: event} do
      hidden = attendee(event, :going, %{visible: false})
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/events/#{event.slug}")

      refute has_element?(view, "#attendee-#{hidden.id}")
      assert has_element?(view, "#attendees-going", "No one to show yet.")
      assert has_element?(view, "#rsvp-totals", "1 going, 0 maybe")
    end

    test "shows the list on a Cancelled Event", %{conn: conn} do
      event = event_fixture(%{state: :cancelled})
      going = attendee(event, :going)
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/events/#{event.slug}")

      assert has_element?(view, "#event-cancelled")
      assert has_element?(view, "#attendees-going #attendee-#{going.id}")
    end

    test "adds a Visible Member who RSVPs", %{conn: conn, event: event} do
      member = member_fixture(%{visible: true})
      {:ok, view, _html} = live(log_in_member(conn, member), ~p"/events/#{event.slug}")

      refute has_element?(view, "#attendee-#{member.id}")
      view |> element("#rsvp-going") |> render_click()
      assert has_element?(view, "#attendees-going #attendee-#{member.id}")
    end
  end

  describe "Home preview" do
    test "shows Visible Going Members to a signed-in Member", %{conn: conn, event: event} do
      going = attendee(event, :going)
      maybe = attendee(event, :maybe)
      hidden = attendee(event, :going, %{visible: false})
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/")

      assert has_element?(view, "#attendee-preview #preview-attendee-#{going.id}")
      refute has_element?(view, "#preview-attendee-#{maybe.id}")
      refute has_element?(view, "#preview-attendee-#{hidden.id}")

      assert has_element?(
               view,
               ~s(#attendee-preview a[href="/events/#{event.slug}#attendee-list"])
             )
    end

    test "says no one yet without Visible Going Members", %{conn: conn, event: event} do
      attendee(event, :going, %{visible: false})
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/")

      assert has_element?(view, "#attendee-preview", "No one to show yet.")
    end

    test "limits the preview to five Members", %{conn: conn, event: event} do
      for _ <- 1..6, do: attendee(event, :going)
      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/")

      assert has_element?(view, "#attendee-preview li:nth-child(5)")
      refute has_element?(view, "#attendee-preview li:nth-child(6)")
    end

    test "shows no preview to a visitor", %{conn: conn, event: event} do
      attendee(event, :going)
      {:ok, view, _html} = live(conn, ~p"/")

      refute has_element?(view, "#attendee-preview")
    end

    test "adds the Member to the preview after they RSVP", %{conn: conn} do
      member = member_fixture(%{visible: true})
      {:ok, view, _html} = live(log_in_member(conn, member), ~p"/")

      view |> element("#rsvp-going") |> render_click()
      assert has_element?(view, "#preview-attendee-#{member.id}")
    end
  end
end

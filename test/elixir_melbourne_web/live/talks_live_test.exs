defmodule ElixirMelbourneWeb.TalksLiveTest do
  use ElixirMelbourneWeb.ConnCase

  import Phoenix.LiveViewTest
  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures

  alias ElixirMelbourne.Events.Speaker

  defp ctx_scope(member), do: ElixirMelbourne.Accounts.Scope.for_member(member)

  defp published_event(attrs \\ %{}) do
    event_fixture(Map.put(attrs, :state, :published))
  end

  describe "index" do
    test "shows the empty state", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/talks")

      assert has_element?(view, "h1", "Talks")
      assert has_element?(view, "#no-talks")
    end

    test "lists archive Talks with Event and Speakers, not Draft Event Talks", %{conn: conn} do
      event =
        published_event(%{
          title: "November meetup",
          starts_at: ~U[2026-11-18 07:00:00Z],
          ends_at: ~U[2026-11-18 10:00:00Z]
        })

      draft = event_fixture(%{title: "Secret"})
      member = member_fixture(%{display_name: "Ada Lovelace"})

      talk =
        talk_fixture(event, %{
          title: "Supervision trees",
          length: :lightning,
          speakers: [%Speaker{member_id: member.id}, %Speaker{name: "Grace Hopper"}]
        })

      hidden = talk_fixture(draft)

      {:ok, view, _html} = live(conn, ~p"/talks")

      assert has_element?(
               view,
               ~s(#talk-card-#{talk.id}[href="/talks/#{talk.id}"]),
               "Supervision trees"
             )

      assert has_element?(view, "#talk-card-length-#{talk.id}", "Lightning")
      assert has_element?(view, "#talk-card-speakers-#{talk.id}", "Ada Lovelace, Grace Hopper")
      assert has_element?(view, "#talk-card-#{talk.id}", "November meetup")
      assert has_element?(view, "#talk-card-#{talk.id}", "18 November 2026")
      refute has_element?(view, "#talk-card-#{hidden.id}")
      refute has_element?(view, "#no-talks")
    end

    test "a card shows the video thumbnail, and none when the stored link is not YouTube", %{
      conn: conn
    } do
      event = published_event()
      with_video = talk_fixture(event, %{video_url: "https://youtu.be/dQw4w9WgXcQ"})
      bad = talk_fixture(event, %{video_url: "https://evil.example/video"})

      {:ok, view, _html} = live(conn, ~p"/talks")

      assert has_element?(
               view,
               ~s(#talk-card-#{with_video.id} img[src="https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg"])
             )

      refute has_element?(view, "#talk-card-#{bad.id} img")
    end

    test "a card links to the Talk page", %{conn: conn} do
      talk = talk_fixture(published_event())

      {:ok, view, _html} = live(conn, ~p"/talks")

      {:ok, show, _html} =
        view |> element("#talk-card-#{talk.id}") |> render_click() |> follow_redirect(conn)

      assert has_element?(show, "#talk-title", talk.title)
    end
  end

  describe "show" do
    test "shows the Talk, its Speakers, abstract, Event link and the other Talks", %{conn: conn} do
      event = published_event(%{title: "November meetup"})
      member = member_fixture(%{display_name: "Ada Lovelace"})

      talk =
        talk_fixture(event, %{
          title: "Supervision trees",
          abstract: "Let it crash.",
          length: :full,
          speakers: [
            %Speaker{member_id: member.id},
            %Speaker{name: "Grace Hopper", link_url: "https://example.com/grace"}
          ]
        })

      sibling = talk_fixture(event, %{title: "Pattern matching"})
      elsewhere = talk_fixture(published_event(), %{title: "Elsewhere"})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-title", "Supervision trees")
      assert has_element?(view, "#talk-length", "Full")
      assert has_element?(view, "#talk-speakers", "Ada Lovelace")

      assert has_element?(
               view,
               ~s(#talk-speakers a[href="https://example.com/grace"]),
               "Grace Hopper"
             )

      assert has_element?(view, "#talk-abstract", "Let it crash.")

      assert has_element?(
               view,
               ~s(#talk-event-link[href="/events/#{event.slug}"]),
               "November meetup"
             )

      assert has_element?(view, "#other-talk-link-#{sibling.id}", "Pattern matching")
      refute has_element?(view, "#other-talk-link-#{talk.id}")
      refute has_element?(view, "#other-talk-link-#{elsewhere.id}")
      refute has_element?(view, "#talk-draft-badge")
    end

    test "hides the other Talks section when the Event has one Talk", %{conn: conn} do
      talk = talk_fixture(published_event())

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      refute has_element?(view, "#other-talks")
    end

    test "a guest whose stored link is not https is not linked", %{conn: conn} do
      talk =
        talk_fixture(published_event(), %{
          speakers: [%Speaker{name: "Grace Hopper", link_url: "javascript:alert(1)"}]
        })

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-speakers", "Grace Hopper")
      refute has_element?(view, "#talk-speakers a")
    end

    test "a guest without a link is not linked", %{conn: conn} do
      talk = talk_fixture(published_event(), %{speakers: [%Speaker{name: "Grace Hopper"}]})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-speakers", "Grace Hopper")
      refute has_element?(view, "#talk-speakers a")
    end

    test "a Talk on a Draft Event is a 404 for a visitor and a non-Co-host Member", %{conn: conn} do
      talk = talk_fixture(event_fixture())

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/#{talk.id}") end

      member_conn = log_in_member(conn, member_fixture())
      assert_raise Ecto.NoResultsError, fn -> live(member_conn, ~p"/talks/#{talk.id}") end
    end

    test "a Co-host sees a Talk on a Draft Event with its badge", %{conn: conn} do
      talk = talk_fixture(event_fixture(), %{title: "Work in progress"})
      conn = log_in_member(conn, member_fixture(%{co_host: true}))

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-title", "Work in progress")
      assert has_element?(view, "#talk-draft-badge", "Draft")
    end

    test "an unknown id is a 404", %{conn: conn} do
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/999999") end
    end
  end

  describe "media" do
    defp ended_event(days_ago) do
      ends_at = DateTime.add(DateTime.utc_now(:second), -days_ago, :day)
      published_event(%{starts_at: DateTime.add(ends_at, -3, :hour), ends_at: ends_at})
    end

    test "embeds the nocookie player for the parsed ID and links the slides", %{conn: conn} do
      talk =
        talk_fixture(published_event(), %{
          title: "Supervision trees",
          video_url: "https://www.youtube.com/watch?feature=shared&v=dQw4w9WgXcQ&t=42s",
          slides_url: "https://example.com/slides"
        })

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(
               view,
               ~s(iframe#talk-video[src="https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ"][title="Video of Supervision trees"][referrerpolicy="strict-origin-when-cross-origin"][allowfullscreen])
             )

      assert has_element?(
               view,
               ~s(a#talk-slides[href="https://example.com/slides"][rel="noopener noreferrer"])
             )

      refute has_element?(view, "#talk-video-pending")
      refute has_element?(view, "#talk-slides-pending")
    end

    test "does not embed or link stored values that fail validation", %{conn: conn} do
      talk =
        talk_fixture(published_event(), %{
          video_url: "https://evil.example/watch?v=dQw4w9WgXcQ",
          slides_url: "javascript:alert(1)"
        })

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      refute has_element?(view, "#talk-video")
      refute has_element?(view, "#talk-slides")
    end

    test "says Coming soon for missing media within four weeks of the Event", %{conn: conn} do
      talk = talk_fixture(ended_event(7))

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-video-pending", "Coming soon")
      assert has_element?(view, "#talk-slides-pending", "Coming soon")
    end

    test "says Coming soon only for the item that is missing", %{conn: conn} do
      talk = talk_fixture(ended_event(7), %{slides_url: "https://example.com/slides"})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-video-pending")
      refute has_element?(view, "#talk-slides-pending")
    end

    test "says Coming soon before the Event happens", %{conn: conn} do
      talk = talk_fixture(published_event())

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-video-pending")
    end

    test "shows no media section after four weeks", %{conn: conn} do
      talk = talk_fixture(ended_event(30))

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      refute has_element?(view, "#talk-media")
    end

    test "a Cancelled Event's Talk shows its media and no Coming soon", %{conn: conn} do
      with_media =
        talk_fixture(event_fixture(%{state: :cancelled}), %{
          video_url: "https://youtu.be/dQw4w9WgXcQ",
          slides_url: "https://example.com/slides"
        })

      without_media = talk_fixture(event_fixture(%{state: :cancelled}))

      {:ok, view, _html} = live(conn, ~p"/talks/#{with_media.id}")

      assert has_element?(view, "#talk-video")
      assert has_element?(view, "#talk-slides")
      refute has_element?(view, "#talk-video-pending")
      refute has_element?(view, "#talk-slides-pending")

      {:ok, view, _html} = live(conn, ~p"/talks/#{without_media.id}")

      refute has_element?(view, "#talk-media")
    end

    test "links a slides link with an uppercase scheme", %{conn: conn} do
      talk = talk_fixture(published_event(), %{slides_url: "HTTPS://example.com/x"})

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")

      assert has_element?(view, ~s(a#talk-slides[href="HTTPS://example.com/x"]))
      refute has_element?(view, "#talk-slides-pending")
    end
  end

  describe "a scheduled Talk on a Draft Event" do
    setup do
      event = event_fixture()
      linked = member_fixture(%{display_name: "Ada Lovelace"})
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: linked.id}]})
      sibling = talk_fixture(event, %{title: "Hidden sibling"})
      %{event: event, linked: linked, talk: talk, sibling: sibling}
    end

    test "the linked Speaker sees the Talk with the not-published note and no Event link", ctx do
      %{conn: conn, linked: linked, talk: talk, sibling: sibling} = ctx

      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}")

      assert has_element?(view, "#talk-title", talk.title)
      assert has_element?(view, "#talk-event-unpublished", "This Event is not published yet.")
      refute has_element?(view, "#talk-event-link")
      refute has_element?(view, "#other-talks")
      refute has_element?(view, "#other-talk-link-#{sibling.id}")
      assert has_element?(view, "#edit-talk")
    end

    test "a Co-host still sees the Event link and the other Talks", ctx do
      %{conn: conn, event: event, talk: talk, sibling: sibling} = ctx
      co_host = member_fixture(%{co_host: true})

      {:ok, view, _html} = live(log_in_member(conn, co_host), ~p"/talks/#{talk.id}")

      assert has_element?(view, ~s(#talk-event-link[href="/events/#{event.slug}"]))
      assert has_element?(view, "#other-talk-link-#{sibling.id}")
      refute has_element?(view, "#talk-event-unpublished")
    end

    test "another Member and a visitor get no page", ctx do
      %{conn: conn, talk: talk} = ctx

      assert_raise Ecto.NoResultsError, fn ->
        live(log_in_member(conn, member_fixture()), ~p"/talks/#{talk.id}")
      end

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/talks/#{talk.id}") end
    end

    test "the linked Speaker edits the Talk", ctx do
      %{conn: conn, linked: linked, talk: talk} = ctx
      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}/edit")

      view
      |> form("#talk-details-form", talk: %{title: "Renamed"})
      |> render_submit()

      assert_redirect(view, ~p"/talks/#{talk.id}")
      assert ElixirMelbourne.Repo.reload!(talk).title == "Renamed"
    end
  end

  describe "edit talk" do
    setup %{conn: conn} do
      event = published_event()
      linked = member_fixture(%{display_name: "Ada Lovelace"})
      talk = talk_fixture(event, %{speakers: [%Speaker{member_id: linked.id}]})
      %{conn: conn, event: event, linked: linked, talk: talk}
    end

    test "the button shows to a linked Speaker and a Co-host", ctx do
      %{conn: conn, linked: linked, talk: talk} = ctx

      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}")
      assert has_element?(view, ~s(#edit-talk[href="/talks/#{talk.id}/edit"]), "Edit talk")

      co_host = member_fixture(%{co_host: true})
      {:ok, view, _html} = live(log_in_member(conn, co_host), ~p"/talks/#{talk.id}")
      assert has_element?(view, "#edit-talk")
    end

    test "the button is hidden from another Member, a visitor and a guest Speaker's viewer",
         ctx do
      %{conn: conn, event: event, talk: talk} = ctx
      guest_talk = talk_fixture(event)

      {:ok, view, _html} = live(log_in_member(conn, member_fixture()), ~p"/talks/#{talk.id}")
      refute has_element?(view, "#edit-talk")

      {:ok, view, _html} = live(conn, ~p"/talks/#{talk.id}")
      refute has_element?(view, "#edit-talk")

      {:ok, view, _html} =
        live(log_in_member(conn, member_fixture()), ~p"/talks/#{guest_talk.id}")

      refute has_element?(view, "#edit-talk")
    end

    test "a visitor is sent to sign in", %{conn: conn, talk: talk} do
      assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/talks/#{talk.id}/edit")
    end

    test "another Member is sent back to the Talk with a refusal", ctx do
      %{conn: conn, talk: talk} = ctx

      assert {:error, {:live_redirect, %{to: to, flash: flash}}} =
               live(log_in_member(conn, member_fixture()), ~p"/talks/#{talk.id}/edit")

      assert to == "/talks/#{talk.id}"
      assert flash["error"] == "Only this Talk's Speakers and Co-hosts can edit it."
    end

    test "a linked Speaker saves the allowed fields and sees no Event, length or Speaker inputs",
         ctx do
      %{conn: conn, linked: linked, talk: talk} = ctx
      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}/edit")

      refute has_element?(view, "#talk-details-form [name*=event_id]")
      refute has_element?(view, "#talk-details-form [name*=length]")
      refute has_element?(view, "#talk-details-form [name*=speakers]")

      view
      |> form("#talk-details-form",
        talk: %{
          title: "Renamed",
          abstract: "New abstract.",
          video_url: "https://youtu.be/dQw4w9WgXcQ",
          slides_url: "https://example.com/slides"
        }
      )
      |> render_submit()

      assert_redirect(view, ~p"/talks/#{talk.id}")

      {:ok, show, _html} = live(log_in_member(ctx.conn, linked), ~p"/talks/#{talk.id}")
      assert has_element?(show, "#talk-title", "Renamed")
      assert has_element?(show, "#talk-video")
      assert has_element?(show, "#talk-slides")
    end

    test "shows validation errors for a bad video link", ctx do
      %{conn: conn, linked: linked, talk: talk} = ctx
      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}/edit")

      html =
        view
        |> form("#talk-details-form", talk: %{video_url: "https://vimeo.com/1"})
        |> render_change()

      assert html =~ "must be a YouTube link"
    end

    test "extra event_id, length and speakers params change nothing", ctx do
      %{conn: conn, event: event, linked: linked, talk: talk} = ctx
      other = event_fixture()
      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}/edit")

      render_submit(view, "save", %{
        "talk" => %{
          "title" => "Renamed",
          "event_id" => other.id,
          "length" => "lightning",
          "speakers" => %{"0" => %{"name" => "Intruder"}}
        }
      })

      stored = ElixirMelbourne.Events.get_talk!(ctx_scope(linked), talk.id)
      assert stored.title == "Renamed"
      assert stored.event_id == event.id
      assert stored.length == :full
      assert [%Speaker{member_id: member_id}] = stored.speakers
      assert member_id == linked.id
    end

    test "a Speaker removed after mount is refused on save", ctx do
      %{conn: conn, linked: linked, talk: talk} = ctx
      {:ok, view, _html} = live(log_in_member(conn, linked), ~p"/talks/#{talk.id}/edit")

      ElixirMelbourne.Repo.delete_all(Speaker)

      {:ok, show, html} =
        view
        |> form("#talk-details-form", talk: %{title: "Sneaky"})
        |> render_submit()
        |> follow_redirect(log_in_member(conn, linked), ~p"/talks/#{talk.id}")

      assert html =~ "Only this Talk&#39;s Speakers and Co-hosts can edit it."
      refute has_element?(show, "#talk-title", "Sneaky")
    end
  end
end

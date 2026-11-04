defmodule ElixirMelbourneWeb.TalkLive.Show do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    talk = Events.get_talk!(scope, id)
    event_hidden? = talk.event.state == :draft and not Scope.co_host?(scope)
    other_talks = if event_hidden?, do: [], else: other_talks(talk)

    {:ok,
     socket
     |> assign(:page_title, talk.title)
     |> assign(:talk, talk)
     |> assign(:event_hidden?, event_hidden?)
     |> assign(:video_id, Talk.youtube_id(talk.video_url))
     |> assign(:slides_url, Talk.slides_link(talk.slides_url))
     |> assign(:media_pending?, Events.media_pending?(talk, DateTime.utc_now()))
     |> assign(:can_edit?, Events.can_edit_talk?(socket.assigns.current_scope, talk))
     |> assign(:other_talks?, other_talks != [])
     |> stream(:other_talks, other_talks, dom_id: &"other-talk-#{&1.id}")}
  end

  defp other_talks(talk) do
    talk.event |> Events.list_talks_for_event() |> Enum.reject(&(&1.id == talk.id))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article class="flex max-w-3xl flex-col gap-8">
        <p :if={@event_hidden?} id="talk-event-unpublished" class="text-muted">
          This Event is not published yet.
        </p>
        <.link
          :if={!@event_hidden?}
          id="talk-event-link"
          navigate={~p"/events/#{@talk.event.slug}"}
          class="inline-flex min-h-11 items-center font-semibold"
        >
          From {@talk.event.title}, {EventTime.date(@talk.event.starts_at)}
        </.link>
        <div class="flex flex-col items-start gap-3">
          <span :if={@talk.event.state == :draft} id="talk-draft-badge" class="badge badge-neutral">
            Draft
          </span>
          <.length_badge id="talk-length" talk={@talk} />
          <h1 id="talk-title" class="text-4xl break-words sm:text-5xl">{@talk.title}</h1>
          <.speakers
            id="talk-speakers"
            speakers={@talk.speakers}
            class="text-xl text-muted"
          />
        </div>
        <section
          :if={@video_id || @slides_url || @media_pending?}
          id="talk-media"
          aria-label="Video and slides"
          class="flex flex-col gap-3"
        >
          <iframe
            :if={@video_id}
            id="talk-video"
            src={"https://www.youtube-nocookie.com/embed/#{@video_id}"}
            title={"Video of #{@talk.title}"}
            class="aspect-video w-full rounded-box"
            allow="encrypted-media; picture-in-picture; web-share"
            referrerpolicy="strict-origin-when-cross-origin"
            allowfullscreen
          ></iframe>
          <p :if={!@video_id && @media_pending?} id="talk-video-pending" class="text-muted">
            Video: Coming soon
          </p>
          <a
            :if={@slides_url}
            id="talk-slides"
            href={@slides_url}
            rel="noopener noreferrer"
            class="inline-flex min-h-11 items-center font-semibold"
          >
            <.icon name="hero-presentation-chart-bar" class="me-2 size-5" /> Slides
          </a>
          <p :if={!@slides_url && @media_pending?} id="talk-slides-pending" class="text-muted">
            Slides: Coming soon
          </p>
        </section>
        <section aria-labelledby="talk-abstract-heading" class="flex flex-col gap-2">
          <h2 id="talk-abstract-heading" class="text-xl">About this Talk</h2>
          <p id="talk-abstract" class="max-w-prose text-lg whitespace-pre-line">{@talk.abstract}</p>
        </section>
        <.link
          :if={@can_edit?}
          id="edit-talk"
          navigate={~p"/talks/#{@talk.id}/edit"}
          class="btn btn-outline self-start"
        >
          <.icon name="hero-pencil-square" /> Edit talk
        </.link>
        <section
          :if={@other_talks?}
          id="other-talks"
          aria-labelledby="other-talks-heading"
          class="flex flex-col gap-3 border-t border-base-300 pt-6"
        >
          <h2 id="other-talks-heading" class="text-xl">Also at this Event</h2>
          <ul id="other-talks-list" phx-update="stream" class="flex flex-col gap-3">
            <li :for={{id, talk} <- @streams.other_talks} id={id} class="flex flex-col">
              <.link
                id={"other-talk-link-#{talk.id}"}
                navigate={~p"/talks/#{talk.id}"}
                class="font-semibold"
              >
                {talk.title}
              </.link>
              <.speakers
                id={"other-talk-speakers-#{talk.id}"}
                speakers={talk.speakers}
                class="text-muted"
              />
            </li>
          </ul>
        </section>
      </article>
    </Layouts.app>
    """
  end
end

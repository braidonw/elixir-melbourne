defmodule ElixirMelbourneWeb.TalkLive.Show do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    talk = Events.get_talk!(socket.assigns.current_scope, id)
    other_talks = talk.event |> Events.list_talks_for_event() |> Enum.reject(&(&1.id == talk.id))

    {:ok,
     socket
     |> assign(:page_title, talk.title)
     |> assign(:talk, talk)
     |> assign(:other_talks?, other_talks != [])
     |> stream(:other_talks, other_talks, dom_id: &"other-talk-#{&1.id}")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <article class="flex max-w-3xl flex-col gap-8">
        <.link
          id="talk-event-link"
          navigate={~p"/events/#{@talk.event.id}"}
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
        <section aria-labelledby="talk-abstract-heading" class="flex flex-col gap-2">
          <h2 id="talk-abstract-heading" class="text-xl">About this Talk</h2>
          <p id="talk-abstract" class="max-w-prose text-lg whitespace-pre-line">{@talk.abstract}</p>
        </section>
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

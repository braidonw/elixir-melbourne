defmodule ElixirMelbourneWeb.EventLive.Show do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    event = Events.get_event!(socket.assigns.current_scope, id)

    {:ok,
     socket
     |> assign(:page_title, event.title)
     |> assign(:event, event)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-wrap gap-10">
        <article class="flex min-w-0 flex-[999_1_32rem] flex-col gap-8">
          <div class="flex flex-col items-start gap-3">
            <.link
              id="event-all-events"
              navigate={~p"/events"}
              class="inline-flex min-h-11 items-center font-semibold"
            >
              All Events
            </.link>
            <span :if={@event.state == :draft} id="event-draft-badge" class="badge badge-neutral">
              Draft
            </span>
            <h1 id="event-title" class="text-4xl break-words sm:text-5xl">{@event.title}</h1>
            <p id="event-when" class="text-xl text-muted">
              {EventTime.range(@event.starts_at, @event.ends_at)}
            </p>
            <a
              :if={@event.stream_url}
              id="event-stream"
              href={@event.stream_url}
              rel="noopener noreferrer"
              class="btn btn-outline"
            >
              Watch the stream
            </a>
          </div>
          <p id="event-description" class="max-w-prose text-lg whitespace-pre-line">
            {@event.description}
          </p>
          <p>
            Everyone is welcome here. Read our <.link
              navigate={~p"/code-of-conduct"}
              class="font-semibold"
            >Code of conduct</.link>.
          </p>
        </article>
        <aside class="flex min-w-0 flex-[1_1_18rem] flex-col gap-5">
          <div id="event-venue" class="card card-border border-base-300 bg-white">
            <div class="card-body gap-2">
              <h2 class="card-title text-lg">{@event.venue.name}</h2>
              <p class="text-muted">{@event.venue.address}</p>
              <p :if={@event.venue.access_notes} class="whitespace-pre-line">
                <strong>Getting in:</strong> {@event.venue.access_notes}
              </p>
              <a
                :if={@event.venue.map_url}
                id="event-map"
                href={@event.venue.map_url}
                rel="noopener noreferrer"
                class="inline-flex min-h-11 items-center font-semibold"
              >
                Map
              </a>
            </div>
          </div>
        </aside>
      </div>
    </Layouts.app>
    """
  end
end

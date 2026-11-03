defmodule ElixirMelbourneWeb.EventLive.Index do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events

  @impl true
  def mount(_params, _session, socket) do
    now = DateTime.utc_now()
    upcoming = Events.list_upcoming_events(now)
    past = Events.list_past_events(now)

    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> assign(:upcoming_empty?, upcoming == [])
     |> assign(:past_empty?, past == [])
     |> stream(:upcoming, upcoming, dom_id: &"event-card-#{&1.id}")
     |> stream(:past, past, dom_id: &"event-card-#{&1.id}")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-12">
        <h1 class="text-4xl sm:text-5xl">Events</h1>
        <section id="upcoming-events" aria-labelledby="upcoming-heading" class="flex flex-col gap-5">
          <h2 id="upcoming-heading" class="text-3xl">Upcoming</h2>
          <p :if={@upcoming_empty?} id="no-upcoming-events" class="text-muted">
            No Events are scheduled yet.
          </p>
          <div
            id="upcoming-list"
            phx-update="stream"
            class="grid gap-4 md:grid-cols-2 lg:grid-cols-3"
          >
            <.event_card :for={{_id, event} <- @streams.upcoming} event={event} />
          </div>
        </section>
        <section id="past-events" aria-labelledby="past-heading" class="flex flex-col gap-5">
          <h2 id="past-heading" class="text-3xl">Past</h2>
          <p :if={@past_empty?} id="no-past-events" class="text-muted">
            No past Events yet.
          </p>
          <div id="past-list" phx-update="stream" class="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            <.event_card :for={{_id, event} <- @streams.past} event={event} />
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end

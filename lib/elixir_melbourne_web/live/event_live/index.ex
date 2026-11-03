defmodule ElixirMelbourneWeb.EventLive.Index do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> assign(:upcoming, Events.list_upcoming_events())
     |> assign(:past, Events.list_past_events())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-12">
        <h1 class="text-4xl sm:text-5xl">Events</h1>
        <section id="upcoming-events" aria-labelledby="upcoming-heading" class="flex flex-col gap-5">
          <h2 id="upcoming-heading" class="text-3xl">Upcoming</h2>
          <p :if={@upcoming == []} id="no-upcoming-events" class="text-muted">
            No Events are scheduled yet.
          </p>
          <div class="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            <.event_card :for={event <- @upcoming} event={event} />
          </div>
        </section>
        <section id="past-events" aria-labelledby="past-heading" class="flex flex-col gap-5">
          <h2 id="past-heading" class="text-3xl">Past</h2>
          <p :if={@past == []} id="no-past-events" class="text-muted">
            No past Events yet.
          </p>
          <div class="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            <.event_card :for={event <- @past} event={event} />
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end

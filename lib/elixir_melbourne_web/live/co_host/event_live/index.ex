defmodule ElixirMelbourneWeb.CoHost.EventLive.Index do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> stream(:events, Events.list_events())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:events} />
      <section class="flex flex-col gap-6">
        <div class="flex flex-wrap items-center justify-between gap-4">
          <h1 class="text-4xl sm:text-5xl">Events</h1>
          <.button id="new-event" variant="primary" navigate={~p"/co-host/events/new"}>
            <.icon name="hero-plus" /> New Event
          </.button>
        </div>
        <div class="overflow-x-auto">
          <.table id="events" rows={@streams.events}>
            <:col :let={{_id, event}} label="Title">
              <div class="flex flex-wrap items-center gap-2">
                <.link navigate={~p"/co-host/events/#{event.id}"} class="font-semibold">
                  {event.title}
                </.link>
                <span
                  id={"event-state-#{event.id}"}
                  class={["badge whitespace-nowrap", event.state == :published && "badge-primary"]}
                >
                  {Phoenix.Naming.humanize(event.state)}
                </span>
              </div>
            </:col>
            <:col :let={{_id, event}} label="When">
              {EventTime.range(event.starts_at, event.ends_at)}
            </:col>
            <:col :let={{_id, event}} label="Venue" class="hidden sm:table-cell">
              {event.venue.name}
            </:col>
          </.table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

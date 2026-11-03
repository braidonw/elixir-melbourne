defmodule ElixirMelbourneWeb.CoHost.EventLive.Index do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Events")
     |> assign(:events, Events.list_events())}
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
          <.table id="events" rows={@events}>
            <:col :let={event} label="Title">
              <.link navigate={~p"/co-host/events/#{event.id}"} class="font-semibold">
                {event.title}
              </.link>
            </:col>
            <:col :let={event} label="When">{EventTime.range(event.starts_at, event.ends_at)}</:col>
            <:col :let={event} label="Venue">{event.venue.name}</:col>
            <:col :let={event} label="State">
              <span
                id={"event-state-#{event.id}"}
                class={["badge", event.state == :published && "badge-primary"]}
              >
                {state_label(event.state)}
              </span>
            </:col>
          </.table>
        </div>
      </section>
    </Layouts.app>
    """
  end

  defp state_label(:draft), do: "Draft"
  defp state_label(:published), do: "Published"
end

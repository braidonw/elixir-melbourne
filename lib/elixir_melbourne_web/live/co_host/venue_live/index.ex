defmodule ElixirMelbourneWeb.CoHost.VenueLive.Index do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Venues")
     |> stream(:venues, Events.list_venues())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:venues} />
      <section class="flex flex-col gap-6">
        <div class="flex flex-wrap items-center justify-between gap-4">
          <h1 class="text-4xl sm:text-5xl">Venues</h1>
          <.button id="new-venue" variant="primary" navigate={~p"/co-host/venues/new"}>
            <.icon name="hero-plus" /> New Venue
          </.button>
        </div>
        <div class="overflow-x-auto">
          <.table id="venues" rows={@streams.venues}>
            <:col :let={{_id, venue}} label="Name">{venue.name}</:col>
            <:col :let={{_id, venue}} label="Address">{venue.address}</:col>
            <:action :let={{_id, venue}}>
              <.link
                id={"edit-venue-#{venue.id}"}
                navigate={~p"/co-host/venues/#{venue.id}/edit"}
                class="font-medium"
              >
                Edit
              </.link>
            </:action>
          </.table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

defmodule ElixirMelbourneWeb.CoHost.EventLive.Show do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    event = Events.get_event!(socket.assigns.current_scope, id)

    {:ok,
     socket
     |> assign(:page_title, event.title)
     |> assign(:event, event)}
  end

  @impl true
  def handle_event("publish", _params, socket) do
    %{current_scope: scope, event: event} = socket.assigns

    case Events.publish_event(scope, event) do
      {:ok, event} ->
        {:noreply, assign(socket, :event, event)}

      {:error, :not_draft} ->
        {:noreply,
         socket
         |> assign(:event, Events.get_event!(scope, event.id))
         |> put_flash(:info, "This Event is already Published.")}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:events} />
      <section class="flex max-w-2xl flex-col items-start gap-6">
        <.link navigate={~p"/co-host/events"} class="inline-flex min-h-11 items-center font-medium">
          <.icon name="hero-arrow-left" class="me-1 size-4" /> Events
        </.link>
        <div class="flex flex-wrap items-center gap-3">
          <h1 id="event-title" class="text-4xl sm:text-5xl">{@event.title}</h1>
          <span
            id="event-state"
            class={["badge", @event.state == :published && "badge-primary"]}
          >
            {Phoenix.Naming.humanize(@event.state)}
          </span>
        </div>
        <dl class="flex flex-col gap-1">
          <dt class="text-sm font-medium text-muted">When</dt>
          <dd id="event-when">{EventTime.range(@event.starts_at, @event.ends_at)}</dd>
          <dt class="mt-3 text-sm font-medium text-muted">Venue</dt>
          <dd id="event-venue">{@event.venue.name}, {@event.venue.address}</dd>
          <dt :if={@event.stream_url} class="mt-3 text-sm font-medium text-muted">Stream</dt>
          <dd :if={@event.stream_url}>
            <a id="event-stream" href={@event.stream_url} rel="noopener noreferrer">
              {@event.stream_url}
            </a>
          </dd>
          <dt :if={@event.published_at} class="mt-3 text-sm font-medium text-muted">Published</dt>
          <dd :if={@event.published_at} id="event-published-at">
            {EventTime.moment(@event.published_at)}
          </dd>
          <dt class="mt-3 text-sm font-medium text-muted">Description</dt>
          <dd id="event-description" class="whitespace-pre-line">{@event.description}</dd>
        </dl>
        <div class="flex flex-wrap gap-3">
          <button
            :if={@event.state == :draft}
            id="publish-event"
            type="button"
            phx-click="publish"
            data-confirm={"Publish #{@event.title}? It becomes public."}
            class="btn btn-primary"
          >
            Publish
          </button>
          <.link
            id="view-public-page"
            navigate={~p"/events/#{@event.id}"}
            class="btn btn-outline"
          >
            View public page
          </.link>
          <.link
            id="edit-event"
            navigate={~p"/co-host/events/#{@event.id}/edit"}
            class="btn btn-outline"
          >
            Edit
          </.link>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

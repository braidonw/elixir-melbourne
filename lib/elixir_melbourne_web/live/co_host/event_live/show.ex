defmodule ElixirMelbourneWeb.CoHost.EventLive.Show do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourneWeb.EventTime
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    event = Events.get_event!(socket.assigns.current_scope, id)

    {:ok,
     socket
     |> assign(:page_title, event.title)
     |> assign(:event, event)
     |> assign(:now, DateTime.utc_now())
     |> stream(:talks, Events.list_talks_for_event(event))}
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

  def handle_event("cancel", _params, socket) do
    %{current_scope: scope, event: event} = socket.assigns

    case Events.cancel_event(scope, event) do
      {:ok, event} ->
        {:noreply, assign(socket, :event, event)}

      {:error, :not_published} ->
        {:noreply,
         socket
         |> assign(:event, Events.get_event!(scope, event.id))
         |> put_flash(:error, "Only Published Events can be Cancelled.")}

      {:error, :ended} ->
        {:noreply,
         socket
         |> assign(:event, Events.get_event!(scope, event.id))
         |> put_flash(:error, "This Event has already ended.")}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  def handle_event("delete_talk", %{"id" => id}, socket) do
    %{current_scope: scope, event: %{id: event_id}} = socket.assigns
    %Talk{event_id: ^event_id} = talk = Events.get_talk!(scope, id)

    case Events.delete_talk(scope, talk) do
      {:ok, talk} ->
        {:noreply, stream_delete(socket, :talks, talk)}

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
          <button
            :if={Events.cancellable?(@event, @now)}
            id="cancel-event"
            type="button"
            phx-click="cancel"
            data-confirm={"Cancel #{@event.title}? It stays on the site marked Cancelled and cannot be undone."}
            class="btn btn-error btn-outline"
          >
            Cancel Event
          </button>
          <.link
            id="view-public-page"
            navigate={~p"/events/#{@event.slug}"}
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
          <.link
            id="duplicate-event"
            navigate={~p"/co-host/events/new?from=#{@event.id}"}
            class="btn btn-outline"
          >
            Duplicate
          </.link>
        </div>
      </section>
      <section id="talks-section" class="mt-10 flex max-w-2xl flex-col gap-4">
        <div class="flex flex-wrap items-center justify-between gap-4">
          <h2 class="text-3xl">Talks</h2>
          <.button
            id="add-talk"
            variant="primary"
            navigate={~p"/co-host/events/#{@event.id}/talks/new"}
          >
            <.icon name="hero-plus" /> Add Talk
          </.button>
        </div>
        <ul id="talks" phx-update="stream" class="flex flex-col gap-3">
          <li id="talks-empty" class="hidden text-muted only:block">No Talks yet.</li>
          <li
            :for={{id, talk} <- @streams.talks}
            id={id}
            class="card card-border border-base-300 bg-white"
          >
            <div class="card-body gap-3 p-5">
              <div class="flex flex-wrap items-center gap-2">
                <h3 id={"talk-title-#{talk.id}"} class="card-title text-lg break-words">
                  {talk.title}
                </h3>
                <span id={"talk-length-#{talk.id}"} class="badge">
                  {Phoenix.Naming.humanize(talk.length)}
                </span>
              </div>
              <p id={"talk-speakers-#{talk.id}"} class="text-muted">
                {Enum.map_join(talk.speakers, ", ", &Speaker.display_name/1)}
              </p>
              <div class="flex flex-wrap gap-3">
                <.link
                  id={"edit-talk-#{talk.id}"}
                  navigate={~p"/co-host/talks/#{talk.id}/edit"}
                  class="btn btn-outline btn-sm"
                >
                  Edit
                </.link>
                <button
                  id={"remove-talk-#{talk.id}"}
                  type="button"
                  phx-click="delete_talk"
                  phx-value-id={talk.id}
                  data-confirm={"Remove #{talk.title}?"}
                  class="btn btn-outline btn-sm"
                >
                  Remove
                </button>
              </div>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end

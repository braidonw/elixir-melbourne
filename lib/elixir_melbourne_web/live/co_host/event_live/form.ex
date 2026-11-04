defmodule ElixirMelbourneWeb.CoHost.EventLive.Form do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Event
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(params, _session, socket) do
    venue_options = for venue <- Events.list_venues(), do: {venue.name, venue.id}

    {:ok,
     socket
     |> assign(:venue_options, venue_options)
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    event = Events.get_event!(socket.assigns.current_scope, id)

    socket
    |> assign(:page_title, "Edit Event")
    |> assign(:event, event)
    |> assign(:form, to_form(Events.change_event(event)))
  end

  defp apply_action(socket, :new, %{"from" => id}) do
    original = Events.get_event!(socket.assigns.current_scope, id)
    event = Events.duplicate_event(original)

    socket
    |> assign(:page_title, "New Event (copy of #{original.title})")
    |> assign(:event, event)
    |> assign(:form, to_form(Events.change_event(event)))
  end

  defp apply_action(socket, :new, _params) do
    event = %Event{starts_time_local: ~T[18:00:00], ends_time_local: ~T[20:30:00]}

    socket
    |> assign(:page_title, "New Event")
    |> assign(:event, event)
    |> assign(:form, to_form(Events.change_event(event)))
  end

  @impl true
  def handle_event("validate", %{"event" => event_params}, socket) do
    changeset = Events.change_event(socket.assigns.event, event_params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"event" => event_params}, socket) do
    save_event(socket, socket.assigns.live_action, event_params)
  end

  defp save_event(socket, :edit, event_params) do
    %{current_scope: scope, event: event} = socket.assigns

    case Events.update_event(scope, event, event_params) do
      {:ok, event} ->
        {:noreply, saved(socket, event, "Event updated.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp save_event(socket, :new, event_params) do
    case Events.create_event(socket.assigns.current_scope, event_params) do
      {:ok, event} ->
        {:noreply, saved(socket, event, "Draft created.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp saved(socket, event, message) do
    socket
    |> put_flash(:info, message)
    |> push_navigate(to: ~p"/co-host/events/#{event.id}")
  end

  defp slug_hint(%Event{state: state}, %Phoenix.HTML.FormField{value: value})
       when state != :draft do
    "Fixed once the Event is published, because links to it are already out. Page address: /events/#{value}"
  end

  defp slug_hint(%Event{}, %Phoenix.HTML.FormField{value: value}) when value in [nil, ""] do
    "Left blank, it is generated from the start month."
  end

  defp slug_hint(%Event{}, %Phoenix.HTML.FormField{value: value}),
    do: "Page address: /events/#{value}"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:events} />
      <section class="flex max-w-2xl flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        <p :if={@venue_options == []} id="no-venues" class="alert alert-info">
          <span>
            There are no Venues yet.
            <.link navigate={~p"/co-host/venues/new"} class="font-semibold underline">
              Create a Venue
            </.link>
            first.
          </span>
        </p>
        <.form for={@form} id="event-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} type="text" label="Title" />
          <.input
            field={@form[:slug]}
            type="text"
            label="URL slug"
            readonly={@event.state != :draft}
            autocomplete="off"
          />
          <p id="slug-hint" class="-mt-1 mb-2 text-sm text-muted">
            {slug_hint(@event, @form[:slug])}
          </p>
          <.input field={@form[:description]} type="textarea" label="Description" rows="8" />
          <.input field={@form[:date_local]} type="date" label="Date" />
          <.input field={@form[:starts_time_local]} type="time" label="Starts (Melbourne time)" />
          <.input field={@form[:ends_time_local]} type="time" label="Ends (Melbourne time)" />
          <.input
            field={@form[:venue_id]}
            type="select"
            label="Venue"
            prompt="Choose a Venue"
            options={@venue_options}
          />
          <.input field={@form[:stream_url]} type="url" label="Stream link (https, optional)" />
          <div class="mt-4 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              Save Event
            </button>
            <.link navigate={~p"/co-host/events"} class="btn btn-ghost">Cancel</.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end

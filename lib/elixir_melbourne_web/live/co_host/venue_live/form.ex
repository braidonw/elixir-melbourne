defmodule ElixirMelbourneWeb.CoHost.VenueLive.Form do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Venue
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(params, _session, socket) do
    {:ok, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    venue = Events.get_venue!(id)

    socket
    |> assign(:page_title, "Edit Venue")
    |> assign(:venue, venue)
    |> assign(:form, to_form(Events.change_venue(venue)))
  end

  defp apply_action(socket, :new, _params) do
    venue = %Venue{}

    socket
    |> assign(:page_title, "New Venue")
    |> assign(:venue, venue)
    |> assign(:form, to_form(Events.change_venue(venue)))
  end

  @impl true
  def handle_event("validate", %{"venue" => venue_params}, socket) do
    changeset = Events.change_venue(socket.assigns.venue, venue_params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"venue" => venue_params}, socket) do
    save_venue(socket, socket.assigns.live_action, venue_params)
  end

  defp save_venue(socket, :edit, venue_params) do
    %{current_scope: scope, venue: venue} = socket.assigns

    case Events.update_venue(scope, venue, venue_params) do
      {:ok, _venue} ->
        {:noreply, saved(socket, "Venue updated.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp save_venue(socket, :new, venue_params) do
    case Events.create_venue(socket.assigns.current_scope, venue_params) do
      {:ok, _venue} ->
        {:noreply, saved(socket, "Venue created.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp saved(socket, message) do
    socket
    |> put_flash(:info, message)
    |> push_navigate(to: ~p"/co-host/venues")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:venues} />
      <section class="flex max-w-2xl flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        <.form for={@form} id="venue-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:name]} type="text" label="Name" />
          <.input field={@form[:address]} type="text" label="Address" />
          <.input field={@form[:access_notes]} type="textarea" label="Access notes" rows="4" />
          <.input field={@form[:map_url]} type="url" label="Map link (https)" />
          <div class="mt-4 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              Save Venue
            </button>
            <.link navigate={~p"/co-host/venues"} class="btn btn-ghost">Cancel</.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end

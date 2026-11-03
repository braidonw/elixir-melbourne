defmodule ElixirMelbourneWeb.CoHost.TalkLive.Form do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(params, _session, socket) do
    member_options = for member <- Accounts.list_members(), do: {member.display_name, member.id}

    {:ok,
     socket
     |> assign(:member_options, member_options)
     |> assign(:length_options, Talk.length_options())
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    talk = Events.get_talk!(socket.assigns.current_scope, id)

    socket
    |> assign(:page_title, "Edit Talk")
    |> assign(:event, talk.event)
    |> assign(:talk, talk)
    |> assign(:form, to_form(Events.change_talk(talk)))
  end

  defp apply_action(socket, :new, %{"event_id" => event_id}) do
    event = Events.get_event!(socket.assigns.current_scope, event_id)
    talk = %Talk{event_id: event.id, speakers: [%Speaker{}]}

    socket
    |> assign(:page_title, "Add Talk")
    |> assign(:event, event)
    |> assign(:talk, talk)
    |> assign(:form, to_form(Events.change_talk(talk)))
  end

  @impl true
  def handle_event("validate", %{"talk" => talk_params}, socket) do
    changeset = Events.change_talk(socket.assigns.talk, talk_params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"talk" => talk_params}, socket) do
    save_talk(socket, socket.assigns.live_action, talk_params)
  end

  defp save_talk(socket, :edit, talk_params) do
    %{current_scope: scope, talk: talk} = socket.assigns

    case Events.update_talk(scope, talk, talk_params) do
      {:ok, _talk} ->
        {:noreply, saved(socket, "Talk updated.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp save_talk(socket, :new, talk_params) do
    %{current_scope: scope, event: event} = socket.assigns

    case Events.create_talk(scope, event, talk_params) do
      {:ok, _talk} ->
        {:noreply, saved(socket, "Talk added.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}
    end
  end

  defp saved(socket, message) do
    socket
    |> put_flash(:info, message)
    |> push_navigate(to: ~p"/co-host/events/#{socket.assigns.event.id}")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:events} />
      <section class="flex max-w-2xl flex-col gap-6">
        <div class="flex flex-col gap-1">
          <.link
            navigate={~p"/co-host/events/#{@event.id}"}
            class="inline-flex min-h-11 items-center font-medium"
          >
            <.icon name="hero-arrow-left" class="me-1 size-4" /> {@event.title}
          </.link>
          <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        </div>
        <.form for={@form} id="talk-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} type="text" label="Title" />
          <.input field={@form[:abstract]} type="textarea" label="Abstract" rows="8" />
          <.input
            field={@form[:length]}
            type="select"
            label="Length"
            prompt="Choose a length"
            options={@length_options}
          />
          <fieldset id="speakers" class="mt-4 flex flex-col gap-3">
            <legend class="mb-1 font-semibold">Speakers</legend>
            <p
              :for={msg <- Enum.map(@form[:speakers].errors, &translate_error/1)}
              class="text-error"
            >
              {msg}
            </p>
            <.inputs_for :let={speaker} field={@form[:speakers]}>
              <div
                id={"speaker-#{speaker.index}"}
                class="card card-border border-base-300 bg-white"
              >
                <div class="card-body gap-0 p-5">
                  <input type="hidden" name="talk[speakers_sort][]" value={speaker.index} />
                  <.input
                    field={speaker[:member_id]}
                    type="select"
                    label="Member"
                    prompt="Guest (not a Member)"
                    options={@member_options}
                  />
                  <.input field={speaker[:name]} type="text" label="Guest name" />
                  <.input field={speaker[:link_url]} type="url" label="Guest link (https, optional)" />
                  <button
                    id={"remove-speaker-#{speaker.index}"}
                    type="button"
                    name="talk[speakers_drop][]"
                    value={speaker.index}
                    phx-click={JS.dispatch("change")}
                    class="btn btn-outline btn-sm mt-2 self-start"
                  >
                    Remove Speaker
                  </button>
                </div>
              </div>
            </.inputs_for>
            <input type="hidden" name="talk[speakers_drop][]" />
            <button
              id="add-speaker"
              type="button"
              name="talk[speakers_sort][]"
              value="new"
              phx-click={JS.dispatch("change")}
              class="btn btn-outline self-start"
            >
              <.icon name="hero-plus" /> Add Speaker
            </button>
          </fieldset>
          <div class="mt-6 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              Save Talk
            </button>
            <.link navigate={~p"/co-host/events/#{@event.id}"} class="btn btn-ghost">
              Cancel
            </.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end

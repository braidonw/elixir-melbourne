defmodule ElixirMelbourneWeb.TalkLive.Edit do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events

  @refusal "Only this Talk's Speakers and Co-hosts can edit it."

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    talk = Events.get_talk!(socket.assigns.current_scope, id)

    if Events.can_edit_talk?(socket.assigns.current_scope, talk) do
      {:ok,
       socket
       |> assign(:page_title, "Edit talk")
       |> assign(:talk, talk)
       |> assign(:form, to_form(Events.change_talk_details(talk)))}
    else
      {:ok, refuse(socket, talk.id)}
    end
  end

  @impl true
  def handle_event("validate", %{"talk" => params}, socket) do
    changeset = Events.change_talk_details(socket.assigns.talk, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"talk" => params}, socket) do
    %{current_scope: scope, talk: talk} = socket.assigns

    case Events.update_talk_details(scope, talk, params) do
      {:ok, _talk} ->
        {:noreply,
         socket
         |> put_flash(:info, "Talk updated.")
         |> push_navigate(to: ~p"/talks/#{talk.id}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :not_allowed} ->
        {:noreply, refuse(socket, talk.id)}
    end
  end

  defp refuse(socket, talk_id) do
    socket
    |> put_flash(:error, @refusal)
    |> push_navigate(to: ~p"/talks/#{talk_id}")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col gap-6">
        <div class="flex flex-col gap-1">
          <.link
            id="edit-talk-back"
            navigate={~p"/talks/#{@talk.id}"}
            class="inline-flex min-h-11 items-center font-medium"
          >
            <.icon name="hero-arrow-left" class="me-1 size-4" /> {@talk.title}
          </.link>
          <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        </div>
        <.form for={@form} id="talk-details-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} type="text" label="Title" />
          <.input field={@form[:abstract]} type="textarea" label="Abstract" rows="8" />
          <.input field={@form[:video_url]} type="url" label="Video (YouTube link, optional)" />
          <.input field={@form[:slides_url]} type="url" label="Slides (https link, optional)" />
          <div class="mt-6 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              Save Talk
            </button>
            <.link navigate={~p"/talks/#{@talk.id}"} class="btn btn-ghost">Cancel</.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end

defmodule ElixirMelbourneWeb.GitHubSignUpLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(_params, session, socket) do
    case MemberAuth.fetch_github_prefill(session) do
      {:ok, prefill} ->
        socket =
          socket
          |> assign(:page_title, "Finish signing up")
          |> assign(:prefill, prefill)
          |> assign(:trigger_submit, false)
          |> assign_form(Accounts.change_github_registration(prefill))

        {:ok, socket}

      :error ->
        {:ok, push_navigate(socket, to: ~p"/sign-in")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-xl flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">Finish signing up</h1>
        <p class="text-muted">
          Check your details. Your account is created when you finish.
        </p>
        <.form
          for={@form}
          id="github-sign-up-form"
          action={~p"/sign-up/github"}
          phx-change="validate"
          phx-submit="save"
          phx-trigger-action={@trigger_submit}
          class="flex flex-col gap-2"
        >
          <.input field={@form[:display_name]} type="text" label="Display name" required />
          <.input field={@form[:github_url]} type="url" label="GitHub link" />
          <p class="text-sm text-muted">
            Announcements and Reminders are on. You can switch them off later.
          </p>
          <button type="submit" class="btn btn-primary mt-2 self-start">Finish signing up</button>
        </.form>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate", %{"member" => params}, socket) do
    changeset = Accounts.change_github_registration(socket.assigns.prefill, params)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  def handle_event("save", %{"member" => params}, socket) do
    changeset = Accounts.change_github_registration(socket.assigns.prefill, params)

    socket =
      socket
      |> assign(:trigger_submit, changeset.valid?)
      |> assign_form(Map.put(changeset, :action, :validate))

    {:noreply, socket}
  end

  defp assign_form(socket, changeset) do
    assign(socket, :form, to_form(changeset, as: :member))
  end
end

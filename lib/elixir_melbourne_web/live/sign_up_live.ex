defmodule ElixirMelbourneWeb.SignUpLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:page_title, "Sign up")
      |> assign(:sent?, false)
      |> assign_form(Accounts.change_sign_up())

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-xl flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">Sign up</h1>
        <p :if={@sent?} id="sign-up-sent" role="status" class="alert alert-info">
          Check your email. A sign-in link is on its way.
        </p>
        <.form
          :if={!@sent?}
          for={@form}
          id="sign-up-form"
          phx-change="validate"
          phx-submit="save"
          class="flex flex-col gap-2"
        >
          <.input field={@form[:email]} type="email" label="Email" autocomplete="email" required />
          <.input field={@form[:display_name]} type="text" label="Display name" required />
          <p class="text-sm text-muted">
            Announcements of new Events and a Reminder the day before are on. You can switch them off at any time.
          </p>
          <button type="submit" class="btn btn-primary mt-2 self-start">Sign up</button>
        </.form>
        <p class="text-muted">
          Already a Member? <.link navigate={~p"/sign-in"} class="link">Sign in</.link>
        </p>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate", %{"member" => params}, socket) do
    changeset = Accounts.change_sign_up(params)
    {:noreply, assign_form(socket, Map.put(changeset, :action, :validate))}
  end

  def handle_event("save", %{"member" => params}, socket) do
    case Accounts.sign_up(params) do
      :ok -> {:noreply, assign(socket, :sent?, true)}
      {:error, changeset} -> {:noreply, assign_form(socket, changeset)}
    end
  end

  defp assign_form(socket, changeset) do
    assign(socket, :form, to_form(changeset, as: :member))
  end
end

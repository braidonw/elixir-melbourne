defmodule ElixirMelbourneWeb.SignInLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:page_title, "Sign in")
      |> assign(:sent?, false)
      |> assign(:form, to_form(%{"email" => ""}, as: :sign_in))

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Sign in</h1>
        <.link id="github-sign-in" href={~p"/auth/github"} class="btn btn-primary">
          <.icon name="hero-arrow-right-end-on-rectangle" class="size-5" /> Sign in with GitHub
        </.link>
        <p :if={@sent?} id="sign-in-sent" role="status" class="alert alert-info">
          If that address belongs to a Member, a sign-in link is on its way.
        </p>
        <.form
          :if={!@sent?}
          for={@form}
          id="sign-in-form"
          phx-submit="send_link"
          class="flex w-full flex-col gap-2"
        >
          <.input
            field={@form[:email]}
            type="email"
            label="Or get a sign-in link by email"
            autocomplete="email"
            required
          />
          <button type="submit" class="btn btn-neutral mt-2 self-start">Email me a link</button>
        </.form>
        <p class="text-muted">
          New here? <.link navigate={~p"/sign-up"} class="link">Sign up</.link>
        </p>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("send_link", %{"sign_in" => %{"email" => email}}, socket) do
    :ok = Accounts.request_sign_in_link(email)
    {:noreply, assign(socket, :sent?, true)}
  end
end

defmodule ElixirMelbourneWeb.MagicLinkLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts

  @impl true
  def mount(params, _session, socket) do
    token = params["token"]

    socket =
      socket
      |> assign(:page_title, "Sign in")
      |> assign(:form, to_form(%{"token" => token}))
      |> assign(:member, Accounts.get_member_by_magic_link_token(token))

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section :if={@member} class="flex max-w-xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Sign in</h1>
        <p id="magic-link-member" class="text-lg break-all">
          Sign in as <strong>{@member.email}</strong>
        </p>
        <.form for={@form} id="magic-link-form" action={~p"/sign-in"} method="post">
          <.input field={@form[:token]} type="hidden" />
          <button type="submit" class="btn btn-primary">Sign in</button>
        </.form>
      </section>
      <section :if={!@member} id="magic-link-expired" class="flex max-w-xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Link expired</h1>
        <p class="text-muted">That sign-in link has expired or was already used.</p>
        <.link navigate={~p"/sign-in"} class="btn btn-primary">Back to sign in</.link>
      </section>
    </Layouts.app>
    """
  end
end

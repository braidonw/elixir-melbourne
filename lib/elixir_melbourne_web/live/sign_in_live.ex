defmodule ElixirMelbourneWeb.SignInLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Sign in")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Sign in</h1>
        <.link id="github-sign-in" href={~p"/auth/github"} class="btn btn-primary">
          <.icon name="hero-arrow-right-end-on-rectangle" class="size-5" /> Sign in with GitHub
        </.link>
        <p class="text-muted">Email sign-in is coming soon.</p>
      </section>
    </Layouts.app>
    """
  end
end

defmodule ElixirMelbourneWeb.HomeLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Home")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section aria-labelledby="welcome" class="flex flex-col gap-6">
        <h1 id="welcome" class="text-4xl leading-tight sm:text-6xl">
          Elixir Melbourne
        </h1>
        <p class="max-w-2xl text-xl text-muted">
          A free monthly meetup for anyone who writes, learns or is curious about Elixir.
        </p>
        <div class="card card-border max-w-2xl border-base-300 bg-white">
          <div class="card-body items-start">
            <span class="badge border-0 bg-accent-light font-semibold">Next Event</span>
            <p class="text-lg">The Next Event will be announced here.</p>
          </div>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

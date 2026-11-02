defmodule ElixirMelbourneWeb.HomeLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Home")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section aria-labelledby="welcome" class="flex flex-col gap-6">
        <h1 id="welcome" class="text-4xl leading-tight sm:text-6xl">
          Elixir Melbourne
        </h1>
        <p class="max-w-2xl text-xl text-muted">
          A free monthly meetup for anyone who writes, learns or is curious about Elixir.
        </p>
        <div class="max-w-2xl rounded-box border border-base-300 bg-white p-6">
          <span class="inline-block rounded-full bg-accent-light px-3 py-1 text-sm font-semibold">
            Next event
          </span>
          <p class="mt-3 text-lg">The next event will be announced here.</p>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

defmodule ElixirMelbourneWeb.HomeLive do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(_params, _session, socket) do
    next_event = Events.next_event()

    {:ok,
     socket
     |> assign(:page_title, "Home")
     |> assign(:next_event, next_event)
     |> assign(:other_events, other_events(next_event))}
  end

  defp other_events(nil), do: []

  defp other_events(next_event) do
    Enum.reject(Events.list_upcoming_events(), &(&1.id == next_event.id))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-16">
        <section aria-labelledby="welcome" class="flex flex-col gap-6">
          <h1 id="welcome" class="text-4xl leading-tight sm:text-6xl">
            Elixir Melbourne
          </h1>
          <p class="max-w-2xl text-xl text-muted">
            A free monthly meetup for anyone who writes, learns or is curious about Elixir.
          </p>
          <div :if={!@next_event} class="card card-border max-w-2xl border-base-300 bg-white">
            <div class="card-body items-start">
              <span class="badge border-0 bg-accent-light font-semibold">Next Event</span>
              <p class="text-lg">The Next Event will be announced here.</p>
            </div>
          </div>
        </section>
        <section
          :if={@next_event}
          id="next-event"
          aria-labelledby="next-event-title"
          class="flex flex-wrap gap-8"
        >
          <div class="flex min-w-0 flex-[999_1_32rem] flex-col items-start gap-5">
            <span class="badge border-0 bg-accent font-semibold text-accent-content">
              Next Event
            </span>
            <h2 id="next-event-title" class="text-3xl break-words sm:text-5xl">
              {@next_event.title}
            </h2>
            <p class="text-xl text-muted">
              {EventTime.range(@next_event.starts_at, @next_event.ends_at)}
              <br />
              {@next_event.venue.name}
            </p>
            <.link
              id="next-event-link"
              navigate={~p"/events/#{@next_event.id}"}
              class="btn btn-primary"
            >
              Event details and venue access
            </.link>
          </div>
        </section>
        <section
          :if={@other_events != []}
          id="other-events"
          aria-labelledby="other-events-heading"
          class="flex flex-col gap-5"
        >
          <div class="flex flex-wrap items-baseline justify-between gap-2">
            <h2 id="other-events-heading" class="text-3xl">Upcoming</h2>
            <.link navigate={~p"/events"} class="font-semibold">All events</.link>
          </div>
          <div class="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            <.event_card :for={event <- @other_events} event={event} />
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end

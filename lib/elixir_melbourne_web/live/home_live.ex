defmodule ElixirMelbourneWeb.HomeLive do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(_params, _session, socket) do
    {next_event, other_events} =
      case Events.list_upcoming_events(DateTime.utc_now()) do
        [] -> {nil, []}
        [next_event | other_events] -> {next_event, other_events}
      end

    {:ok,
     socket
     |> assign(:page_title, "Home")
     |> assign(:next_event, next_event)
     |> assign(:other_events?, other_events != [])
     |> stream(:other_events, other_events, dom_id: &"event-card-#{&1.id}")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-16">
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
            <h1 id="next-event-title" class="text-3xl break-words sm:text-5xl">
              {@next_event.title}
            </h1>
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
          :if={@other_events?}
          id="other-events"
          aria-labelledby="other-events-heading"
          class="flex flex-col gap-5"
        >
          <div class="flex flex-wrap items-baseline justify-between gap-2">
            <h2 id="other-events-heading" class="text-3xl">Upcoming</h2>
            <.link
              id="all-events-link"
              navigate={~p"/events"}
              class="inline-flex min-h-11 items-center font-semibold"
            >
              All Events
            </.link>
          </div>
          <div
            id="other-events-list"
            phx-update="stream"
            class="grid gap-4 md:grid-cols-2 lg:grid-cols-3"
          >
            <.event_card :for={{_id, event} <- @streams.other_events} event={event} />
          </div>
        </section>
        <section aria-labelledby="welcome" class="flex flex-col gap-6">
          <h1 :if={!@next_event} id="welcome" class="text-4xl leading-tight sm:text-6xl">
            Elixir Melbourne
          </h1>
          <h2 :if={@next_event} id="welcome" class="text-3xl">About Elixir Melbourne</h2>
          <p class="max-w-2xl text-xl text-muted">
            A free monthly meetup for anyone who writes, learns or is curious about Elixir.
          </p>
          <div
            :if={!@next_event}
            id="next-event-empty"
            class="card card-border max-w-2xl border-base-300 bg-white"
          >
            <div class="card-body items-start">
              <span class="badge border-0 bg-accent-light font-semibold">Next Event</span>
              <p class="text-lg">The Next Event will be announced here.</p>
            </div>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end

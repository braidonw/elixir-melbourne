defmodule ElixirMelbourneWeb.HomeLive do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @recent_talks_limit 6
  @preview_limit 5

  @impl true
  def mount(_params, _session, socket) do
    now = DateTime.utc_now()

    upcoming = Events.list_upcoming_events(now)
    next_event = Enum.find(upcoming, &(&1.state == :published))
    other_events = List.delete(upcoming, next_event)

    next_talks = if next_event, do: Events.list_talks_for_event(next_event), else: []
    recent_talks = Events.list_recent_talks(now, @recent_talks_limit)

    {:ok,
     socket
     |> assign(:page_title, "Home")
     |> assign(:next_event, next_event)
     |> assign(:other_events?, other_events != [])
     |> assign(:next_talk_count, length(next_talks))
     |> assign(:recent_talks?, recent_talks != [])
     |> assign_rsvp(socket.assigns.current_scope, next_event, now)
     |> schedule_rsvp_check()
     |> stream(:other_events, other_events, dom_id: &"event-card-#{&1.id}")
     |> stream(:next_talks, next_talks, dom_id: &"next-talk-#{&1.id}")
     |> stream(:recent_talks, recent_talks, dom_id: &"talk-card-#{&1.id}")}
  end

  defp assign_rsvp(socket, _scope, nil, _now) do
    socket
    |> assign(:rsvps_open?, false)
    |> assign(:rsvp_state, nil)
    |> assign(:rsvp_totals, %{going: 0, maybe: 0})
    |> assign(:attendee_preview, nil)
  end

  defp assign_rsvp(socket, scope, event, now) do
    socket
    |> assign(:rsvps_open?, Events.rsvps_open?(event, now))
    |> assign(:rsvp_state, Events.get_rsvp_state(scope, event))
    |> assign(:rsvp_totals, Events.rsvp_totals(event))
    |> assign_attendee_preview(scope, event)
  end

  defp assign_attendee_preview(socket, nil, _event), do: assign(socket, :attendee_preview, nil)

  defp assign_attendee_preview(socket, scope, event) do
    %{going: going} = Events.list_attendees(scope, event)
    assign(socket, :attendee_preview, Enum.take(going, @preview_limit))
  end

  defp schedule_rsvp_check(socket) do
    if connected?(socket) and socket.assigns.rsvps_open? do
      delay_ms = Events.rsvp_check_delay_ms(socket.assigns.next_event, DateTime.utc_now())
      Process.send_after(self(), :check_rsvps_open, delay_ms)
    end

    socket
  end

  @impl true
  def handle_event("rsvp", %{"state" => state}, socket) do
    event = socket.assigns.next_event

    case Events.rsvp(socket.assigns.current_scope, event, parse_rsvp_state(state)) do
      {:ok, rsvp} ->
        {:noreply,
         socket
         |> assign(:rsvp_state, rsvp.state)
         |> assign(:rsvp_totals, Events.rsvp_totals(event))
         |> assign_attendee_preview(socket.assigns.current_scope, event)}

      {:error, :rsvps_closed} ->
        {:noreply,
         socket
         |> assign(:rsvps_open?, false)
         |> assign(:rsvp_totals, Events.rsvp_totals(event))
         |> put_flash(:error, "RSVPs have closed for this Event.")}
    end
  end

  @impl true
  def handle_info(:check_rsvps_open, socket) do
    event = Events.get_event!(socket.assigns.current_scope, socket.assigns.next_event.id)

    {:noreply,
     socket
     |> assign(:next_event, event)
     |> assign(:rsvps_open?, Events.rsvps_open?(event, DateTime.utc_now()))
     |> schedule_rsvp_check()}
  end

  defp parse_rsvp_state("going"), do: :going
  defp parse_rsvp_state("maybe"), do: :maybe
  defp parse_rsvp_state("not_going"), do: :not_going

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-16">
        <.hero />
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
            <h2 id="next-event-title" class="text-3xl break-words sm:text-4xl">
              {@next_event.title}
            </h2>
            <p class="text-xl text-muted">
              {EventTime.range(@next_event.starts_at, @next_event.ends_at)}
              <br />
              {@next_event.venue.name}
            </p>
            <div
              :if={@next_talk_count > 0 || @next_event.stream_url}
              id="next-event-badges"
              class="flex flex-wrap gap-2"
            >
              <span
                :if={@next_talk_count > 0}
                id="next-event-talk-count"
                class="badge badge-soft badge-primary font-semibold"
              >
                {@next_talk_count} {if @next_talk_count == 1, do: "Talk", else: "Talks"}
              </span>
              <span
                :if={@next_event.stream_url}
                id="next-event-streamed"
                class="badge badge-soft badge-primary font-semibold"
              >
                Streamed
              </span>
            </div>
            <ol
              :if={@next_talk_count > 0}
              id="next-talks"
              phx-update="stream"
              class="flex w-full flex-col gap-3"
            >
              <li
                :for={{id, talk} <- @streams.next_talks}
                id={id}
                class="card card-border border-base-300 bg-white"
              >
                <div class="card-body flex-row flex-wrap items-baseline justify-between gap-x-4 gap-y-1 px-5 py-4">
                  <.link
                    id={"next-talk-link-#{talk.id}"}
                    navigate={~p"/talks/#{talk.id}"}
                    class="font-semibold"
                  >
                    {talk.title}
                  </.link>
                  <.speakers
                    id={"next-talk-speakers-#{talk.id}"}
                    speakers={talk.speakers}
                    class="text-muted"
                  />
                </div>
              </li>
            </ol>
            <.link
              id="next-event-link"
              navigate={~p"/events/#{@next_event.slug}"}
              class="btn btn-primary"
            >
              Event details and venue access
            </.link>
          </div>
          <.rsvp_panel
            open?={@rsvps_open?}
            signed_in?={@current_scope != nil}
            state={@rsvp_state}
            totals={@rsvp_totals}
            slug={@next_event.slug}
            preview={@attendee_preview}
            class="min-w-0 flex-[1_1_18rem] self-start"
          />
        </section>
        <.next_event_empty :if={!@next_event} />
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
        <section
          :if={@recent_talks?}
          id="recent-talks"
          aria-labelledby="recent-talks-heading"
          class="flex flex-col gap-5"
        >
          <div class="flex flex-wrap items-baseline justify-between gap-2">
            <h2 id="recent-talks-heading" class="text-3xl">Recent Talks</h2>
            <.link
              id="all-talks-link"
              navigate={~p"/talks"}
              class="inline-flex min-h-11 items-center font-semibold"
            >
              All Talks
            </.link>
          </div>
          <div
            id="recent-talks-list"
            phx-update="stream"
            class="grid gap-4 md:grid-cols-2 lg:grid-cols-3"
          >
            <.talk_card :for={{_id, talk} <- @streams.recent_talks} talk={talk} />
          </div>
        </section>
        <.about />
      </div>
    </Layouts.app>
    """
  end

  defp hero(assigns) do
    ~H"""
    <section id="hero" aria-labelledby="hero-title" class="flex flex-col gap-6">
      <h1 id="hero-title" class="text-4xl leading-tight sm:text-6xl">Elixir Melbourne</h1>
      <p class="max-w-2xl text-xl text-muted">
        For anyone using or interested in Elixir, with a healthy side dose of Erlang. Coders of all levels welcome: newbies, dabblers, everyday users and pros.
      </p>
    </section>
    """
  end

  defp next_event_empty(assigns) do
    ~H"""
    <div id="next-event-empty" class="card card-border max-w-2xl border-base-300 bg-white">
      <div class="card-body items-start">
        <span class="badge border-0 bg-accent-light font-semibold">Next Event</span>
        <p class="text-lg">The Next Event will be announced here.</p>
      </div>
    </div>
    """
  end

  defp about(assigns) do
    ~H"""
    <section id="about" aria-labelledby="about-title" class="flex max-w-2xl flex-col gap-4">
      <h2 id="about-title" class="text-3xl">About Elixir Melbourne</h2>
      <p class="text-xl text-muted">
        Elixir Melbourne is a free monthly meetup. Most nights have Talks from the community, and some are streamed for anyone who can't make it in person. Recorded Talks stay in the <.link
          id="about-archive-link"
          navigate={~p"/talks"}
          class="font-semibold underline"
        >archive</.link>, so you can catch up on what you missed.
      </p>
      <p class="text-xl text-muted">
        Want to speak? Any Member can <.link
          id="about-propose-link"
          href={~p"/propose"}
          class="font-semibold underline"
        >propose a Talk</.link>. Every Event runs under our <.link
          id="about-code-of-conduct-link"
          navigate={~p"/code-of-conduct"}
          class="font-semibold underline"
        >Code of Conduct</.link>.
      </p>
    </section>
    """
  end
end

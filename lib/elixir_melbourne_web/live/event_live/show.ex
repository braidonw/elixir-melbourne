defmodule ElixirMelbourneWeb.EventLive.Show do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourneWeb.EventTime

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    scope = socket.assigns.current_scope

    if slug =~ ~r/\A\d{1,18}\z/ do
      event = Events.get_event!(scope, slug)
      {:ok, redirect(socket, to: ~p"/events/#{event.slug}")}
    else
      {:ok, assign_event(socket, scope, Events.get_event_by_slug!(scope, slug))}
    end
  end

  defp assign_event(socket, scope, event) do
    talks = Events.list_talks_for_event(event)

    socket
    |> assign(:page_title, event.title)
    |> assign(:event, event)
    |> assign(:rsvps_open?, Events.rsvps_open?(event, DateTime.utc_now()))
    |> assign(:rsvp_state, Events.get_rsvp_state(scope, event))
    |> assign(:rsvp_totals, Events.rsvp_totals(event))
    |> assign_attendees(scope, event)
    |> assign(:talks_empty?, talks == [])
    |> stream(:talks, talks, dom_id: &"talk-#{&1.id}")
    |> schedule_rsvp_check()
  end

  defp assign_attendees(socket, nil, _event), do: assign(socket, :attendees, nil)

  defp assign_attendees(socket, scope, event) do
    assign(socket, :attendees, Events.list_attendees(scope, event))
  end

  defp schedule_rsvp_check(socket) do
    if connected?(socket) and socket.assigns.rsvps_open? do
      delay_ms = Events.rsvp_check_delay_ms(socket.assigns.event, DateTime.utc_now())
      Process.send_after(self(), :check_rsvps_open, delay_ms)
    end

    socket
  end

  @impl true
  def handle_event("rsvp", %{"state" => state}, socket) do
    event = socket.assigns.event

    case Events.rsvp(socket.assigns.current_scope, event, parse_rsvp_state(state)) do
      {:ok, rsvp} ->
        {:noreply,
         socket
         |> assign(:rsvp_state, rsvp.state)
         |> assign(:rsvp_totals, Events.rsvp_totals(event))
         |> assign_attendees(socket.assigns.current_scope, event)}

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
    event = Events.get_event!(socket.assigns.current_scope, socket.assigns.event.id)

    {:noreply,
     socket
     |> assign(:event, event)
     |> assign(:rsvps_open?, Events.rsvps_open?(event, DateTime.utc_now()))
     |> schedule_rsvp_check()}
  end

  defp parse_rsvp_state("going"), do: :going
  defp parse_rsvp_state("maybe"), do: :maybe
  defp parse_rsvp_state("not_going"), do: :not_going

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :members, :list, required: true

  defp attendee_group(assigns) do
    ~H"""
    <div id={@id} class="flex flex-col gap-2">
      <h3 class="text-xl">{@title}</h3>
      <p :if={@members == []} class="text-muted">No one to show yet.</p>
      <ul :if={@members != []} class="flex flex-col gap-2">
        <li
          :for={{member, labels} <- Enum.map(@members, &{&1, Member.status_labels(&1)})}
          id={"attendee-#{member.id}"}
          class="card card-border border-base-300 bg-white"
        >
          <div class="card-body gap-2 px-5 py-4">
            <span class="font-semibold break-words">{member.display_name}</span>
            <span :if={member.role} class="text-muted break-words">{member.role}</span>
            <div :if={labels != []} class="flex flex-wrap gap-2">
              <span
                :for={label <- labels}
                class="badge badge-soft badge-primary font-semibold"
              >
                {label}
              </span>
            </div>
          </div>
        </li>
      </ul>
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-wrap gap-10">
        <article class="flex min-w-0 flex-[999_1_32rem] flex-col gap-8">
          <div class="flex flex-col items-start gap-3">
            <.link
              id="event-all-events"
              navigate={~p"/events"}
              class="inline-flex min-h-11 items-center font-semibold"
            >
              All Events
            </.link>
            <.link
              :if={Scope.co_host?(@current_scope)}
              id="manage-event"
              navigate={~p"/co-host/events/#{@event.id}"}
              class="btn btn-outline btn-sm"
            >
              Manage Event
            </.link>
            <span :if={@event.state == :draft} id="event-draft-badge" class="badge badge-neutral">
              Draft
            </span>
            <div
              :if={@event.state == :cancelled}
              id="event-cancelled"
              role="alert"
              class="alert alert-warning"
            >
              This Event has been cancelled.
            </div>
            <h1 id="event-title" class="text-4xl break-words sm:text-5xl">{@event.title}</h1>
            <p id="event-when" class="text-xl text-muted">
              {EventTime.range(@event.starts_at, @event.ends_at)}
            </p>
            <a
              :if={@event.state == :published}
              id="add-to-calendar"
              href={~p"/events/#{@event.id}/calendar.ics"}
              class="btn btn-outline"
            >
              <.icon name="hero-calendar-days" class="size-5" /> Add to calendar
            </a>
            <a
              :if={@event.stream_url && @event.state != :cancelled}
              id="event-stream"
              href={@event.stream_url}
              rel="noopener noreferrer"
              class="btn btn-outline"
            >
              Watch the stream
            </a>
          </div>
          <p id="event-description" class="max-w-prose text-lg whitespace-pre-line">
            {@event.description}
          </p>
          <section id="event-talks" aria-labelledby="event-talks-heading" class="flex flex-col gap-4">
            <h2 id="event-talks-heading" class="text-3xl">Talks</h2>
            <p :if={@talks_empty?} id="no-talks" class="text-muted">No Talks at this Event.</p>
            <ul id="talks" phx-update="stream" class="flex flex-col gap-4">
              <li
                :for={{id, talk} <- @streams.talks}
                id={id}
                class="card card-border border-base-300 bg-white"
              >
                <div class="card-body gap-2 p-5">
                  <.length_badge id={"talk-length-#{talk.id}"} talk={talk} />
                  <h3 class="card-title text-xl break-words">
                    <.link id={"talk-link-#{talk.id}"} navigate={~p"/talks/#{talk.id}"}>
                      {talk.title}
                    </.link>
                  </h3>
                  <.speakers
                    id={"talk-speakers-#{talk.id}"}
                    speakers={talk.speakers}
                    class="text-muted"
                  />
                  <p id={"talk-abstract-#{talk.id}"} class="whitespace-pre-line">{talk.abstract}</p>
                </div>
              </li>
            </ul>
          </section>
          <p id="propose-prompt">
            Got a talk idea? <.link href={~p"/propose"} class="font-semibold">Propose a talk</.link>.
          </p>
          <section
            :if={@attendees}
            id="attendee-list"
            aria-labelledby="attendee-list-heading"
            class="flex flex-col gap-4"
          >
            <h2 id="attendee-list-heading" class="text-3xl">Who is coming</h2>
            <.attendee_group id="attendees-going" title="Going" members={@attendees.going} />
            <.attendee_group id="attendees-maybe" title="Maybe" members={@attendees.maybe} />
          </section>
          <p>
            Everyone is welcome here. Read our <.link
              navigate={~p"/code-of-conduct"}
              class="font-semibold"
            >Code of conduct</.link>.
          </p>
        </article>
        <aside class="flex min-w-0 flex-[1_1_18rem] flex-col gap-5">
          <.rsvp_panel
            open?={@rsvps_open?}
            signed_in?={@current_scope != nil}
            state={@rsvp_state}
            totals={@rsvp_totals}
          />
          <div id="event-venue" class="card card-border border-base-300 bg-white">
            <div class="card-body gap-2">
              <h2 class="card-title text-lg">{@event.venue.name}</h2>
              <p class="text-muted">{@event.venue.address}</p>
              <p :if={@event.venue.access_notes} class="whitespace-pre-line">
                <strong>Getting in:</strong> {@event.venue.access_notes}
              </p>
              <a
                :if={@event.venue.map_url}
                id="event-map"
                href={@event.venue.map_url}
                rel="noopener noreferrer"
                class="inline-flex min-h-11 items-center font-semibold"
              >
                Map
              </a>
            </div>
          </div>
        </aside>
      </div>
    </Layouts.app>
    """
  end
end

defmodule ElixirMelbourneWeb.EventComponents do
  @moduledoc """
  Components shared by the public Event pages.
  """

  use ElixirMelbourneWeb, :html

  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourneWeb.EventTime

  @doc """
  Renders an Event as a card linking to its page.
  """
  attr :event, :map, required: true

  def event_card(assigns) do
    ~H"""
    <.link
      id={"event-card-#{@event.id}"}
      navigate={~p"/events/#{@event.id}"}
      class="card card-border border-base-300 bg-white text-base-content transition-shadow hover:text-base-content hover:shadow-md"
    >
      <div class="card-body flex-row items-center gap-4 p-5">
        <span
          aria-hidden="true"
          class="flex size-16 shrink-0 flex-col items-center justify-center rounded-box bg-base-200 leading-tight font-semibold text-primary"
        >
          <span class="text-xs uppercase">{EventTime.month(@event.starts_at)}</span>
          <span class="font-heading text-2xl font-extrabold">{EventTime.day(@event.starts_at)}</span>
        </span>
        <span class="flex min-w-0 flex-col">
          <span
            :if={@event.state == :cancelled}
            id={"event-card-cancelled-#{@event.id}"}
            class="badge badge-warning self-start font-semibold"
          >
            Cancelled
          </span>
          <span class="card-title text-lg break-words">{@event.title}</span>
          <span class="text-muted">{EventTime.range(@event.starts_at, @event.ends_at)}</span>
          <span class="text-muted">{@event.venue.name}</span>
        </span>
      </div>
    </.link>
    """
  end

  @doc """
  Renders a Talk's length as a badge.
  """
  attr :id, :string, required: true
  attr :talk, :map, required: true

  def length_badge(assigns) do
    ~H"""
    <span id={@id} class="badge badge-soft badge-primary self-start font-semibold whitespace-nowrap">
      {length_label(@talk.length)}
    </span>
    """
  end

  defp length_label(:lightning), do: "Lightning, 10 min"
  defp length_label(:full), do: "Full, 25 min"

  @doc """
  Renders Speakers as comma-separated names. A guest with a link is linked unless `linked` is false.
  """
  attr :id, :string, required: true
  attr :speakers, :list, required: true
  attr :linked, :boolean, default: true
  attr :class, :any, default: nil

  def speakers(assigns) do
    entries =
      for {speaker, index} <- Enum.with_index(assigns.speakers) do
        %{
          name: Speaker.display_name(speaker),
          href: link_href(speaker, assigns.linked),
          separator?: index > 0
        }
      end

    assigns = assign(assigns, :entries, entries)

    ~H"""
    <span id={@id} class={@class}><span :for={entry <- @entries}><span :if={entry.separator?}>, </span><a
      :if={entry.href}
      href={entry.href}
      rel="noopener noreferrer"
      class="font-semibold"
    >{entry.name}</a><span :if={!entry.href}>{entry.name}</span></span></span>
    """
  end

  defp link_href(%Speaker{link_url: "https://" <> _ = url}, true), do: url
  defp link_href(%Speaker{}, _linked), do: nil

  @doc """
  Renders a Talk as a card linking to its page, with its Event.
  """
  attr :talk, :map, required: true

  def talk_card(assigns) do
    assigns = assign(assigns, :video_id, Talk.youtube_id(assigns.talk.video_url))

    ~H"""
    <.link
      id={"talk-card-#{@talk.id}"}
      navigate={~p"/talks/#{@talk.id}"}
      class="card card-border border-base-300 bg-white text-base-content transition-shadow hover:text-base-content hover:shadow-md"
    >
      <figure :if={@video_id} class="aspect-video">
        <img
          id={"talk-card-thumbnail-#{@talk.id}"}
          src={"https://i.ytimg.com/vi/#{@video_id}/mqdefault.jpg"}
          alt={"Video thumbnail for #{@talk.title}"}
          width="320"
          height="180"
          loading="lazy"
          referrerpolicy="no-referrer"
          class="size-full object-cover"
        />
      </figure>
      <div class="card-body gap-2 p-5">
        <.length_badge id={"talk-card-length-#{@talk.id}"} talk={@talk} />
        <span class="card-title text-lg break-words">{@talk.title}</span>
        <.speakers
          id={"talk-card-speakers-#{@talk.id}"}
          speakers={@talk.speakers}
          linked={false}
          class="font-semibold"
        />
        <span class="text-sm text-muted">
          {@talk.event.title}, {EventTime.date(@talk.event.starts_at)}
        </span>
      </div>
    </.link>
    """
  end

  @doc """
  Renders the RSVP panel for an Event.

  A closed Event shows the totals and the Member's fixed answer. An open one shows the answer
  buttons to a signed-in Member and a sign-in prompt to a visitor.
  """
  attr :open?, :boolean, required: true
  attr :signed_in?, :boolean, required: true
  attr :state, :atom, values: [nil, :going, :maybe, :not_going], required: true
  attr :totals, :map, required: true
  attr :event_id, :integer, default: nil
  attr :preview, :list, default: nil, doc: "Going Visible Members, or nil to show no preview"
  attr :class, :any, default: nil

  def rsvp_panel(assigns) do
    ~H"""
    <section
      id="rsvp-panel"
      aria-labelledby="rsvp-heading"
      class={["card bg-primary text-primary-content", @class]}
    >
      <div class="card-body gap-4 p-7">
        <h2 id="rsvp-heading" class="card-title text-2xl">
          {if @open?, do: "Are you coming?", else: "RSVPs"}
        </h2>
        <%= cond do %>
          <% !@open? -> %>
            <p id="rsvp-closed" class="font-semibold">RSVPs are not open</p>
            <p :if={@state} id="rsvp-answer">Your answer: {answer_label(@state)}</p>
          <% @signed_in? -> %>
            <div role="group" aria-label="Your RSVP" class="flex flex-wrap gap-2">
              <button
                :for={
                  {state, id} <- [
                    going: "rsvp-going",
                    maybe: "rsvp-maybe",
                    not_going: "rsvp-not-going"
                  ]
                }
                id={id}
                type="button"
                phx-click="rsvp"
                phx-value-state={state}
                aria-pressed={to_string(@state == state)}
                class={[
                  "btn min-h-11 rounded-full border-2 border-primary-content font-semibold focus-visible:outline-primary-content",
                  if(@state == state,
                    do: "bg-primary-content text-primary",
                    else: "bg-transparent text-primary-content hover:bg-primary-content/15"
                  )
                ]}
              >
                {answer_label(state)}
              </button>
            </div>
            <p id="rsvp-note" class="text-sm">Free. RSVPs close when the Event starts.</p>
          <% true -> %>
            <.link
              id="rsvp-sign-in"
              navigate={~p"/sign-in"}
              class="btn min-h-11 self-start rounded-full bg-primary-content font-semibold text-primary focus-visible:outline-primary-content"
            >
              Sign in to RSVP
            </.link>
        <% end %>
        <p id="rsvp-totals" class="border-t border-primary-content/30 pt-4">
          {@totals.going} going, {@totals.maybe} maybe
        </p>
        <div :if={@preview} id="attendee-preview" class="flex flex-col gap-2">
          <p :if={@preview == []} class="text-sm">No one to show yet.</p>
          <ul :if={@preview != []} class="flex flex-col gap-1">
            <li :for={member <- @preview} id={"preview-attendee-#{member.id}"}>
              {member.display_name}
            </li>
          </ul>
          <.link
            navigate={~p"/events/#{@event_id}" <> "#attendee-list"}
            class="inline-flex min-h-11 items-center font-semibold text-primary-content underline"
          >
            See who is coming
          </.link>
        </div>
      </div>
    </section>
    """
  end

  defp answer_label(:going), do: "Going"
  defp answer_label(:maybe), do: "Maybe"
  defp answer_label(:not_going), do: "Not going"
end

defmodule ElixirMelbourneWeb.EventComponents do
  @moduledoc """
  Components shared by the public Event pages.
  """

  use ElixirMelbourneWeb, :html

  alias ElixirMelbourne.Events.MelbourneTime
  alias ElixirMelbourneWeb.EventTime

  @doc """
  Renders an Event as a card linking to its page.
  """
  attr :event, :map, required: true

  def event_card(assigns) do
    assigns = assign(assigns, :local, MelbourneTime.to_local(assigns.event.starts_at))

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
          <span class="text-xs uppercase">{Calendar.strftime(@local, "%b")}</span>
          <span class="font-heading text-2xl font-extrabold">{@local.day}</span>
        </span>
        <span class="flex min-w-0 flex-col">
          <span class="card-title text-lg break-words">{@event.title}</span>
          <span class="text-muted">{EventTime.range(@event.starts_at, @event.ends_at)}</span>
          <span class="text-muted">{@event.venue.name}</span>
        </span>
      </div>
    </.link>
    """
  end
end

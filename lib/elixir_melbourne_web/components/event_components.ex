defmodule ElixirMelbourneWeb.EventComponents do
  @moduledoc """
  Components shared by the public Event pages.
  """

  use ElixirMelbourneWeb, :html

  alias ElixirMelbourne.Events.Speaker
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
    ~H"""
    <.link
      id={"talk-card-#{@talk.id}"}
      navigate={~p"/talks/#{@talk.id}"}
      class="card card-border border-base-300 bg-white text-base-content transition-shadow hover:text-base-content hover:shadow-md"
    >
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
end

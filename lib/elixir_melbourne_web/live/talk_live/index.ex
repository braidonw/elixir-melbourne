defmodule ElixirMelbourneWeb.TalkLive.Index do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents

  alias ElixirMelbourne.Events

  @impl true
  def mount(_params, _session, socket) do
    talks = Events.list_archive_talks()

    {:ok,
     socket
     |> assign(:page_title, "Talks")
     |> assign(:talks_empty?, talks == [])
     |> stream(:talks, talks, dom_id: &"talk-card-#{&1.id}")}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="flex flex-col gap-8">
        <h1 class="text-4xl sm:text-5xl">Talks</h1>
        <p :if={@talks_empty?} id="no-talks" class="text-muted">
          No Talks have been published yet.
        </p>
        <div id="talks-list" phx-update="stream" class="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          <.talk_card :for={{_id, talk} <- @streams.talks} talk={talk} />
        </div>
      </div>
    </Layouts.app>
    """
  end
end

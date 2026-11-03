defmodule ElixirMelbourneWeb.CoHost.ProposalLive.Index do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents, only: [length_badge: 1]
  import ElixirMelbourneWeb.ProposalComponents

  alias ElixirMelbourne.Proposals

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Proposals")
     |> stream(:proposals, Proposals.list_proposals(socket.assigns.current_scope))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:proposals} />
      <section class="flex flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">Proposals</h1>
        <div class="overflow-x-auto">
          <.table id="proposals" rows={@streams.proposals}>
            <:col :let={{_id, proposal}} label="Title">
              <.link
                id={"proposal-link-#{proposal.id}"}
                navigate={~p"/co-host/proposals/#{proposal.id}"}
                class="font-semibold"
              >
                {proposal.title}
              </.link>
            </:col>
            <:col :let={{_id, proposal}} label="Author">{proposal.member.display_name}</:col>
            <:col :let={{_id, proposal}} label="Length">
              <.length_badge id={"proposal-length-#{proposal.id}"} talk={proposal} />
            </:col>
            <:col :let={{_id, proposal}} label="State">
              <.state_badge id={"proposal-state-#{proposal.id}"} proposal={proposal} />
            </:col>
          </.table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

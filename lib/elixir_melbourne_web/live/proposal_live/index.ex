defmodule ElixirMelbourneWeb.ProposalLive.Index do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents, only: [length_badge: 1]
  import ElixirMelbourneWeb.ProposalComponents

  alias ElixirMelbourne.Proposals

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "My proposals")
     |> stream(:proposals, Proposals.list_my_proposals(socket.assigns.current_scope))}
  end

  @impl true
  def handle_event("withdraw", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    proposal = Proposals.get_my_proposal!(scope, id)

    case Proposals.withdraw_proposal(scope, proposal) do
      {:ok, withdrawn} ->
        {:noreply, stream_insert(socket, :proposals, withdrawn)}

      {:error, :invalid_transition} ->
        {:noreply,
         socket
         |> put_flash(:error, "That Proposal has moved on. Reload to see its state.")
         |> stream(:proposals, Proposals.list_my_proposals(scope), reset: true)}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-3xl flex-col gap-6">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <h1 class="text-4xl sm:text-5xl">My proposals</h1>
          <.link id="new-proposal" navigate={~p"/propose"} class="btn btn-primary">
            Propose a talk
          </.link>
        </div>
        <ul id="proposals" phx-update="stream" class="flex flex-col gap-4">
          <li id="no-proposals" class="hidden text-muted only:block">
            You have not proposed a talk yet. <.link navigate={~p"/propose"} class="font-semibold">Propose one</.link>.
          </li>
          <li
            :for={{id, proposal} <- @streams.proposals}
            id={id}
            class="card card-border border-base-300 bg-white"
          >
            <div class="card-body gap-3 p-5">
              <div class="flex flex-wrap gap-2">
                <.state_badge id={"proposal-state-#{proposal.id}"} proposal={proposal} />
                <.length_badge id={"proposal-length-#{proposal.id}"} talk={proposal} />
              </div>
              <h2 class="card-title text-xl break-words">{proposal.title}</h2>
              <p class="whitespace-pre-line">{proposal.abstract}</p>
              <.link
                :if={proposal.state == :scheduled && proposal.talk_id}
                id={"proposal-talk-#{proposal.id}"}
                navigate={~p"/talks/#{proposal.talk_id}"}
                class="inline-flex min-h-11 items-center font-semibold"
              >
                See your Talk
              </.link>
              <div
                :if={
                  proposal.state in [:submitted, :accepted] ||
                    (proposal.state == :scheduled && !proposal.talk_id)
                }
                class="card-actions"
              >
                <.link
                  :if={proposal.state == :submitted}
                  id={"edit-proposal-#{proposal.id}"}
                  navigate={~p"/proposals/#{proposal.id}/edit"}
                  class="btn btn-outline"
                >
                  Edit
                </.link>
                <button
                  id={"withdraw-proposal-#{proposal.id}"}
                  type="button"
                  phx-click="withdraw"
                  phx-value-id={proposal.id}
                  data-confirm="Withdraw this Proposal?"
                  class="btn btn-outline btn-error"
                >
                  Withdraw
                </button>
              </div>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end

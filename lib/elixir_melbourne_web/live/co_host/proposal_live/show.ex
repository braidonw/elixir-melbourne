defmodule ElixirMelbourneWeb.CoHost.ProposalLive.Show do
  use ElixirMelbourneWeb, :live_view

  import ElixirMelbourneWeb.EventComponents, only: [length_badge: 1]
  import ElixirMelbourneWeb.ProposalComponents

  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Proposals
  alias ElixirMelbourne.Proposals.Proposal
  alias ElixirMelbourneWeb.EventTime
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    proposal = Proposals.get_proposal!(socket.assigns.current_scope, id)

    {:ok,
     socket
     |> assign(:page_title, proposal.title)
     |> assign_proposal(proposal)}
  end

  defp assign_proposal(socket, proposal) do
    socket
    |> assign(:proposal, proposal)
    |> assign(:form, to_form(Proposals.change_notes(proposal), as: :proposal))
    |> assign(:events, schedulable_events(proposal))
    |> assign(:schedule_form, to_form(%{}, as: :schedule))
  end

  defp schedulable_events(%Proposal{state: :accepted}), do: Events.list_schedulable_events()

  defp schedulable_events(%Proposal{state: :scheduled, talk_id: nil}),
    do: Events.list_schedulable_events()

  defp schedulable_events(%Proposal{state: state})
       when state in [:submitted, :declined, :withdrawn, :scheduled],
       do: []

  defp reload(socket) do
    %{current_scope: scope, proposal: proposal} = socket.assigns
    assign_proposal(socket, Proposals.get_proposal!(scope, proposal.id))
  end

  @impl true
  def handle_event("save_notes", %{"proposal" => params}, socket) do
    %{current_scope: scope, proposal: proposal} = socket.assigns

    case Proposals.update_notes(scope, proposal, params) do
      {:ok, _proposal} ->
        {:noreply, socket |> reload() |> put_flash(:info, "Notes saved.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset, as: :proposal))}

      {:error, :not_co_host} ->
        {:noreply, MemberAuth.refuse_not_co_host(socket)}

      {:error, :own_proposal} ->
        {:noreply, refuse_own_proposal(socket)}
    end
  end

  def handle_event("accept", _params, socket) do
    %{current_scope: scope, proposal: proposal} = socket.assigns
    {:noreply, transition(socket, Proposals.accept_proposal(scope, proposal))}
  end

  def handle_event("decline", _params, socket) do
    %{current_scope: scope, proposal: proposal} = socket.assigns
    {:noreply, transition(socket, Proposals.decline_proposal(scope, proposal))}
  end

  def handle_event("schedule", %{"schedule" => %{"event_id" => event_id}}, socket) do
    %{current_scope: scope, proposal: proposal} = socket.assigns
    event = Events.get_event!(scope, event_id)

    case Proposals.schedule_proposal(scope, proposal, event) do
      {:ok, _proposal} ->
        {:noreply, socket |> reload() |> put_flash(:info, "Scheduled into #{event.title}.")}

      {:error, :event_not_open} ->
        {:noreply,
         socket
         |> reload()
         |> put_flash(:error, "That Event is no longer open. Choose another.")}

      {:error, reason} when reason in [:invalid_transition, :not_co_host, :own_proposal] ->
        {:noreply, transition(socket, {:error, reason})}
    end
  end

  defp transition(socket, {:ok, _proposal}), do: reload(socket)

  defp transition(socket, {:error, :invalid_transition}) do
    socket
    |> reload()
    |> put_flash(:error, "That Proposal has moved on. Reload to see its state.")
  end

  defp transition(socket, {:error, :not_co_host}), do: MemberAuth.refuse_not_co_host(socket)
  defp transition(socket, {:error, :own_proposal}), do: refuse_own_proposal(socket)

  defp refuse_own_proposal(socket) do
    socket
    |> put_flash(:error, "You cannot review your own Proposal.")
    |> push_navigate(to: ~p"/co-host/proposals")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:proposals} />
      <article class="flex max-w-3xl flex-col items-start gap-6">
        <.link
          id="proposals-link"
          navigate={~p"/co-host/proposals"}
          class="inline-flex min-h-11 items-center font-medium"
        >
          <.icon name="hero-arrow-left" class="me-1 size-4" /> Proposals
        </.link>
        <div class="flex flex-col items-start gap-3">
          <div class="flex flex-wrap gap-2">
            <.state_badge id="proposal-state" proposal={@proposal} />
            <.length_badge id="proposal-length" talk={@proposal} />
          </div>
          <h1 id="proposal-title" class="text-4xl break-words sm:text-5xl">{@proposal.title}</h1>
          <p id="proposal-author" class="text-xl text-muted">
            {@proposal.member.display_name}, {@proposal.member.email}
          </p>
        </div>
        <p id="proposal-abstract" class="max-w-prose text-lg whitespace-pre-line">
          {@proposal.abstract}
        </p>
        <div class="flex flex-wrap gap-3">
          <button
            :if={@proposal.state == :submitted}
            id="accept-proposal"
            type="button"
            phx-click="accept"
            class="btn btn-primary"
          >
            Accept
          </button>
          <button
            :if={
              @proposal.state in [:submitted, :accepted] ||
                (@proposal.state == :scheduled && !@proposal.talk_id)
            }
            id="decline-proposal"
            type="button"
            phx-click="decline"
            data-confirm="Decline this Proposal?"
            class="btn btn-outline btn-error"
          >
            Decline
          </button>
        </div>
        <section
          :if={@proposal.state == :scheduled && @proposal.talk_id}
          id="proposal-scheduled"
          class="flex flex-col gap-2"
        >
          <p>This Proposal is scheduled.</p>
          <.link
            id="proposal-talk-link"
            navigate={~p"/talks/#{@proposal.talk_id}"}
            class="inline-flex min-h-11 items-center font-semibold"
          >
            See its Talk
          </.link>
        </section>
        <section
          :if={@proposal.state == :accepted || (@proposal.state == :scheduled && !@proposal.talk_id)}
          aria-labelledby="schedule-heading"
          class="flex w-full flex-col gap-2"
        >
          <h2 id="schedule-heading" class="text-xl">Schedule</h2>
          <.form :if={@events != []} for={@schedule_form} id="schedule-form" phx-submit="schedule">
            <.input
              field={@schedule_form[:event_id]}
              type="select"
              label="Event"
              options={Enum.map(@events, &{"#{&1.title}, #{EventTime.date(&1.starts_at)}", &1.id})}
            />
            <button
              id="schedule-proposal"
              type="submit"
              phx-disable-with="Scheduling..."
              class="btn btn-primary mt-2"
            >
              Schedule
            </button>
          </.form>
          <p :if={@events == []} id="no-open-events" class="text-muted">
            No open Events to schedule into.
          </p>
        </section>
        <section aria-labelledby="notes-heading" class="flex w-full flex-col gap-2">
          <h2 id="notes-heading" class="text-xl">Notes</h2>
          <p class="text-sm text-muted">Only Co-hosts can see these.</p>
          <.form for={@form} id="notes-form" phx-submit="save_notes">
            <.input field={@form[:notes]} type="textarea" label="Notes" rows="6" />
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary mt-4">
              Save notes
            </button>
          </.form>
        </section>
      </article>
    </Layouts.app>
    """
  end
end

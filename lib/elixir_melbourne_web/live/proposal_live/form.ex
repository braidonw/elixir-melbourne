defmodule ElixirMelbourneWeb.ProposalLive.Form do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Proposals
  alias ElixirMelbourne.Proposals.Proposal

  @impl true
  def mount(params, _session, socket) do
    {:ok,
     socket
     |> assign(:length_options, Talk.length_options())
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    proposal = %Proposal{}

    socket
    |> assign(:page_title, "Propose a talk")
    |> assign(:proposal, proposal)
    |> assign(:form, to_form(Proposals.change_proposal(proposal)))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    case Proposals.get_my_proposal!(socket.assigns.current_scope, id) do
      %Proposal{state: :submitted} = proposal ->
        socket
        |> assign(:page_title, "Edit Proposal")
        |> assign(:proposal, proposal)
        |> assign(:form, to_form(Proposals.change_proposal(proposal)))

      %Proposal{state: state} when state in [:accepted, :declined, :withdrawn, :scheduled] ->
        socket
        |> put_flash(:error, "Only Submitted Proposals can be edited.")
        |> push_navigate(to: ~p"/proposals")
    end
  end

  @impl true
  def handle_event("validate", %{"proposal" => params}, socket) do
    changeset = Proposals.change_proposal(socket.assigns.proposal, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"proposal" => params}, socket) do
    save(socket, socket.assigns.live_action, params)
  end

  defp save(socket, :new, params) do
    case Proposals.create_proposal(socket.assigns.current_scope, params) do
      {:ok, _proposal} ->
        {:noreply, saved(socket, "Proposal submitted.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save(socket, :edit, params) do
    %{current_scope: scope, proposal: proposal} = socket.assigns

    case Proposals.update_proposal(scope, proposal, params) do
      {:ok, _proposal} ->
        {:noreply, saved(socket, "Proposal updated.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}

      {:error, :invalid_transition} ->
        {:noreply,
         socket
         |> put_flash(:error, "That Proposal has moved on. Reload to see its state.")
         |> push_navigate(to: ~p"/proposals")}
    end
  end

  defp saved(socket, message) do
    socket
    |> put_flash(:info, message)
    |> push_navigate(to: ~p"/proposals")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col gap-6">
        <div class="flex flex-col gap-1">
          <.link
            id="my-proposals-link"
            navigate={~p"/proposals"}
            class="inline-flex min-h-11 items-center font-medium"
          >
            My proposals
          </.link>
          <h1 class="text-4xl sm:text-5xl">{@page_title}</h1>
        </div>
        <.form for={@form} id="proposal-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:title]} type="text" label="Title" />
          <.input field={@form[:abstract]} type="textarea" label="Abstract" rows="8" />
          <.input
            field={@form[:length]}
            type="select"
            label="Length"
            prompt="Choose a length"
            options={@length_options}
          />
          <p class="mt-2 text-sm text-muted">
            Only you and the Co-hosts can read your Proposal.
          </p>
          <div class="mt-6 flex flex-wrap gap-3">
            <button type="submit" phx-disable-with="Saving..." class="btn btn-primary">
              {if @live_action == :new, do: "Submit Proposal", else: "Save Proposal"}
            </button>
            <.link navigate={~p"/proposals"} class="btn btn-ghost">Cancel</.link>
          </div>
        </.form>
      </section>
    </Layouts.app>
    """
  end
end

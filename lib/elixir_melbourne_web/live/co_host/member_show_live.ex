defmodule ElixirMelbourneWeb.CoHost.MemberShowLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourneWeb.MemberAuth

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    member = Accounts.get_member!(id)

    {:ok,
     socket
     |> assign(:page_title, member.display_name)
     |> assign(:member, member)}
  end

  @impl true
  def handle_event("grant", _params, socket) do
    case Accounts.grant_co_host(socket.assigns.current_scope, socket.assigns.member) do
      {:ok, member} ->
        {:noreply, assign(socket, :member, member)}

      {:error, :not_co_host} ->
        {:noreply, refuse(socket)}
    end
  end

  def handle_event("revoke", _params, socket) do
    %{current_scope: scope, member: member} = socket.assigns

    case Accounts.revoke_co_host(scope, member) do
      {:ok, {member, tokens}} ->
        MemberAuth.disconnect_sessions(tokens)
        {:noreply, after_revoke(socket, member)}

      {:error, :not_co_host} ->
        {:noreply, refuse(socket)}
    end
  end

  defp after_revoke(socket, member) do
    if member.id == socket.assigns.current_scope.member.id do
      socket
      |> put_flash(:info, "You are no longer a Co-host.")
      |> push_navigate(to: ~p"/")
    else
      assign(socket, :member, member)
    end
  end

  defp refuse(socket) do
    socket
    |> put_flash(:error, "Only Co-hosts can open that page.")
    |> push_navigate(to: ~p"/")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col items-start gap-6">
        <.link navigate={~p"/co-host/members"} class="inline-flex min-h-11 items-center font-medium">
          <.icon name="hero-arrow-left" class="me-1 size-4" /> Members
        </.link>
        <div class="flex flex-wrap items-center gap-3">
          <h1 id="member-name" class="text-4xl sm:text-5xl">{@member.display_name}</h1>
          <span
            :if={@member.co_host}
            id="co-host-badge"
            class="badge border-0 bg-accent-light font-semibold"
          >
            Co-host
          </span>
        </div>
        <dl class="flex flex-col gap-1">
          <dt class="text-sm font-medium text-muted">Email</dt>
          <dd id="member-email">{@member.email}</dd>
          <dt :if={@member.github_url} class="mt-3 text-sm font-medium text-muted">GitHub</dt>
          <dd :if={@member.github_url}>
            <a id="member-github" href={@member.github_url} rel="noopener noreferrer">
              {@member.github_url}
            </a>
          </dd>
        </dl>
        <button
          :if={@member.co_host}
          id="revoke-co-host"
          type="button"
          phx-click="revoke"
          data-confirm={"Remove Co-host from #{@member.display_name}?"}
          class="btn btn-outline btn-error"
        >
          Remove Co-host
        </button>
        <button
          :if={!@member.co_host}
          id="grant-co-host"
          type="button"
          phx-click="grant"
          class="btn btn-primary"
        >
          Make Co-host
        </button>
      </section>
    </Layouts.app>
    """
  end
end

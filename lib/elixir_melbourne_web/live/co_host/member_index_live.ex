defmodule ElixirMelbourneWeb.CoHost.MemberIndexLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Members")
     |> stream(:members, Accounts.list_members())}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <Layouts.co_host_nav active={:members} />
      <section class="flex flex-col gap-6">
        <h1 class="text-4xl sm:text-5xl">Members</h1>
        <div class="overflow-x-auto">
          <.table id="members" rows={@streams.members}>
            <:col :let={{_id, member}} label="Name">
              <div class="flex flex-wrap items-center gap-2">
                <.link navigate={~p"/co-host/members/#{member.id}"} class="font-semibold">
                  {member.display_name}
                </.link>
                <span
                  :if={member.co_host}
                  id={"co-host-badge-#{member.id}"}
                  class="badge border-0 bg-accent-light font-semibold whitespace-nowrap"
                >
                  Co-host
                </span>
              </div>
            </:col>
            <:col :let={{_id, member}} label="Email">{member.email}</:col>
          </.table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

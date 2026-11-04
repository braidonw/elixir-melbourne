defmodule ElixirMelbourneWeb.MemberDirectoryLive do
  use ElixirMelbourneWeb, :live_view

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member

  @filters [
    {:hiring, "Hiring"},
    {:looking_for_work, "Looking for work"},
    {:happy_to_mentor, "Happy to mentor"},
    {:open_to_speaking, "Open to speaking"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Members", filters: @filters)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    status = parse_status(params["status"])
    members = Accounts.list_directory_members(socket.assigns.current_scope, status)

    {:noreply,
     socket
     |> assign(status: status, member_count: length(members))
     |> stream(:members, members, dom_id: &"directory-member-#{&1.id}", reset: true)}
  end

  defp parse_status("hiring"), do: :hiring
  defp parse_status("looking_for_work"), do: :looking_for_work
  defp parse_status("happy_to_mentor"), do: :happy_to_mentor
  defp parse_status("open_to_speaking"), do: :open_to_speaking
  defp parse_status(_other), do: nil

  defp links(member) do
    [
      {"GitHub", member.github_url},
      {"LinkedIn", member.linkedin_url},
      {"Bluesky or Mastodon", member.social_url},
      {"Website", member.website_url}
    ]
    |> Enum.filter(fn {_label, url} -> url end)
  end

  defp role_and_company(%{role: role, company: company}) do
    case Enum.reject([role, company], &is_nil/1) do
      [] -> nil
      [role_or_company] -> role_or_company
      [role, company] -> "#{role} at #{company}"
    end
  end

  defp count_label(1), do: "1 Member"
  defp count_label(count), do: "#{count} Members"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex flex-col gap-6">
        <div class="flex flex-col gap-2">
          <h1 class="text-4xl sm:text-5xl">Members</h1>
          <p class="max-w-2xl text-xl text-muted">
            Members who have chosen to show their profile to other Members.
          </p>
        </div>
        <nav id="status-filter" aria-label="Filter by Status" class="flex flex-wrap gap-2">
          <.link
            id="status-filter-all"
            patch={~p"/members"}
            aria-current={is_nil(@status) && "true"}
            class={["btn min-h-11", (is_nil(@status) && "btn-primary") || "btn-outline"]}
          >
            Everyone
          </.link>
          <.link
            :for={{status, label} <- @filters}
            id={"status-filter-#{status}"}
            patch={~p"/members?#{[status: status]}"}
            aria-current={@status == status && "true"}
            class={["btn min-h-11", (@status == status && "btn-primary") || "btn-outline"]}
          >
            {label}
          </.link>
        </nav>
        <p id="directory-count" class="font-semibold">{count_label(@member_count)}</p>
        <p :if={@member_count == 0 and is_nil(@status)} id="directory-empty" class="text-muted">
          No Members to show yet.
        </p>
        <p :if={@member_count == 0 and @status} id="directory-empty" class="text-muted">
          No Members with that Status yet.
        </p>
        <ul
          id="directory-members"
          phx-update="stream"
          class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3"
        >
          <li
            :for={{dom_id, member} <- @streams.members}
            id={dom_id}
            class="card card-border border-base-300 bg-white"
          >
            <div class="card-body gap-3 px-5 py-4">
              <div class="flex flex-col gap-1">
                <h2 class="text-xl font-semibold break-words">{member.display_name}</h2>
                <p :if={role_and_company(member)} class="text-muted break-words">
                  {role_and_company(member)}
                </p>
              </div>
              <div :if={Member.status_labels(member) != []} class="flex flex-wrap gap-2">
                <span
                  :for={label <- Member.status_labels(member)}
                  class="badge badge-soft badge-primary font-semibold"
                >
                  {label}
                </span>
              </div>
              <div :if={links(member) != []} class="flex flex-wrap gap-x-4">
                <a
                  :for={{label, url} <- links(member)}
                  href={url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="link inline-flex min-h-11 items-center font-semibold"
                >
                  {label}
                </a>
              </div>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end
end

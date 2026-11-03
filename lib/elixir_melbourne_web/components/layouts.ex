defmodule ElixirMelbourneWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use ElixirMelbourneWeb, :html

  alias ElixirMelbourne.Accounts.Scope

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders the site shell: header with navigation, the page content and the footer.
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="flex min-h-screen flex-col">
      <div class="border-b border-base-300">
        <header class="navbar mx-auto max-w-6xl flex-wrap gap-x-8 gap-y-3 px-6 py-4">
          <a href={~p"/"} class="flex items-center gap-2.5 text-base-content">
            <.logo_mark />
            <span class="font-heading text-xl font-extrabold tracking-tight">Elixir Melbourne</span>
          </a>
          <nav id="desktop-nav" aria-label="Main" class="hidden md:block md:flex-1">
            <ul class="menu menu-horizontal -ms-3 p-0 text-base">
              <.nav_links current_scope={@current_scope} />
            </ul>
          </nav>
          <a
            :if={!@current_scope}
            id="desktop-sign-in"
            href={~p"/sign-in"}
            class="btn btn-neutral hidden md:inline-flex"
          >
            Sign in
          </a>
          <div :if={@current_scope} class="hidden max-w-full min-w-0 items-center gap-3 md:flex">
            <.link
              id="current-member"
              navigate={~p"/profile"}
              title={@current_scope.member.display_name}
              class="max-w-64 min-w-0 truncate font-medium"
            >
              {@current_scope.member.display_name}
            </.link>
            <.link id="desktop-sign-out" href={~p"/sign-out"} method="delete" class="btn btn-neutral">
              Sign out
            </.link>
          </div>
          <nav aria-label="Main" class="ml-auto md:hidden">
            <details
              id="mobile-menu"
              class="dropdown dropdown-end"
              phx-mounted={JS.ignore_attributes(["open"])}
            >
              <summary
                aria-label="Menu"
                class="btn btn-ghost btn-square min-h-11 min-w-11 list-none focus-visible:outline-2 focus-visible:outline-solid focus-visible:outline-primary [&::-webkit-details-marker]:hidden"
              >
                <.icon name="hero-bars-3" class="size-6" />
              </summary>
              <ul
                id="mobile-menu-panel"
                class="dropdown-content menu z-50 mt-2 w-64 rounded-box bg-base-100 p-2 text-base shadow-lg"
              >
                <.nav_links current_scope={@current_scope} />
                <.nav_link :if={!@current_scope} href={~p"/sign-in"}>Sign in</.nav_link>
                <li :if={@current_scope} class="menu-title mt-1 border-t border-base-300 pt-3">
                  <span
                    id="current-member-mobile"
                    title={@current_scope.member.display_name}
                    class="block truncate font-medium text-base-content"
                  >
                    {@current_scope.member.display_name}
                  </span>
                </li>
                <.nav_link :if={@current_scope} id="mobile-profile" href={~p"/profile"}>
                  Profile
                </.nav_link>
                <.nav_link :if={@current_scope} id="mobile-my-proposals" href={~p"/proposals"}>
                  My proposals
                </.nav_link>
                <.nav_link :if={@current_scope} href={~p"/sign-out"} method="delete">
                  Sign out
                </.nav_link>
              </ul>
            </details>
          </nav>
        </header>
      </div>

      <main class="mx-auto w-full max-w-6xl flex-1 px-6 py-12">
        {render_slot(@inner_block)}
      </main>

      <div class="border-t border-base-300">
        <footer class="footer mx-auto max-w-6xl px-6 py-6">
          <nav aria-label="Footer" class="flex flex-wrap gap-x-6">
            <.footer_link href={~p"/code-of-conduct"}>Code of conduct</.footer_link>
            <.footer_link href={~p"/calendar"}>Calendar feed</.footer_link>
          </nav>
        </footer>
      </div>
    </div>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Renders the tabs shared by every Co-host page.
  """
  attr :active, :atom, required: true, values: [:events, :venues, :members, :proposals]

  def co_host_nav(assigns) do
    ~H"""
    <nav aria-label="Co-host" class="tabs tabs-border mb-8">
      <.link
        navigate={~p"/co-host/events"}
        class={["tab min-h-11", @active == :events && "tab-active"]}
      >
        Events
      </.link>
      <.link
        navigate={~p"/co-host/venues"}
        class={["tab min-h-11", @active == :venues && "tab-active"]}
      >
        Venues
      </.link>
      <.link
        navigate={~p"/co-host/members"}
        class={["tab min-h-11", @active == :members && "tab-active"]}
      >
        Members
      </.link>
      <.link
        navigate={~p"/co-host/proposals"}
        class={["tab min-h-11", @active == :proposals && "tab-active"]}
      >
        Proposals
      </.link>
    </nav>
    """
  end

  attr :current_scope, :map, default: nil

  defp nav_links(assigns) do
    ~H"""
    <.nav_link href={~p"/events"}>Events</.nav_link>
    <.nav_link href={~p"/talks"}>Talks</.nav_link>
    <.nav_link href={~p"/members"}>Members</.nav_link>
    <.nav_link href={~p"/propose"}>Propose a talk</.nav_link>
    <.nav_link :if={Scope.co_host?(@current_scope)} href={~p"/co-host/events"}>Co-host</.nav_link>
    """
  end

  attr :id, :string, default: nil
  attr :href, :string, required: true
  attr :method, :string, default: "get"
  slot :inner_block, required: true

  defp nav_link(assigns) do
    ~H"""
    <li>
      <.link
        id={@id}
        href={@href}
        method={@method}
        class="flex min-h-11 items-center font-medium focus-visible:outline-2 focus-visible:outline-solid focus-visible:outline-primary"
      >
        {render_slot(@inner_block)}
      </.link>
    </li>
    """
  end

  attr :href, :string, required: true
  slot :inner_block, required: true

  defp footer_link(assigns) do
    ~H"""
    <a href={@href} class="link link-hover inline-flex min-h-11 items-center font-medium">
      {render_slot(@inner_block)}
    </a>
    """
  end

  defp logo_mark(assigns) do
    ~H"""
    <svg width="28" height="34" viewBox="0 0 28 34" aria-hidden="true">
      <path d="M14 1C8 9 2 15 2 22a12 12 0 0 0 24 0C26 15 20 9 14 1z" fill="#5B2E91" />
      <path
        d="M10 20c0 4 2 7 6 8"
        stroke="#F2A65A"
        stroke-width="2.5"
        fill="none"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end

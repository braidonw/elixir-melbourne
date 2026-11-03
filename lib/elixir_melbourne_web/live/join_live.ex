defmodule ElixirMelbourneWeb.JoinLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    home_url = url(~p"/")

    qr_svg =
      home_url
      |> EQRCode.encode(:m)
      |> EQRCode.svg(
        viewbox: true,
        color: "#000000",
        background_color: "#FFFFFF",
        class: "block size-full"
      )

    {:ok,
     socket
     |> assign(:page_title, "Join")
     |> assign(:home_url, home_url)
     |> assign(:qr_svg, qr_svg)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex flex-col items-center gap-6 text-center">
        <h1 class="text-4xl sm:text-5xl">Join Elixir Melbourne</h1>
        <div
          id="join-qr"
          role="img"
          aria-label={"QR code for #{@home_url}"}
          class="card aspect-square w-[min(100%,max(16rem,calc(100vh-28rem)))] bg-white p-4 shadow-sm sm:p-6"
        >
          {Phoenix.HTML.raw(@qr_svg)}
        </div>
        <p id="join-url" class="font-mono text-lg break-all sm:text-2xl">{@home_url}</p>
        <p class="text-lg">Sign in with GitHub and RSVP to the next Event.</p>
      </section>
    </Layouts.app>
    """
  end
end

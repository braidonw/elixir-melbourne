defmodule ElixirMelbourneWeb.CalendarLive do
  use ElixirMelbourneWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    feed_url = url(~p"/calendar.ics")
    %{webcal: webcal_url, google: google_url} = subscribe_urls(feed_url)

    {:ok,
     socket
     |> assign(:page_title, "Calendar")
     |> assign(:feed_url, feed_url)
     |> assign(:webcal_url, webcal_url)
     |> assign(:google_url, google_url)}
  end

  @doc """
  The webcal and Google Calendar subscribe links for an https feed URL, without its default port.
  """
  @spec subscribe_urls(String.t()) :: %{webcal: String.t(), google: String.t()}
  def subscribe_urls(feed_url) do
    uri = URI.parse(feed_url)
    port = if uri.port == URI.default_port(uri.scheme), do: nil, else: uri.port
    webcal = URI.to_string(%URI{uri | scheme: "webcal", port: port})

    %{
      webcal: webcal,
      google: "https://calendar.google.com/calendar/r?cid=" <> URI.encode_www_form(webcal)
    }
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="flex max-w-2xl flex-col items-start gap-6">
        <h1 class="text-4xl sm:text-5xl">Calendar</h1>
        <p class="text-xl text-muted">
          Subscribe once and every Event shows up in your calendar app, with changes and cancellations kept up to date.
        </p>
        <div class="flex flex-wrap gap-3">
          <a id="subscribe-webcal" href={@webcal_url} class="btn btn-primary">
            <.icon name="hero-calendar-days" class="size-5" /> Subscribe
          </a>
          <a
            id="subscribe-google"
            href={@google_url}
            rel="noopener noreferrer"
            class="btn btn-outline"
          >
            Add to Google Calendar
          </a>
        </div>
        <div class="flex w-full flex-col gap-2">
          <p>Or copy the feed address into your calendar app.</p>
          <p
            id="calendar-feed-url"
            class="rounded-box border border-base-300 bg-white p-4 font-mono break-all select-all"
          >
            {@feed_url}
          </p>
        </div>
      </section>
    </Layouts.app>
    """
  end
end

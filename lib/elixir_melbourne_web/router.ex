defmodule ElixirMelbourneWeb.Router do
  use ElixirMelbourneWeb, :router

  import ElixirMelbourneWeb.MemberAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ElixirMelbourneWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_member
  end

  scope "/", ElixirMelbourneWeb do
    get "/calendar.ics", CalendarController, :feed
    get "/events/:id/calendar.ics", CalendarController, :event
    post "/unsubscribe", UnsubscribeController, :create
  end

  scope "/", ElixirMelbourneWeb do
    pipe_through :browser

    live_session :default, on_mount: [{ElixirMelbourneWeb.MemberAuth, :mount_current_scope}] do
      live "/", HomeLive
      live "/events", EventLive.Index
      live "/events/:slug", EventLive.Show
      live "/talks", TalkLive.Index
      live "/talks/:id", TalkLive.Show
      live "/code-of-conduct", CodeOfConductLive
      live "/join", JoinLive
      live "/calendar", CalendarLive
      live "/sign-in/link", MagicLinkLive
      live "/sign-up/github", GitHubSignUpLive
      live "/unsubscribe", UnsubscribeLive
    end

    live_session :guest,
      on_mount: [
        {ElixirMelbourneWeb.MemberAuth, :mount_current_scope},
        {ElixirMelbourneWeb.MemberAuth, :redirect_if_authenticated}
      ] do
      live "/sign-in", SignInLive
      live "/sign-up", SignUpLive
    end

    live_session :co_host,
      on_mount: [
        {ElixirMelbourneWeb.MemberAuth, :require_authenticated},
        {ElixirMelbourneWeb.MemberAuth, :require_co_host}
      ] do
      live "/co-host/events", CoHost.EventLive.Index
      live "/co-host/events/new", CoHost.EventLive.Form, :new
      live "/co-host/events/:id", CoHost.EventLive.Show
      live "/co-host/events/:id/edit", CoHost.EventLive.Form, :edit
      live "/co-host/events/:event_id/talks/new", CoHost.TalkLive.Form, :new
      live "/co-host/talks/:id/edit", CoHost.TalkLive.Form, :edit
      live "/co-host/venues", CoHost.VenueLive.Index
      live "/co-host/venues/new", CoHost.VenueLive.Form, :new
      live "/co-host/venues/:id/edit", CoHost.VenueLive.Form, :edit
      live "/co-host/members", CoHost.MemberIndexLive
      live "/co-host/members/:id", CoHost.MemberShowLive
      live "/co-host/proposals", CoHost.ProposalLive.Index
      live "/co-host/proposals/:id", CoHost.ProposalLive.Show
    end

    get "/auth/github", GitHubAuthController, :request
    get "/auth/github/callback", GitHubAuthController, :callback
    post "/sign-up/github", GitHubAuthController, :create
    post "/sign-in", MemberSessionController, :create
    delete "/sign-out", MemberSessionController, :delete
  end

  scope "/", ElixirMelbourneWeb do
    pipe_through [:browser, :require_authenticated_member]

    live_session :member, on_mount: [{ElixirMelbourneWeb.MemberAuth, :require_authenticated}] do
      live "/profile", ProfileLive
      live "/members", MemberDirectoryLive
      live "/talks/:id/edit", TalkLive.Edit
      live "/propose", ProposalLive.Form, :new
      live "/proposals", ProposalLive.Index
      live "/proposals/:id/edit", ProposalLive.Form, :edit
    end

    delete "/account", AccountController, :delete
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:elixir_melbourne, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: ElixirMelbourneWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end

# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :elixir_melbourne, :scopes,
  member: [
    default: true,
    module: ElixirMelbourne.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:member, :id],
    schema_key: :member_id,
    schema_type: :id,
    schema_table: :members,
    test_data_fixture: ElixirMelbourne.AccountsFixtures,
    test_setup_helper: :register_and_log_in_member
  ]

config :elixir, :time_zone_database, Tz.TimeZoneDatabase

config :phoenix, :filter_parameters, ["password", "token"]

config :elixir_melbourne, :github_client, ElixirMelbourne.GitHub.Client

config :elixir_melbourne,
  ecto_repos: [ElixirMelbourne.Repo],
  generators: [timestamp_type: :utc_datetime]

config :elixir_melbourne, ElixirMelbourne.Repo, default_transaction_mode: :immediate

config :elixir_melbourne, Oban,
  engine: Oban.Engines.Lite,
  repo: ElixirMelbourne.Repo,
  queues: [default: 10, mailers: 10],
  pruner: [max_age: {7, :days}],
  lifeline: [],
  crontab: [
    {"0 9 * * *", ElixirMelbourne.Events.EmailWorker,
     args: %{"email" => "reminder_sweep"}, timezone: "Australia/Melbourne", unique: [period: 3600]}
  ]

# Configure the endpoint
config :elixir_melbourne, ElixirMelbourneWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ElixirMelbourneWeb.ErrorHTML, json: ElixirMelbourneWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: ElixirMelbourne.PubSub,
  live_view: [signing_salt: "aLhn4Z9g"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :elixir_melbourne, ElixirMelbourne.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  elixir_melbourne: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.0",
  elixir_melbourne: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

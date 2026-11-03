import Config

# Configure your database
config :elixir_melbourne, ElixirMelbourne.Repo,
  database: Path.expand("../elixir_melbourne_test.db", __DIR__),
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :elixir_melbourne, ElixirMelbourneWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "Ui1pDyexSDMJF/bxHO1OXjVEglMN0uSiBKdPq6N0TOQg70blA0YtlYcmNmopAl3w",
  server: false

config :elixir_melbourne, Oban, testing: :manual

config :elixir_melbourne, :github_client, ElixirMelbourne.GitHubMock

config :elixir_melbourne,
  github_req_options: [plug: {Req.Test, ElixirMelbourne.GitHub.Client}]

# In test we don't send emails
config :elixir_melbourne, ElixirMelbourne.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(ElixirMelbourne.Repo, :manual)

Application.put_env(:elixir_melbourne, :github_oauth,
  client_id: "test-client-id",
  client_secret: "test-client-secret"
)

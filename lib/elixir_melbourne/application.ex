defmodule ElixirMelbourne.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ElixirMelbourneWeb.Telemetry,
      ElixirMelbourne.Repo,
      {DNSCluster, query: Application.get_env(:elixir_melbourne, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: ElixirMelbourne.PubSub},
      # Start a worker by calling: ElixirMelbourne.Worker.start_link(arg)
      # {ElixirMelbourne.Worker, arg},
      # Start to serve requests, typically the last entry
      ElixirMelbourneWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: ElixirMelbourne.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    ElixirMelbourneWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end

defmodule ElixirMelbourneWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. SQLite allows a single
  writer, so tests that write to the database stay `async: false`.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint ElixirMelbourneWeb.Endpoint

      use ElixirMelbourneWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import ElixirMelbourneWeb.ConnCase
      import Mox
      use Oban.Testing, repo: ElixirMelbourne.Repo, engine: Oban.Engines.Lite

      setup :verify_on_exit!
    end
  end

  setup tags do
    ElixirMelbourne.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  @doc """
  Setup helper that registers and logs in a Member.

      setup :register_and_log_in_member

  It stores the logged in connection and the Member in the test context.
  """
  def register_and_log_in_member(%{conn: conn}) do
    member = ElixirMelbourne.AccountsFixtures.member_fixture()
    %{conn: log_in_member(conn, member), member: member}
  end

  @doc """
  Logs the given `member` into the `conn` and returns the updated `conn`.
  """
  def log_in_member(conn, member) do
    token = ElixirMelbourne.Accounts.generate_member_session_token(member)

    conn
    |> Phoenix.ConnTest.init_test_session(%{})
    |> Plug.Conn.put_session(:member_token, token)
  end
end

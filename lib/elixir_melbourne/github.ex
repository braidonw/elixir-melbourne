defmodule ElixirMelbourne.GitHub do
  @moduledoc """
  The GitHub OAuth boundary. The implementation is chosen by the `:github_client` config.
  """

  @type email :: %{email: String.t(), verified: boolean(), primary: boolean()}
  @type identity :: %{
          id: integer(),
          login: String.t(),
          name: String.t() | nil,
          html_url: String.t(),
          emails: [email()]
        }

  @callback fetch_identity(code :: String.t(), redirect_uri :: String.t()) ::
              {:ok, identity()} | {:error, term()}

  @doc """
  Builds the GitHub authorization URL that starts the sign-in.
  """
  @spec authorize_url(String.t(), String.t()) :: String.t()
  def authorize_url(state, redirect_uri) do
    query =
      URI.encode_query(
        client_id: oauth_credential!(:client_id),
        redirect_uri: redirect_uri,
        scope: "user:email",
        state: state
      )

    "https://github.com/login/oauth/authorize?" <> query
  end

  @doc false
  def oauth_credential!(key) do
    case :elixir_melbourne |> Application.fetch_env!(:github_oauth) |> Keyword.get(key) do
      nil ->
        raise "GitHub OAuth #{key} is not set. Set GITHUB_CLIENT_ID and GITHUB_CLIENT_SECRET."

      value ->
        value
    end
  end
end

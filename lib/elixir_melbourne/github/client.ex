defmodule ElixirMelbourne.GitHub.Client do
  @moduledoc """
  Talks to GitHub with Req. Returns GitHub's data unfiltered.
  """

  @behaviour ElixirMelbourne.GitHub

  alias ElixirMelbourne.GitHub

  @token_url "https://github.com/login/oauth/access_token"
  @user_url "https://api.github.com/user"
  @emails_url "https://api.github.com/user/emails"

  @impl true
  def fetch_identity(code, redirect_uri) do
    with {:ok, token} <- fetch_token(code, redirect_uri),
         {:ok, user} <- get_json(@user_url, token),
         {:ok, emails} <- get_json(@emails_url, token) do
      {:ok, build_identity(user, emails)}
    end
  end

  defp fetch_token(code, redirect_uri) do
    response =
      Req.post(
        request_options(
          url: @token_url,
          headers: [accept: "application/json"],
          json: %{
            client_id: GitHub.oauth_credential!(:client_id),
            client_secret: GitHub.oauth_credential!(:client_secret),
            code: code,
            redirect_uri: redirect_uri
          }
        )
      )

    case response do
      {:ok, %Req.Response{body: %{"access_token" => token}}} ->
        {:ok, token}

      {:ok, %Req.Response{} = response} ->
        {:error, {:token_exchange, response.status, response.body}}

      {:error, exception} ->
        {:error, exception}
    end
  end

  defp get_json(url, token) do
    response =
      Req.get(
        request_options(
          url: url,
          auth: {:bearer, token},
          headers: [accept: "application/vnd.github+json"]
        )
      )

    case response do
      {:ok, %Req.Response{status: 200, body: body}} -> {:ok, body}
      {:ok, %Req.Response{status: status}} -> {:error, {:http_status, url, status}}
      {:error, exception} -> {:error, exception}
    end
  end

  defp request_options(options) do
    options
    |> Keyword.merge(
      receive_timeout: 5_000,
      connect_options: [timeout: 5_000],
      retry: false
    )
    |> Keyword.merge(Application.get_env(:elixir_melbourne, :github_req_options, []))
  end

  defp build_identity(user, emails) do
    %{
      id: user["id"],
      login: user["login"],
      name: user["name"],
      html_url: user["html_url"],
      emails:
        for email <- emails do
          %{
            email: email["email"],
            verified: email["verified"] == true,
            primary: email["primary"] == true
          }
        end
    }
  end
end

defmodule ElixirMelbourne.GitHub.ClientTest do
  use ExUnit.Case, async: true

  alias ElixirMelbourne.GitHub.Client

  @redirect_uri "https://example.com/auth/github/callback"

  defp stub_github(opts \\ []) do
    token_response = Keyword.get(opts, :token, %{"access_token" => "gho_token"})
    user_status = Keyword.get(opts, :user_status, 200)

    Req.Test.stub(Client, fn conn ->
      case conn.request_path do
        "/login/oauth/access_token" ->
          {:ok, body, conn} = Plug.Conn.read_body(conn)
          send(self(), {:token_request, Jason.decode!(body)})
          Req.Test.json(conn, token_response)

        "/user" ->
          send(self(), {:user_authorization, Plug.Conn.get_req_header(conn, "authorization")})

          conn
          |> Plug.Conn.put_status(user_status)
          |> Req.Test.json(%{
            "id" => 1001,
            "login" => "octocat",
            "name" => nil,
            "html_url" => "https://github.com/octocat"
          })

        "/user/emails" ->
          Req.Test.json(conn, [
            %{"email" => "octo@example.com", "verified" => true, "primary" => true},
            %{"email" => "old@example.com", "verified" => false, "primary" => false}
          ])
      end
    end)
  end

  test "returns GitHub's identity and emails unfiltered" do
    stub_github()

    assert Client.fetch_identity("the-code", @redirect_uri) ==
             {:ok,
              %{
                id: 1001,
                login: "octocat",
                name: nil,
                html_url: "https://github.com/octocat",
                emails: [
                  %{email: "octo@example.com", verified: true, primary: true},
                  %{email: "old@example.com", verified: false, primary: false}
                ]
              }}

    assert_received {:token_request,
                     %{
                       "code" => "the-code",
                       "redirect_uri" => @redirect_uri,
                       "client_id" => "test-client-id",
                       "client_secret" => "test-client-secret"
                     }}

    assert_received {:user_authorization, ["Bearer gho_token"]}
  end

  test "returns an error when GitHub rejects the code with a 200 body" do
    stub_github(token: %{"error" => "bad_verification_code"})

    assert {:error, {:token_exchange, 200, %{"error" => "bad_verification_code"}}} =
             Client.fetch_identity("bad", @redirect_uri)
  end

  test "returns an error when the user request is not a 200" do
    stub_github(user_status: 401)

    assert {:error, {:http_status, "https://api.github.com/user", 401}} =
             Client.fetch_identity("the-code", @redirect_uri)
  end

  test "returns an error when GitHub is unreachable" do
    Req.Test.stub(Client, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, %Req.TransportError{reason: :econnrefused}} =
             Client.fetch_identity("the-code", @redirect_uri)
  end
end

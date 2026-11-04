defmodule ElixirMelbourne.Accounts.SignInEmailWorker do
  @moduledoc false

  use Oban.Worker, queue: :mailers, max_attempts: 5, unique: [period: 60, keys: [:member_id]]
  use ElixirMelbourneWeb, :verified_routes

  import Swoosh.Email, except: [new: 0, new: 1]

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Mailer

  @doc """
  Enqueues one sign-in email to a Member. Repeats within a minute are dropped.
  """
  @spec enqueue!(integer()) :: Oban.Job.t()
  def enqueue!(member_id) do
    %{"member_id" => member_id}
    |> new()
    |> Oban.insert!()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"member_id" => member_id}}) do
    case Accounts.get_member!(member_id) do
      %Member{left_at: nil} = member ->
        token = Accounts.generate_magic_link_token(member)
        member |> sign_in_email(token) |> Mailer.deliver()

      %Member{} ->
        {:cancel, :member_left}
    end
  end

  defp sign_in_email(%Member{} = member, token) do
    Swoosh.Email.new()
    |> to(member.email)
    |> from(Mailer.from())
    |> subject("Your Elixir Melbourne sign-in link")
    |> text_body("""
    Use this link to sign in to Elixir Melbourne:

    #{url(~p"/sign-in/link?#{[token: token]}")}

    The link works once and expires in #{Accounts.magic_link_validity_in_minutes()} minutes. If you did not ask for it, ignore this email.
    """)
  end
end

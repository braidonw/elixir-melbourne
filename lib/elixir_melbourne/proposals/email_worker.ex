defmodule ElixirMelbourne.Proposals.EmailWorker do
  @moduledoc false

  use Oban.Worker, queue: :mailers, max_attempts: 5
  use ElixirMelbourneWeb, :verified_routes

  import Swoosh.Email, except: [new: 0, new: 1]

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Mailer
  alias ElixirMelbourne.Proposals.Proposal
  alias ElixirMelbourne.Repo

  @doc """
  Enqueues one email about a Proposal to one Member. Call it inside the transaction that changed the Proposal.
  """
  @spec enqueue!(:submitted | :accepted, Proposal.t(), integer()) :: Oban.Job.t()
  def enqueue!(email, %Proposal{id: proposal_id}, member_id)
      when email in [:submitted, :accepted] do
    %{"email" => Atom.to_string(email), "proposal_id" => proposal_id, "member_id" => member_id}
    |> new()
    |> Oban.insert!()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: args} = job) do
    %{"email" => email, "proposal_id" => proposal_id, "member_id" => member_id} = args
    proposal = Proposal |> Repo.get!(proposal_id) |> Repo.preload(:member)
    recipient = Accounts.get_member!(member_id)

    deliver(email, proposal, recipient, job)
  end

  defp deliver(
         "submitted",
         %Proposal{state: :submitted} = proposal,
         %Member{co_host: true} = recipient,
         job
       ) do
    recipient |> submitted_email(proposal) |> send_email(job)
  end

  defp deliver("submitted", %Proposal{state: :submitted}, %Member{co_host: false}, _job) do
    {:cancel, :not_co_host}
  end

  defp deliver("submitted", %Proposal{state: state}, _recipient, _job)
       when state in [:accepted, :declined, :withdrawn] do
    {:cancel, :not_submitted}
  end

  defp deliver("accepted", %Proposal{state: :accepted} = proposal, recipient, job) do
    recipient |> accepted_email(proposal) |> send_email(job)
  end

  defp deliver("accepted", %Proposal{state: state}, _recipient, _job)
       when state in [:submitted, :declined, :withdrawn] do
    {:cancel, :not_accepted}
  end

  defp send_email(email, job) do
    email
    |> put_provider_option(:idempotency_key, "oban-job-#{job.id}")
    |> Mailer.deliver()
  end

  defp submitted_email(recipient, proposal) do
    %Proposal{member: author, title: title, abstract: abstract, length: talk_length} = proposal

    recipient
    |> base_email()
    |> subject("New talk proposal: #{single_line(title)}")
    |> text_body("""
    #{author.display_name} proposed a talk.

    Length: #{talk_length}
    Title: #{title}

    #{abstract}

    Read it and add notes: #{url(~p"/co-host/proposals/#{proposal.id}")}
    """)
  end

  defp accepted_email(recipient, proposal) do
    recipient
    |> base_email()
    |> subject("Your talk proposal was accepted")
    |> text_body("""
    Your talk proposal "#{proposal.title}" was accepted.

    A Co-host will schedule it into an Event. You can see where it stands at #{url(~p"/proposals")}
    """)
  end

  defp base_email(recipient) do
    Swoosh.Email.new()
    |> to({recipient.display_name, recipient.email})
    |> from(Mailer.from())
  end

  defp single_line(text), do: String.replace(text, ~r/\s+/, " ")
end

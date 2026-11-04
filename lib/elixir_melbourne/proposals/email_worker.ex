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
  alias ElixirMelbourneWeb.EventTime

  @doc """
  Enqueues one email about a Proposal to one Member. Call it inside the transaction that changed the Proposal.
  """
  @spec enqueue!(:submitted | :accepted | :scheduled, Proposal.t(), integer()) :: Oban.Job.t()
  def enqueue!(email, %Proposal{} = proposal, member_id)
      when email in [:submitted, :accepted, :scheduled] do
    email |> job_args(proposal, member_id) |> new() |> Oban.insert!()
  end

  defp job_args(:scheduled, %Proposal{id: proposal_id, talk_id: talk_id}, member_id) do
    %{
      "email" => "scheduled",
      "proposal_id" => proposal_id,
      "member_id" => member_id,
      "talk_id" => talk_id
    }
  end

  defp job_args(email, %Proposal{id: proposal_id}, member_id) do
    %{"email" => Atom.to_string(email), "proposal_id" => proposal_id, "member_id" => member_id}
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: args} = job) do
    %{"email" => email, "proposal_id" => proposal_id, "member_id" => member_id} = args

    case Repo.get(Proposal, proposal_id) do
      %Proposal{} = proposal ->
        deliver(
          email,
          Repo.preload(proposal, :member),
          Accounts.get_member!(member_id),
          job
        )

      nil ->
        {:cancel, :proposal_gone}
    end
  end

  defp deliver(_email, _proposal, %Member{left_at: %DateTime{}}, _job),
    do: {:cancel, :member_left}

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
       when state in [:accepted, :declined, :withdrawn, :scheduled] do
    {:cancel, :not_submitted}
  end

  defp deliver("accepted", %Proposal{state: :accepted} = proposal, recipient, job) do
    recipient |> accepted_email(proposal) |> send_email(job)
  end

  defp deliver("accepted", %Proposal{state: state}, _recipient, _job)
       when state in [:submitted, :declined, :withdrawn, :scheduled] do
    {:cancel, :not_accepted}
  end

  defp deliver(
         "scheduled",
         %Proposal{state: :scheduled, talk_id: talk_id} = proposal,
         recipient,
         %Oban.Job{args: %{"talk_id" => talk_id}} = job
       )
       when is_integer(talk_id) do
    proposal = Repo.preload(proposal, talk: [:event, :speakers])

    if Enum.any?(proposal.talk.speakers, &(&1.member_id == recipient.id)) do
      recipient |> scheduled_email(proposal) |> send_email(job)
    else
      {:cancel, :not_speaker}
    end
  end

  defp deliver("scheduled", %Proposal{state: :scheduled, talk_id: talk_id}, _recipient, _job)
       when is_integer(talk_id) do
    {:cancel, :talk_changed}
  end

  defp deliver("scheduled", %Proposal{state: :scheduled, talk_id: nil}, _recipient, _job) do
    {:cancel, :talk_removed}
  end

  defp deliver("scheduled", %Proposal{state: state}, _recipient, _job)
       when state in [:submitted, :accepted, :declined, :withdrawn] do
    {:cancel, :not_scheduled}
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

  defp scheduled_email(recipient, proposal) do
    %Proposal{title: title, talk: %{id: talk_id, event: event}} = proposal

    recipient
    |> base_email()
    |> subject("Your talk is scheduled: #{single_line(title)}")
    |> text_body("""
    Your talk "#{title}" is scheduled for #{event.title} on #{EventTime.moment(event.starts_at)}.

    See your talk: #{url(~p"/talks/#{talk_id}")}
    Add your video and slides later: #{url(~p"/talks/#{talk_id}/edit")}
    """)
  end

  defp base_email(recipient) do
    Swoosh.Email.new()
    |> to(recipient.email)
    |> from(Mailer.from())
  end

  defp single_line(text), do: String.replace(text, ~r/\s+/, " ")
end

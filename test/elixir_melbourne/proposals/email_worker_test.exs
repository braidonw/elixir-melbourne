defmodule ElixirMelbourne.Proposals.EmailWorkerTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ElixirMelbourne.ProposalsFixtures
  import Swoosh.TestAssertions

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Proposals.EmailWorker

  setup do
    author = member_fixture(%{display_name: "Ada Lovelace"})
    co_host = member_fixture(%{co_host: true})
    %{author: author, co_host: co_host}
  end

  defp args(email, proposal, member) do
    %{"email" => email, "proposal_id" => proposal.id, "member_id" => member.id}
  end

  test "emails a Co-host about a Submitted Proposal", ctx do
    proposal =
      proposal_fixture(ctx.author, %{
        title: "Why GenServers",
        abstract: "A tour.",
        length: :lightning
      })

    assert {:ok, _} = perform_job(EmailWorker, args("submitted", proposal, ctx.co_host))

    assert_email_sent(fn email ->
      assert email.to == [{"", ctx.co_host.email}]
      assert email.from == {"Elixir Melbourne", "hello@elixir.melbourne"}
      assert email.subject == "New talk proposal: Why GenServers"
      assert email.text_body =~ "Ada Lovelace"
      assert email.text_body =~ "lightning"
      assert email.text_body =~ "A tour."
      assert email.text_body =~ "/co-host/proposals/#{proposal.id}"
      assert email.provider_options[:idempotency_key] =~ "oban-job-"
    end)
  end

  test "keeps a title with a line break on one subject line", ctx do
    proposal = proposal_fixture(ctx.author, %{title: "Two\r\nBcc: x@example.com"})

    assert {:ok, _} = perform_job(EmailWorker, args("submitted", proposal, ctx.co_host))

    assert_email_sent(fn email ->
      assert email.subject == "New talk proposal: Two Bcc: x@example.com"
    end)
  end

  test "emails the author when the Proposal is Accepted and never includes notes", ctx do
    proposal = proposal_fixture(ctx.author, %{state: :accepted, notes: "distinct-secret-notes"})

    assert {:ok, _} = perform_job(EmailWorker, args("accepted", proposal, ctx.author))

    assert_email_sent(fn email ->
      refute email.text_body =~ "distinct-secret-notes"
      assert email.to == [{"", ctx.author.email}]
      assert email.subject == "Your talk proposal was accepted"
      assert email.text_body =~ proposal.title
      assert email.text_body =~ "/proposals"
      assert email.text_body =~ "schedule"
    end)
  end

  test "cancels a submitted email for a revoked Co-host and sends nothing", ctx do
    proposal = proposal_fixture(ctx.author)
    revoked = member_fixture()

    assert {:cancel, :not_co_host} =
             perform_job(EmailWorker, args("submitted", proposal, revoked))

    assert_no_email_sent()
  end

  test "cancels a submitted email once the Proposal is no longer Submitted", ctx do
    for state <- [:accepted, :declined, :withdrawn, :scheduled] do
      proposal = proposal_fixture(ctx.author, %{state: state})

      assert {:cancel, :not_submitted} =
               perform_job(EmailWorker, args("submitted", proposal, ctx.co_host))
    end

    assert_no_email_sent()
  end

  test "cancels an accepted email once the Proposal is no longer Accepted", ctx do
    for state <- [:submitted, :declined, :withdrawn, :scheduled] do
      proposal = proposal_fixture(ctx.author, %{state: state})

      assert {:cancel, :not_accepted} =
               perform_job(EmailWorker, args("accepted", proposal, ctx.author))
    end

    assert_no_email_sent()
  end

  describe "scheduled email" do
    defp scheduled_args(proposal, member, talk_id \\ nil) do
      "scheduled"
      |> args(proposal, member)
      |> Map.put("talk_id", talk_id || proposal.talk_id)
    end

    defp speaker_talk(event, member) do
      talk_fixture(event, %{speakers: [%ElixirMelbourne.Events.Speaker{member_id: member.id}]})
    end

    test "goes to the author's bare address, names the Event and links the Talk", ctx do
      event = event_fixture(%{title: "November meetup"})
      talk = speaker_talk(event, ctx.author)

      proposal =
        proposal_fixture(ctx.author, %{
          state: :scheduled,
          talk_id: talk.id,
          title: "Why\r\nGenServers"
        })

      assert {:ok, _} = perform_job(EmailWorker, scheduled_args(proposal, ctx.author))

      assert_email_sent(fn email ->
        assert email.to == [{"", ctx.author.email}]
        assert email.from == {"Elixir Melbourne", "hello@elixir.melbourne"}
        assert email.subject == "Your talk is scheduled: Why GenServers"
        assert email.text_body =~ "November meetup"
        assert email.text_body =~ "/talks/#{talk.id}\n"
        assert email.text_body =~ "/talks/#{talk.id}/edit"
        assert email.provider_options[:idempotency_key] =~ "oban-job-"
      end)
    end

    test "cancels once the Proposal is no longer Scheduled", ctx do
      for state <- [:submitted, :accepted, :declined, :withdrawn] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:cancel, :not_scheduled} =
                 perform_job(EmailWorker, scheduled_args(proposal, ctx.author, 1))
      end

      assert_no_email_sent()
    end

    test "cancels when the Talk was removed", ctx do
      proposal = proposal_fixture(ctx.author, %{state: :scheduled})

      assert {:cancel, :talk_removed} =
               perform_job(EmailWorker, scheduled_args(proposal, ctx.author, 1))

      assert_no_email_sent()
    end

    test "cancels when the Proposal now links a different Talk", ctx do
      event = event_fixture()
      first = speaker_talk(event, ctx.author)
      second = speaker_talk(event, ctx.author)
      proposal = proposal_fixture(ctx.author, %{state: :scheduled, talk_id: second.id})

      assert {:cancel, :talk_changed} =
               perform_job(EmailWorker, scheduled_args(proposal, ctx.author, first.id))

      assert_no_email_sent()
    end

    test "cancels when the recipient is no longer a linked Speaker on the Talk", ctx do
      talk = talk_fixture(event_fixture())
      proposal = proposal_fixture(ctx.author, %{state: :scheduled, talk_id: talk.id})

      assert {:cancel, :not_speaker} =
               perform_job(EmailWorker, scheduled_args(proposal, ctx.author))

      assert_no_email_sent()
    end
  end

  test "crashes on an unknown email kind", ctx do
    proposal = proposal_fixture(ctx.author)

    assert_raise FunctionClauseError, fn ->
      perform_job(EmailWorker, args("bogus", proposal, ctx.author))
    end
  end

  describe "Former Members" do
    test "cancels for a Proposal that was deleted", ctx do
      proposal = proposal_fixture(ctx.author)
      args = args("accepted", proposal, ctx.author)
      Repo.delete!(proposal)

      assert {:cancel, :proposal_gone} = perform_job(EmailWorker, args)
      assert_no_email_sent()
    end

    test "cancels when the recipient has left", ctx do
      proposal = proposal_fixture(ctx.author)
      {:ok, _} = Accounts.leave(Scope.for_member(ctx.co_host))

      assert {:cancel, :member_left} =
               perform_job(EmailWorker, args("submitted", proposal, ctx.co_host))

      assert_no_email_sent()
    end
  end
end

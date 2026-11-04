defmodule ElixirMelbourne.ProposalsTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ElixirMelbourne.ProposalsFixtures

  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Talk
  alias ElixirMelbourne.Proposals
  alias ElixirMelbourne.Proposals.EmailWorker
  alias ElixirMelbourne.Proposals.Proposal

  setup do
    author = member_fixture()
    co_host = member_fixture(%{co_host: true})

    %{
      author: author,
      author_scope: Scope.for_member(author),
      co_host: co_host,
      co_host_scope: Scope.for_member(co_host),
      other_scope: Scope.for_member(member_fixture())
    }
  end

  defp attrs(overrides \\ %{}) do
    Map.merge(
      %{"title" => "Why GenServers", "abstract" => "A tour.", "length" => "lightning"},
      overrides
    )
  end

  defp enqueued_member_ids do
    for job <- all_enqueued(worker: EmailWorker), do: job.args["member_id"]
  end

  describe "create_proposal/2" do
    test "creates a Submitted Proposal for the author", %{author: author, author_scope: scope} do
      assert {:ok, %Proposal{} = proposal} = Proposals.create_proposal(scope, attrs())

      assert proposal.state == :submitted
      assert proposal.member_id == author.id
      assert proposal.length == :lightning
      assert proposal.notes == nil
    end

    test "enqueues one email per Co-host and none for a plain Member", ctx do
      second = member_fixture(%{co_host: true})

      assert {:ok, proposal} = Proposals.create_proposal(ctx.author_scope, attrs())

      jobs = all_enqueued(worker: EmailWorker)

      assert Enum.sort(Enum.map(jobs, & &1.args["member_id"])) ==
               Enum.sort([ctx.co_host.id, second.id])

      assert Enum.all?(jobs, fn job ->
               job.args["email"] == "submitted" and job.args["proposal_id"] == proposal.id
             end)
    end

    test "does not email a Co-host author", ctx do
      assert {:ok, _} = Proposals.create_proposal(ctx.co_host_scope, attrs())
      refute_enqueued(worker: EmailWorker)
    end

    test "ignores state, notes and member_id in author attrs", ctx do
      forged = attrs(%{"state" => "accepted", "notes" => "secret", "member_id" => ctx.co_host.id})

      assert {:ok, proposal} = Proposals.create_proposal(ctx.author_scope, forged)

      assert proposal.state == :submitted
      assert proposal.notes == nil
      assert proposal.member_id == ctx.author.id
    end

    test "returns the changeset and enqueues nothing for invalid attrs", ctx do
      assert {:error, changeset} =
               Proposals.create_proposal(
                 ctx.author_scope,
                 attrs(%{"title" => "", "length" => ""})
               )

      assert %{title: ["can't be blank"], length: ["can't be blank"]} = errors_on(changeset)
      refute_enqueued(worker: EmailWorker)
    end

    test "rejects a title over 120 and an abstract over 5000 characters", ctx do
      assert {:error, changeset} =
               Proposals.create_proposal(
                 ctx.author_scope,
                 attrs(%{
                   "title" => String.duplicate("a", 121),
                   "abstract" => String.duplicate("a", 5001)
                 })
               )

      assert %{title: [_], abstract: [_]} = errors_on(changeset)
    end
  end

  describe "update_proposal/3" do
    test "the author edits while Submitted and cannot change state, notes or author", ctx do
      proposal = proposal_fixture(ctx.author)
      forged = attrs(%{"title" => "New title", "state" => "accepted", "notes" => "x"})

      assert {:ok, updated} = Proposals.update_proposal(ctx.author_scope, proposal, forged)

      assert updated.title == "New title"
      assert updated.state == :submitted
      assert updated.notes == nil
    end

    test "is refused in every other state", ctx do
      for state <- [:accepted, :declined, :withdrawn, :scheduled] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:error, :invalid_transition} =
                 Proposals.update_proposal(
                   ctx.author_scope,
                   proposal,
                   attrs(%{"title" => "Nope"})
                 )

        assert Repo.reload!(proposal).title == proposal.title
      end
    end

    test "is refused for another Member and for a Co-host who is not the author", ctx do
      proposal = proposal_fixture(ctx.author)

      for scope <- [ctx.other_scope, ctx.co_host_scope] do
        assert {:error, :not_author} = Proposals.update_proposal(scope, proposal, attrs())
      end
    end

    test "uses the stored state, not the struct passed in", ctx do
      proposal = proposal_fixture(ctx.author)
      Repo.update_all(Proposal, set: [state: :declined])

      assert {:error, :invalid_transition} =
               Proposals.update_proposal(ctx.author_scope, proposal, attrs())
    end

    test "returns the changeset for invalid attrs", ctx do
      proposal = proposal_fixture(ctx.author)

      assert {:error, changeset} =
               Proposals.update_proposal(ctx.author_scope, proposal, attrs(%{"title" => ""}))

      assert %{title: ["can't be blank"]} = errors_on(changeset)
    end
  end

  describe "withdraw_proposal/2" do
    test "the author withdraws while Submitted or Accepted", ctx do
      for state <- [:submitted, :accepted] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:ok, %Proposal{state: :withdrawn}} =
                 Proposals.withdraw_proposal(ctx.author_scope, proposal)
      end
    end

    test "withdraws a Scheduled Proposal whose Talk was removed, not one with its Talk", ctx do
      removed = proposal_fixture(ctx.author, %{state: :scheduled})

      linked =
        proposal_fixture(ctx.author, %{
          state: :scheduled,
          talk_id: talk_fixture(event_fixture()).id
        })

      assert {:ok, %Proposal{state: :withdrawn}} =
               Proposals.withdraw_proposal(ctx.author_scope, removed)

      assert {:error, :invalid_transition} =
               Proposals.withdraw_proposal(ctx.author_scope, linked)
    end

    test "is refused while Declined or Withdrawn", ctx do
      for state <- [:declined, :withdrawn] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:error, :invalid_transition} =
                 Proposals.withdraw_proposal(ctx.author_scope, proposal)

        assert Repo.reload!(proposal).state == state
      end
    end

    test "is refused for another Member and for a Co-host who is not the author", ctx do
      proposal = proposal_fixture(ctx.author)

      for scope <- [ctx.other_scope, ctx.co_host_scope] do
        assert {:error, :not_author} = Proposals.withdraw_proposal(scope, proposal)
      end

      assert Repo.reload!(proposal).state == :submitted
    end
  end

  describe "accept_proposal/2" do
    test "accepts a Submitted Proposal and enqueues one email to the author", ctx do
      proposal = proposal_fixture(ctx.author)

      assert {:ok, %Proposal{state: :accepted}} =
               Proposals.accept_proposal(ctx.co_host_scope, proposal)

      assert enqueued_member_ids() == [ctx.author.id]
      assert [%{args: %{"email" => "accepted"}}] = all_enqueued(worker: EmailWorker)
    end

    test "a second accept is refused and sends nothing more", ctx do
      proposal = proposal_fixture(ctx.author)
      other_co_host = Scope.for_member(member_fixture(%{co_host: true}))

      assert {:ok, _} = Proposals.accept_proposal(ctx.co_host_scope, proposal)
      assert {:error, :invalid_transition} = Proposals.accept_proposal(other_co_host, proposal)

      assert length(all_enqueued(worker: EmailWorker)) == 1
    end

    test "is refused from every state but Submitted and enqueues nothing", ctx do
      for state <- [:accepted, :declined, :withdrawn, :scheduled] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:error, :invalid_transition} =
                 Proposals.accept_proposal(ctx.co_host_scope, proposal)
      end

      refute_enqueued(worker: EmailWorker)
    end

    test "is refused for a Member who is not a Co-host", ctx do
      proposal = proposal_fixture(ctx.author)

      for scope <- [ctx.other_scope, ctx.author_scope] do
        assert {:error, :not_co_host} = Proposals.accept_proposal(scope, proposal)
      end

      assert Repo.reload!(proposal).state == :submitted
      refute_enqueued(worker: EmailWorker)
    end
  end

  describe "decline_proposal/2" do
    test "declines a Submitted or Accepted Proposal and enqueues nothing", ctx do
      for state <- [:submitted, :accepted] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:ok, %Proposal{state: :declined}} =
                 Proposals.decline_proposal(ctx.co_host_scope, proposal)
      end

      refute_enqueued(worker: EmailWorker)
    end

    test "declines a Scheduled Proposal whose Talk was removed, not one with its Talk", ctx do
      removed = proposal_fixture(ctx.author, %{state: :scheduled})

      linked =
        proposal_fixture(ctx.author, %{
          state: :scheduled,
          talk_id: talk_fixture(event_fixture()).id
        })

      assert {:ok, %Proposal{state: :declined}} =
               Proposals.decline_proposal(ctx.co_host_scope, removed)

      assert {:error, :invalid_transition} =
               Proposals.decline_proposal(ctx.co_host_scope, linked)

      refute_enqueued(worker: EmailWorker)
    end

    test "is refused while Declined or Withdrawn", ctx do
      for state <- [:declined, :withdrawn] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:error, :invalid_transition} =
                 Proposals.decline_proposal(ctx.co_host_scope, proposal)
      end

      refute_enqueued(worker: EmailWorker)
    end

    test "is refused for a Member who is not a Co-host", ctx do
      proposal = proposal_fixture(ctx.author)

      assert {:error, :not_co_host} = Proposals.decline_proposal(ctx.author_scope, proposal)
      assert Repo.reload!(proposal).state == :submitted
    end
  end

  describe "schedule_proposal/3" do
    test "creates the Talk from an Accepted Proposal and emails the author once", ctx do
      event = event_fixture()

      proposal =
        proposal_fixture(ctx.author, %{
          state: :accepted,
          title: "Why GenServers",
          abstract: "A tour.",
          length: :lightning
        })

      assert {:ok, scheduled} = Proposals.schedule_proposal(ctx.co_host_scope, proposal, event)

      assert scheduled.state == :scheduled
      assert [talk] = Events.list_talks_for_event(event)
      assert scheduled.talk_id == talk.id
      assert {talk.title, talk.abstract, talk.length} == {"Why GenServers", "A tour.", :lightning}
      assert [%{member_id: member_id, name: nil}] = talk.speakers
      assert member_id == ctx.author.id

      assert [%{args: %{"email" => "scheduled", "member_id" => author_id, "talk_id" => job_talk}}] =
               all_enqueued(worker: EmailWorker)

      assert {author_id, job_talk} == {ctx.author.id, talk.id}
    end

    test "is refused in every other state and creates and enqueues nothing", ctx do
      event = event_fixture()

      for state <- [:submitted, :declined, :withdrawn] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:error, :invalid_transition} =
                 Proposals.schedule_proposal(ctx.co_host_scope, proposal, event)
      end

      assert Events.list_talks_for_event(event) == []
      refute_enqueued(worker: EmailWorker)
    end

    test "is refused for a Scheduled Proposal that still has its Talk", ctx do
      event = event_fixture()
      talk = talk_fixture(event)
      proposal = proposal_fixture(ctx.author, %{state: :scheduled, talk_id: talk.id})

      assert {:error, :invalid_transition} =
               Proposals.schedule_proposal(ctx.co_host_scope, proposal, event)

      assert [only] = Events.list_talks_for_event(event)
      assert only.id == talk.id
      refute_enqueued(worker: EmailWorker)
    end

    test "is refused for a Cancelled Event and one that has ended", ctx do
      ended_at = DateTime.add(DateTime.utc_now(:second), -1, :hour)

      events = [
        event_fixture(%{state: :cancelled}),
        event_fixture(%{
          state: :published,
          starts_at: DateTime.add(ended_at, -2, :hour),
          ends_at: ended_at
        })
      ]

      proposal = proposal_fixture(ctx.author, %{state: :accepted})

      for event <- events do
        assert {:error, :event_not_open} =
                 Proposals.schedule_proposal(ctx.co_host_scope, proposal, event)
      end

      assert Repo.reload!(proposal).state == :accepted
      assert Repo.aggregate(Talk, :count) == 0
      refute_enqueued(worker: EmailWorker)
    end

    test "is refused for a Member who is not a Co-host, the author included", ctx do
      event = event_fixture()
      proposal = proposal_fixture(ctx.author, %{state: :accepted})

      for scope <- [ctx.other_scope, ctx.author_scope] do
        assert {:error, :not_co_host} = Proposals.schedule_proposal(scope, proposal, event)
      end
    end

    test "is refused for a Co-host's own Proposal", ctx do
      own = proposal_fixture(ctx.co_host, %{state: :accepted})

      assert {:error, :own_proposal} =
               Proposals.schedule_proposal(ctx.co_host_scope, own, event_fixture())

      assert Repo.aggregate(Talk, :count) == 0
    end

    test "the author can no longer edit or withdraw it", ctx do
      proposal = proposal_fixture(ctx.author, %{state: :accepted})
      {:ok, scheduled} = Proposals.schedule_proposal(ctx.co_host_scope, proposal, event_fixture())

      assert {:error, :invalid_transition} =
               Proposals.update_proposal(ctx.author_scope, scheduled, attrs())

      assert {:error, :invalid_transition} =
               Proposals.withdraw_proposal(ctx.author_scope, scheduled)
    end

    test "removing the Talk keeps the Proposal Scheduled and it can be scheduled again", ctx do
      first = event_fixture()
      second = event_fixture()
      proposal = proposal_fixture(ctx.author, %{state: :accepted})
      {:ok, scheduled} = Proposals.schedule_proposal(ctx.co_host_scope, proposal, first)
      [talk] = Events.list_talks_for_event(first)

      assert {:ok, _} = Events.delete_talk(ctx.co_host_scope, talk)

      removed = Repo.reload!(scheduled)
      assert {removed.state, removed.talk_id} == {:scheduled, nil}

      assert {:ok, again} = Proposals.schedule_proposal(ctx.co_host_scope, removed, second)
      assert [new_talk] = Events.list_talks_for_event(second)
      assert again.talk_id == new_talk.id
      assert length(all_enqueued(worker: EmailWorker)) == 2
    end
  end

  describe "update_notes/3" do
    test "a Co-host sets notes in every state", ctx do
      for state <- [:submitted, :accepted, :declined, :withdrawn, :scheduled] do
        proposal = proposal_fixture(ctx.author, %{state: state})

        assert {:ok, updated} =
                 Proposals.update_notes(ctx.co_host_scope, proposal, %{"notes" => "Strong"})

        assert updated.notes == "Strong"
        assert updated.state == state
      end
    end

    test "is refused for a Member who is not a Co-host, the author included", ctx do
      proposal = proposal_fixture(ctx.author)

      for scope <- [ctx.other_scope, ctx.author_scope] do
        assert {:error, :not_co_host} = Proposals.update_notes(scope, proposal, %{"notes" => "x"})
      end

      assert Repo.reload!(proposal).notes == nil
    end

    test "rejects notes over 5000 characters", ctx do
      proposal = proposal_fixture(ctx.author)

      assert {:error, changeset} =
               Proposals.update_notes(ctx.co_host_scope, proposal, %{
                 "notes" => String.duplicate("a", 5001)
               })

      assert %{notes: [_]} = errors_on(changeset)
    end
  end

  describe "a Co-host's own Proposal" do
    test "cannot be accepted, declined or given notes by its author", ctx do
      own = proposal_fixture(ctx.co_host)

      assert {:error, :own_proposal} = Proposals.accept_proposal(ctx.co_host_scope, own)
      assert {:error, :own_proposal} = Proposals.decline_proposal(ctx.co_host_scope, own)

      assert {:error, :own_proposal} =
               Proposals.update_notes(ctx.co_host_scope, own, %{"notes" => "x"})

      stored = Repo.reload!(own)
      assert stored.state == :submitted
      assert stored.notes == nil
      refute_enqueued(worker: EmailWorker)
    end
  end

  describe "reads" do
    test "list_my_proposals/1 lists only the Member's own, newest first", ctx do
      first = proposal_fixture(ctx.author)
      second = proposal_fixture(ctx.author)
      proposal_fixture(ctx.co_host)

      assert Enum.map(Proposals.list_my_proposals(ctx.author_scope), & &1.id) ==
               [second.id, first.id]
    end

    test "get_my_proposal!/2 raises for another Member and for a Co-host who is not the author",
         ctx do
      proposal = proposal_fixture(ctx.author)

      assert Proposals.get_my_proposal!(ctx.author_scope, proposal.id).id == proposal.id

      for scope <- [ctx.other_scope, ctx.co_host_scope] do
        assert_raise Ecto.NoResultsError, fn ->
          Proposals.get_my_proposal!(scope, proposal.id)
        end
      end
    end

    test "list_proposals/1 and get_proposal!/2 give a Co-host others' Proposals with the author",
         ctx do
      first = proposal_fixture(ctx.author)
      second = proposal_fixture(ctx.author)

      assert Enum.map(Proposals.list_proposals(ctx.co_host_scope), & &1.id) ==
               [second.id, first.id]

      assert Proposals.get_proposal!(ctx.co_host_scope, first.id).member.id == ctx.author.id
    end

    test "list_proposals/1 leaves out the Co-host's own Proposals", ctx do
      theirs = proposal_fixture(ctx.author)
      proposal_fixture(ctx.co_host)

      assert Enum.map(Proposals.list_proposals(ctx.co_host_scope), & &1.id) == [theirs.id]
    end

    test "get_proposal!/2 raises for the Co-host's own Proposal", ctx do
      own = proposal_fixture(ctx.co_host)

      assert_raise Ecto.NoResultsError, fn ->
        Proposals.get_proposal!(ctx.co_host_scope, own.id)
      end
    end

    test "list_proposals/1 and get_proposal!/2 raise for a non-Co-host", ctx do
      proposal = proposal_fixture(ctx.author)

      for scope <- [ctx.author_scope, ctx.other_scope] do
        assert_raise Ecto.NoResultsError, fn -> Proposals.list_proposals(scope) end
        assert_raise Ecto.NoResultsError, fn -> Proposals.get_proposal!(scope, proposal.id) end
      end
    end
  end
end

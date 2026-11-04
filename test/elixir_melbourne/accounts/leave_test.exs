defmodule ElixirMelbourne.Accounts.LeaveTest do
  use ElixirMelbourne.DataCase

  import ElixirMelbourne.AccountsFixtures
  import ElixirMelbourne.EventsFixtures
  import ElixirMelbourne.ProposalsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Accounts.SignInEmailWorker
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Events.Speaker
  alias ElixirMelbourne.Proposals.Proposal

  defp full_member do
    member_fixture(%{
      display_name: "Ada Lovelace",
      github_id: 1001,
      github_url: "https://github.com/ada",
      role: "Engineer",
      company: "Analytical Engines",
      linkedin_url: "https://linkedin.com/in/ada",
      social_url: "https://example.social/@ada",
      website_url: "https://ada.example.com",
      hiring: true,
      looking_for_work: true,
      happy_to_mentor: true,
      open_to_speaking: true,
      visible: true,
      co_host: true
    })
  end

  defp leave(member), do: Accounts.leave(Scope.for_member(member))

  describe "leave/1" do
    test "scrubs the Member and marks them as having left" do
      member = full_member()

      assert {:ok, []} = leave(member)

      left = Repo.get!(Member, member.id)
      assert %DateTime{} = left.left_at

      scrubbed = %{
        email: "former-#{member.id}",
        display_name: "Former Member",
        github_id: nil,
        github_url: nil,
        announcements: false,
        reminders: false,
        co_host: false,
        role: nil,
        company: nil,
        linkedin_url: nil,
        social_url: nil,
        website_url: nil,
        hiring: false,
        looking_for_work: false,
        happy_to_mentor: false,
        open_to_speaking: false,
        visible: false,
        confirmed_at: nil
      }

      assert Map.take(left, Map.keys(scrubbed)) == scrubbed
    end

    test "leaves no profile field unscrubbed" do
      kept = [:id, :left_at, :inserted_at, :updated_at]
      scrubbed = Member.__schema__(:fields) -- kept

      member = full_member()
      before = Map.take(member, scrubbed)
      assert {:ok, _} = leave(member)
      left = Map.take(Repo.get!(Member, member.id), scrubbed)

      for field <- scrubbed do
        assert Map.fetch!(left, field) != Map.fetch!(before, field), "#{field} was not scrubbed"
      end
    end

    test "turns Speaker rows into guests under the display name" do
      member = member_fixture(%{display_name: "Ada Lovelace"})
      other = member_fixture()
      event = event_fixture(%{state: :published})

      talk =
        talk_fixture(event, %{
          speakers: [%Speaker{member_id: member.id}, %Speaker{member_id: other.id}]
        })

      assert {:ok, _} = leave(member)

      speakers = Events.get_talk!(nil, talk.id).speakers
      assert [guest] = Enum.filter(speakers, &(&1.member_id == nil))
      assert guest.name == "Ada Lovelace"
      assert guest.link_url == nil
      assert Enum.any?(speakers, &(&1.member_id == other.id))
    end

    test "deletes unscheduled Proposals and keeps a Scheduled one with a Talk, without notes" do
      member = member_fixture()
      talk = talk_fixture(event_fixture(%{state: :published}))

      for state <- [:submitted, :accepted, :declined, :withdrawn] do
        proposal_fixture(member, %{state: state})
      end

      proposal_fixture(member, %{state: :scheduled, talk_id: nil, notes: "Ada is shy"})

      kept =
        proposal_fixture(member, %{state: :scheduled, talk_id: talk.id, notes: "Ask Ada first"})

      other = proposal_fixture(member_fixture(), %{notes: "keep"})

      assert {:ok, _} = leave(member)

      assert [%Proposal{id: id, notes: nil}] =
               Repo.all(from p in Proposal, where: p.member_id == ^member.id)

      assert id == kept.id
      assert Repo.get!(Proposal, other.id).notes == "keep"
    end

    test "keeps RSVPs and the Event totals" do
      member = member_fixture()
      event = event_fixture(%{state: :published})
      rsvp_fixture(event, member, :going)
      rsvp_fixture(event, member_fixture(), :maybe)
      before = Events.rsvp_totals(event)

      assert {:ok, _} = leave(member)

      assert Events.rsvp_totals(event) == before
      assert before == %{going: 1, maybe: 1}
    end

    test "deletes every token and returns the session tokens" do
      member = member_fixture()
      first = Accounts.generate_member_session_token(member)
      second = Accounts.generate_member_session_token(member)
      Accounts.generate_magic_link_token(member)
      other_token = Accounts.generate_member_session_token(member_fixture())

      assert {:ok, tokens} = leave(member)

      assert Enum.sort(tokens) == Enum.sort([first, second])
      assert Repo.aggregate(from(t in MemberToken, where: t.member_id == ^member.id), :count) == 0
      assert Accounts.get_member_by_session_token(first) == nil
      assert Accounts.get_member_by_session_token(other_token)
    end

    test "refuses a Member who already left" do
      member = member_fixture()

      assert {:ok, _} = leave(member)
      assert leave(member) == {:error, :already_left}
    end

    test "works when someone already signed up with the placeholder-like email" do
      member = member_fixture()
      lookalike = "former-#{member.id}@example.com"

      assert Accounts.sign_up(%{"email" => lookalike, "display_name" => "Sneaky"}) == :ok
      sneaky = Repo.get_by!(Member, email: lookalike)

      assert {:ok, _} = leave(member)
      assert Repo.get!(Member, member.id).email == "former-#{member.id}"
      assert Repo.get!(Member, sneaky.id).left_at == nil
    end

    test "the old email gets no sign-in link and signs up as a new Member" do
      member = member_fixture(%{email: "ada@example.com"})
      assert {:ok, _} = leave(member)

      assert Accounts.request_sign_in_link("ada@example.com") == :ok
      assert all_enqueued(worker: SignInEmailWorker) == []

      assert Accounts.sign_up(%{"email" => "ada@example.com", "display_name" => "Ada"}) == :ok
      assert %Member{id: new_id} = Repo.get_by!(Member, email: "ada@example.com")
      assert new_id != member.id
    end

    test "the old GitHub id goes to sign-up" do
      member = member_fixture(%{email: "ada@example.com", github_id: 1001})
      assert {:ok, _} = leave(member)

      identity = %{
        id: 1001,
        login: "ada",
        name: "Ada",
        html_url: "https://github.com/ada",
        emails: [%{email: "ada@example.com", verified: true, primary: true}]
      }

      assert {:sign_up, %{email: "ada@example.com", github_id: 1001}} =
               Accounts.sign_in_with_github(identity)
    end

    test "a Former Member is in no list" do
      member = full_member()
      event = event_fixture(%{state: :published})
      rsvp_fixture(event, member, :going)
      viewer = Scope.for_member(member_fixture())

      assert {:ok, _} = leave(member)
      Repo.update_all(from(m in Member, where: m.id == ^member.id), set: [visible: true])

      assert Events.list_attendees(viewer, event) == %{going: [], maybe: []}
      assert Accounts.list_directory_members(viewer, nil) == []
      refute Enum.any?(Accounts.list_members(), &(&1.id == member.id))
    end
  end

  describe "after leaving" do
    setup do
      member = full_member()
      scope = Scope.for_member(member)
      {:ok, _} = Accounts.leave(scope)
      %{member: member, scope: scope}
    end

    test "update_profile/2 refuses and writes nothing", %{member: member, scope: scope} do
      assert Accounts.update_profile(scope, %{"display_name" => "Ada", "visible" => "true"}) ==
               {:error, :member_left}

      assert %Member{display_name: "Former Member", visible: false} =
               Repo.get!(Member, member.id)
    end

    test "update_email_preferences/2 refuses and writes nothing", %{
      member: member,
      scope: scope
    } do
      assert Accounts.update_email_preferences(scope, %{"announcements" => "true"}) ==
               {:error, :member_left}

      assert %Member{announcements: false} = Repo.get!(Member, member.id)
    end

    test "grant_co_host/2 refuses", %{member: member} do
      actor = Scope.for_member(member_fixture(%{co_host: true}))

      assert Accounts.grant_co_host(actor, member) == {:error, :member_left}
      refute Repo.get!(Member, member.id).co_host
    end

    test "list_co_hosts/0 leaves them out", %{member: member} do
      Repo.update_all(from(m in Member, where: m.id == ^member.id), set: [co_host: true])
      current = member_fixture(%{co_host: true})

      assert Enum.map(Accounts.list_co_hosts(), & &1.id) == [current.id]
    end
  end
end

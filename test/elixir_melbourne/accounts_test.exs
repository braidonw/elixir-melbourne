defmodule ElixirMelbourne.AccountsTest do
  use ElixirMelbourne.DataCase

  import ElixirMelbourne.AccountsFixtures
  import ExUnit.CaptureLog

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Accounts.SignInEmailWorker
  alias ElixirMelbourne.Repo

  defp identity(attrs \\ %{}) do
    Map.merge(
      %{
        id: 1001,
        login: "octocat",
        name: "Octo Cat",
        html_url: "https://github.com/octocat",
        emails: [%{email: "octo@example.com", verified: true, primary: true}]
      },
      attrs
    )
  end

  describe "sign_in_with_github/1" do
    test "signs in the Member linked to the GitHub id" do
      member = member_fixture(%{github_id: 1001})

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity())
      assert signed_in.id == member.id
    end

    test "prefers the linked GitHub id over a verified email matching another Member" do
      linked = member_fixture(%{github_id: 1001})
      member_fixture(%{email: "octo@example.com"})

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity())
      assert signed_in.id == linked.id
    end

    test "links a verified email match without creating a second Member" do
      member = member_fixture(%{email: "octo@example.com"})

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity())
      assert signed_in.id == member.id
      assert signed_in.github_id == 1001
      assert Repo.get!(Member, member.id).github_id == 1001
      assert Repo.aggregate(Member, :count) == 1
    end

    test "matches a verified non-primary email regardless of case" do
      member = member_fixture(%{email: "Old.Address@Example.com"})

      identity =
        identity(%{
          emails: [
            %{email: "octo@example.com", verified: true, primary: true},
            %{email: "old.address@example.com", verified: true, primary: false}
          ]
        })

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity)
      assert signed_in.id == member.id
    end

    test "ignores an unverified email that matches an existing Member" do
      member = member_fixture(%{email: "victim@example.com"})

      identity =
        identity(%{
          emails: [
            %{email: "octo@example.com", verified: true, primary: true},
            %{email: "victim@example.com", verified: false, primary: false}
          ]
        })

      assert {:sign_up, %{email: "octo@example.com"}} = Accounts.sign_in_with_github(identity)
      assert Repo.get!(Member, member.id).github_id == nil
    end

    test "does not link a Member already linked to another GitHub account" do
      member = member_fixture(%{email: "octo@example.com", github_id: 2002})

      assert Accounts.sign_in_with_github(identity()) == {:error, :email_taken}
      assert Repo.get!(Member, member.id).github_id == 2002
      assert Repo.aggregate(Member, :count) == 1
    end

    test "returns :ambiguous_email when verified emails match two Members" do
      first = member_fixture(%{email: "one@example.com"})
      second = member_fixture(%{email: "two@example.com"})

      identity =
        identity(%{
          emails: [
            %{email: "one@example.com", verified: true, primary: true},
            %{email: "two@example.com", verified: true, primary: false}
          ]
        })

      assert Accounts.sign_in_with_github(identity) == {:error, :ambiguous_email}
      assert Repo.get!(Member, first.id).github_id == nil
      assert Repo.get!(Member, second.id).github_id == nil
    end

    test "returns a sign up prefill for a new GitHub identity" do
      assert Accounts.sign_in_with_github(identity()) ==
               {:sign_up,
                %{
                  github_id: 1001,
                  email: "octo@example.com",
                  display_name: "Octo Cat",
                  github_url: "https://github.com/octocat"
                }}

      assert Repo.aggregate(Member, :count) == 0
    end

    test "prefills the display name from the login when GitHub has no name" do
      assert {:sign_up, %{display_name: "octocat"}} =
               Accounts.sign_in_with_github(identity(%{name: nil}))
    end

    test "truncates a long display name to 80 characters" do
      name = String.duplicate("a", 100)

      assert {:sign_up, %{display_name: display_name}} =
               Accounts.sign_in_with_github(identity(%{name: name}))

      assert String.length(display_name) == 80
    end

    test "returns :no_verified_email when the primary email is unverified" do
      identity =
        identity(%{emails: [%{email: "octo@example.com", verified: false, primary: true}]})

      assert Accounts.sign_in_with_github(identity) == {:error, :no_verified_email}
    end

    test "returns :no_verified_email when only a non-primary email is verified" do
      identity =
        identity(%{
          emails: [
            %{email: "octo@example.com", verified: false, primary: true},
            %{email: "other@example.com", verified: true, primary: false}
          ]
        })

      assert Accounts.sign_in_with_github(identity) == {:error, :no_verified_email}
    end
  end

  describe "GitHub sign-in confirmation" do
    test "auto-linking a confirmed Member keeps their display name and confirmation" do
      member = member_fixture(%{email: "octo@example.com", display_name: "Chosen Name"})

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity())
      assert signed_in.display_name == "Chosen Name"
      assert signed_in.confirmed_at == member.confirmed_at
    end

    test "auto-linking an unconfirmed Member confirms them and takes the GitHub display name" do
      member_fixture(%{email: "octo@example.com", display_name: "Stranger", confirmed_at: nil})

      assert {:ok, signed_in} = Accounts.sign_in_with_github(identity())
      assert signed_in.confirmed_at
      assert signed_in.display_name == "Octo Cat"

      stored = Repo.get_by!(Member, email: "octo@example.com")
      assert stored.confirmed_at
      assert stored.display_name == "Octo Cat"
    end
  end

  describe "register_github_member/2" do
    setup do
      {:sign_up, prefill} = Accounts.sign_in_with_github(identity())
      %{prefill: prefill}
    end

    test "creates a Member with Announcements and Reminders on", %{prefill: prefill} do
      attrs = %{"display_name" => "Octo", "github_url" => "https://github.com/octo"}

      assert {:ok, member} = Accounts.register_github_member(prefill, attrs)
      assert member.email == "octo@example.com"
      assert member.github_id == 1001
      assert member.display_name == "Octo"
      assert member.github_url == "https://github.com/octo"
      assert member.announcements
      assert member.reminders
      assert Repo.get!(Member, member.id).announcements
    end

    test "creates a confirmed Member", %{prefill: prefill} do
      assert {:ok, member} = Accounts.register_github_member(prefill, %{"display_name" => "Octo"})
      assert member.confirmed_at
      assert Repo.get!(Member, member.id).confirmed_at
    end

    test "creates a hidden Member", %{prefill: prefill} do
      assert {:ok, member} = Accounts.register_github_member(prefill, %{"display_name" => "Octo"})
      refute member.visible
    end

    test "takes email and GitHub id from the prefill only", %{prefill: prefill} do
      attrs = %{
        "display_name" => "Octo",
        "email" => "attacker@example.com",
        "github_id" => 9999,
        "announcements" => false
      }

      assert {:ok, member} = Accounts.register_github_member(prefill, attrs)
      assert member.email == "octo@example.com"
      assert member.github_id == 1001
      assert member.announcements
    end

    test "allows clearing the GitHub link", %{prefill: prefill} do
      attrs = %{"display_name" => "Octo", "github_url" => ""}

      assert {:ok, member} = Accounts.register_github_member(prefill, attrs)
      assert member.github_url == nil
    end

    test "accepts a GitHub profile link", %{prefill: prefill} do
      attrs = %{"display_name" => "Octo", "github_url" => "https://github.com/someone"}

      assert {:ok, %Member{github_url: "https://github.com/someone"}} =
               Accounts.register_github_member(prefill, attrs)
    end

    test "rejects a GitHub link that is not an https://github.com profile", %{prefill: prefill} do
      for url <- [
            "javascript:alert(1)",
            "http://github.com/octo",
            "github.com/octo",
            "https://example.com/x",
            "https://github.com.evil.example/x",
            "https://",
            "https://github.com",
            "https://github.com/"
          ] do
        attrs = %{"display_name" => "Octo", "github_url" => url}

        assert {:error, changeset} = Accounts.register_github_member(prefill, attrs)
        assert %{github_url: ["must be a https://github.com link"]} = errors_on(changeset)
      end
    end

    test "rejects a GitHub link over 200 characters", %{prefill: prefill} do
      attrs = %{
        "display_name" => "Octo",
        "github_url" => "https://github.com/" <> String.duplicate("a", 200)
      }

      assert {:error, changeset} = Accounts.register_github_member(prefill, attrs)
      assert %{github_url: [_]} = errors_on(changeset)
    end

    test "requires a display name of at most 80 characters", %{prefill: prefill} do
      assert {:error, changeset} =
               Accounts.register_github_member(prefill, %{"display_name" => ""})

      assert %{display_name: ["can't be blank"]} = errors_on(changeset)

      attrs = %{"display_name" => String.duplicate("a", 81)}
      assert {:error, changeset} = Accounts.register_github_member(prefill, attrs)
      assert %{display_name: [_]} = errors_on(changeset)
    end

    test "returns an error changeset when the email is already taken", %{prefill: prefill} do
      member_fixture(%{email: "octo@example.com", github_id: 2002})

      assert {:error, changeset} =
               Accounts.register_github_member(prefill, %{"display_name" => "Octo"})

      assert %{email: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "change_github_registration/2" do
    test "starts from the prefilled values" do
      {:sign_up, prefill} = Accounts.sign_in_with_github(identity())
      changeset = Accounts.change_github_registration(prefill)

      assert changeset.valid?
      assert Ecto.Changeset.get_field(changeset, :display_name) == "Octo Cat"
      assert Ecto.Changeset.get_field(changeset, :github_url) == "https://github.com/octocat"
    end
  end

  defp magic_link_hash(token) do
    {:ok, hash} = MemberToken.magic_link_hash(token)
    hash
  end

  defp sign_in_jobs, do: all_enqueued(worker: SignInEmailWorker)

  describe "sign_up/1" do
    test "creates an unconfirmed Member with Announcements and Reminders on and enqueues one job" do
      attrs = %{"email" => "new@example.com", "display_name" => "Newbie"}

      assert Accounts.sign_up(attrs) == :ok

      member = Repo.get_by!(Member, email: "new@example.com")
      assert member.display_name == "Newbie"
      assert member.confirmed_at == nil
      assert member.announcements
      assert member.reminders
      refute member.visible
      assert [job] = sign_in_jobs()
      assert job.args == %{"member_id" => member.id}
    end

    test "trims the email" do
      assert Accounts.sign_up(%{"email" => "  new@example.com ", "display_name" => "Newbie"}) ==
               :ok

      assert Repo.get_by!(Member, email: "new@example.com")
    end

    test "an existing email creates nothing and enqueues a job for that Member" do
      member = member_fixture(%{email: "Taken@Example.com", display_name: "Original"})
      attrs = %{"email" => "taken@example.com", "display_name" => "Impostor"}

      assert Accounts.sign_up(attrs) == :ok

      assert Repo.aggregate(Member, :count) == 1
      assert Repo.get!(Member, member.id).display_name == "Original"
      assert [job] = sign_in_jobs()
      assert job.args == %{"member_id" => member.id}
    end

    test "returns an error changeset for invalid input and enqueues nothing" do
      assert {:error, changeset} = Accounts.sign_up(%{"email" => "nope", "display_name" => ""})

      assert %{email: ["must be an email address"], display_name: ["can't be blank"]} =
               errors_on(changeset)

      assert Repo.aggregate(Member, :count) == 0
      assert sign_in_jobs() == []
    end

    test "limits the email to 160 characters and the display name to 80" do
      attrs = %{
        "email" => String.duplicate("a", 160) <> "@example.com",
        "display_name" => String.duplicate("a", 81)
      }

      assert {:error, changeset} = Accounts.sign_up(attrs)
      assert %{email: [_], display_name: [_]} = errors_on(changeset)
    end

    test "ignores a confirmed_at passed in the attributes" do
      attrs = %{
        "email" => "new@example.com",
        "display_name" => "Newbie",
        "confirmed_at" => "2020-01-01T00:00:00Z"
      }

      assert Accounts.sign_up(attrs) == :ok
      assert Repo.get_by!(Member, email: "new@example.com").confirmed_at == nil
    end
  end

  describe "request_sign_in_link/1" do
    test "enqueues one job for a Member, matching the email regardless of case" do
      member = member_fixture(%{email: "Ada@Example.com"})

      assert Accounts.request_sign_in_link("ada@example.com") == :ok

      assert [job] = sign_in_jobs()
      assert job.args == %{"member_id" => member.id}
    end

    test "enqueues nothing and returns :ok for an unknown email" do
      assert Accounts.request_sign_in_link("nobody@example.com") == :ok
      assert sign_in_jobs() == []
    end

    test "enqueues nothing for input without an @ or over 160 characters" do
      assert Accounts.request_sign_in_link("no-at-sign") == :ok
      assert Accounts.request_sign_in_link(String.duplicate("a", 161) <> "@example.com") == :ok
      assert sign_in_jobs() == []
    end

    test "two requests within 60 seconds give one job" do
      member = member_fixture()

      assert Accounts.request_sign_in_link(member.email) == :ok
      assert Accounts.request_sign_in_link(member.email) == :ok

      assert [_job] = sign_in_jobs()
    end

    test "enqueues nothing once 50 sign-in emails went out in the last hour" do
      for _ <- 1..50 do
        member = member_fixture()
        SignInEmailWorker.enqueue!(member.id)
      end

      member = member_fixture()

      log =
        capture_log(fn ->
          assert Accounts.request_sign_in_link(member.email) == :ok
          assert Accounts.sign_up(%{"email" => "new@example.com", "display_name" => "New"}) == :ok
        end)

      assert log =~ "Sign-in email ceiling reached"
      refute Repo.get_by(Member, email: "new@example.com")
      assert length(sign_in_jobs()) == 50
      refute Enum.any?(sign_in_jobs(), &(&1.args == %{"member_id" => member.id}))
    end
  end

  describe "per-Member sign-in email limit" do
    test "enqueues nothing once a Member had 3 sign-in emails in the last hour" do
      member = member_fixture()

      for _ <- 1..3 do
        %{"member_id" => member.id}
        |> SignInEmailWorker.new(unique: nil)
        |> Oban.insert!()
      end

      other = member_fixture()

      log =
        capture_log(fn ->
          assert Accounts.request_sign_in_link(member.email) == :ok
          assert Accounts.sign_up(%{"email" => member.email, "display_name" => "Dup"}) == :ok
          assert Accounts.request_sign_in_link(other.email) == :ok
        end)

      assert log =~ "Sign-in email limit reached"
      assert length(sign_in_jobs()) == 4
      assert Enum.count(sign_in_jobs(), &(&1.args == %{"member_id" => member.id})) == 3
    end
  end

  describe "magic link tokens" do
    setup do
      %{member: member_fixture(confirmed_at: nil)}
    end

    test "stores only the hash, tied to the email it was sent to", %{member: member} do
      token = Accounts.generate_magic_link_token(member)

      assert %MemberToken{context: "login", sent_to: sent_to, token: stored} =
               Repo.get_by!(MemberToken, member_id: member.id, context: "login")

      assert sent_to == member.email
      assert stored == magic_link_hash(token)
      assert byte_size(stored) == 32
    end

    test "get_member_by_magic_link_token/1 finds the Member without using the token up",
         %{member: member} do
      token = Accounts.generate_magic_link_token(member)

      assert Accounts.get_member_by_magic_link_token(token).id == member.id
      assert Accounts.get_member_by_magic_link_token(token).id == member.id
      assert Repo.get!(Member, member.id).confirmed_at == nil
    end

    test "sign_in_with_magic_link/1 returns the Member, confirms them and deletes the token",
         %{member: member} do
      token = Accounts.generate_magic_link_token(member)

      assert {:ok, signed_in} = Accounts.sign_in_with_magic_link(token)
      assert signed_in.id == member.id
      assert signed_in.confirmed_at
      assert Repo.get!(Member, member.id).confirmed_at
      refute Repo.get_by(MemberToken, member_id: member.id, context: "login")
    end

    test "signing in deletes every login token of the Member, and no one else's", %{
      member: member
    } do
      token = Accounts.generate_magic_link_token(member)
      other_token = Accounts.generate_magic_link_token(member)
      stranger = member_fixture()
      stranger_token = Accounts.generate_magic_link_token(stranger)

      assert {:ok, _member} = Accounts.sign_in_with_magic_link(token)

      assert Accounts.sign_in_with_magic_link(other_token) == :error
      refute Repo.get_by(MemberToken, member_id: member.id, context: "login")
      assert Accounts.get_member_by_magic_link_token(stranger_token)
    end

    test "keeps the original confirmation time for a confirmed Member" do
      confirmed_at = DateTime.add(DateTime.utc_now(:second), -1, :day)
      member = member_fixture(confirmed_at: confirmed_at)
      token = Accounts.generate_magic_link_token(member)

      assert {:ok, signed_in} = Accounts.sign_in_with_magic_link(token)
      assert signed_in.confirmed_at == confirmed_at
    end

    test "a used token fails", %{member: member} do
      token = Accounts.generate_magic_link_token(member)

      assert {:ok, _member} = Accounts.sign_in_with_magic_link(token)
      assert Accounts.sign_in_with_magic_link(token) == :error
      refute Accounts.get_member_by_magic_link_token(token)
    end

    test "an expired token fails", %{member: member} do
      token = Accounts.generate_magic_link_token(member)
      offset_member_token(magic_link_hash(token), -16, :minute)

      assert Accounts.sign_in_with_magic_link(token) == :error
      refute Accounts.get_member_by_magic_link_token(token)
      assert Repo.get!(Member, member.id).confirmed_at == nil
    end

    test "a token inside its 15 minutes still works", %{member: member} do
      token = Accounts.generate_magic_link_token(member)
      offset_member_token(magic_link_hash(token), -14, :minute)

      assert {:ok, _member} = Accounts.sign_in_with_magic_link(token)
    end

    test "malformed tokens fail without raising" do
      short = Base.url_encode64("short", padding: false)

      for token <- ["oops", "", "!!!", short, nil, 123, %{}, ["a"]] do
        assert Accounts.sign_in_with_magic_link(token) == :error
        assert Accounts.get_member_by_magic_link_token(token) == nil
      end
    end

    test "a token fails once the Member's email changed", %{member: member} do
      token = Accounts.generate_magic_link_token(member)
      member |> Ecto.Changeset.change(email: "changed@example.com") |> Repo.update!()

      assert Accounts.sign_in_with_magic_link(token) == :error
      refute Accounts.get_member_by_magic_link_token(token)
    end

    test "a session token is not a magic-link token", %{member: member} do
      session_token = Accounts.generate_member_session_token(member)
      encoded = Base.url_encode64(session_token, padding: false)

      assert Accounts.sign_in_with_magic_link(encoded) == :error
    end
  end

  describe "session tokens" do
    setup do
      %{member: member_fixture()}
    end

    test "generates a token that finds the Member", %{member: member} do
      token = Accounts.generate_member_session_token(member)

      assert {found, inserted_at} = Accounts.get_member_by_session_token(token)
      assert found.id == member.id
      assert %DateTime{} = inserted_at
      assert %MemberToken{context: "session"} = Repo.get_by!(MemberToken, token: token)
    end

    test "does not find the Member for an unknown token" do
      refute Accounts.get_member_by_session_token("oops")
    end

    test "does not find the Member for an expired token", %{member: member} do
      token = Accounts.generate_member_session_token(member)
      offset_member_token(token, -15, :day)

      refute Accounts.get_member_by_session_token(token)
    end

    test "deletes the token", %{member: member} do
      token = Accounts.generate_member_session_token(member)

      assert Accounts.delete_member_session_token(token) == :ok
      refute Accounts.get_member_by_session_token(token)
    end
  end

  describe "list_members/0 and get_member!/1" do
    test "lists confirmed Members only" do
      member_fixture(%{display_name: "Confirmed"})
      member_fixture(%{display_name: "Unconfirmed", confirmed_at: nil})

      assert Enum.map(Accounts.list_members(), & &1.display_name) == ["Confirmed"]
    end

    test "lists Members by display name ignoring case" do
      member_fixture(%{display_name: "bob"})
      member_fixture(%{display_name: "Carol"})
      member_fixture(%{display_name: "Alice"})

      assert Enum.map(Accounts.list_members(), & &1.display_name) == ["Alice", "bob", "Carol"]
    end

    test "gets a Member by id and raises for an unknown id" do
      member = member_fixture()

      assert Accounts.get_member!(member.id).id == member.id
      assert_raise Ecto.NoResultsError, fn -> Accounts.get_member!(member.id + 1) end
    end
  end

  describe "search_members/1" do
    test "matches part of a display name ignoring case" do
      ada = member_fixture(%{display_name: "Ada Lovelace"})
      member_fixture(%{display_name: "Grace Hopper"})

      assert [%{id: id}] = Accounts.search_members("LOVE")
      assert id == ada.id
    end

    test "excludes unconfirmed Members and Former Members" do
      member_fixture(%{display_name: "Ada Unconfirmed", confirmed_at: nil})
      former = member_fixture(%{display_name: "Ada Former"})
      {:ok, _} = Accounts.leave(Scope.for_member(former))

      assert Accounts.search_members("Ada") == []
      assert Accounts.search_members("Former") == []
    end

    test "returns at most 8 in display name order, with only the id and display name" do
      for n <- 1..10,
          do: member_fixture(%{display_name: "Sam #{String.pad_leading("#{n}", 2, "0")}"})

      results = Accounts.search_members("sam")

      assert Enum.map(results, & &1.display_name) ==
               for(n <- 1..8, do: "Sam #{String.pad_leading("#{n}", 2, "0")}")

      assert results |> hd() |> Map.keys() |> Enum.sort() == [:display_name, :id]
    end

    test "returns nothing for a blank query" do
      member_fixture(%{display_name: "Ada"})

      assert Accounts.search_members("") == []
      assert Accounts.search_members("   ") == []
    end
  end

  describe "list_confirmed_members/1" do
    test "returns the id and display name of confirmed Members among the ids" do
      ada = member_fixture(%{display_name: "Ada"})
      unconfirmed = member_fixture(%{confirmed_at: nil})
      former = member_fixture()
      {:ok, _} = Accounts.leave(Scope.for_member(former))

      assert Accounts.list_confirmed_members([ada.id, unconfirmed.id, former.id, -1]) == [
               %{id: ada.id, display_name: "Ada"}
             ]
    end

    test "looks at no more than 20 ids" do
      members = for _ <- 1..21, do: member_fixture()

      assert length(Accounts.list_confirmed_members(Enum.map(members, & &1.id))) == 20
    end
  end

  describe "grant_co_host/2" do
    test "a Co-host grants the flag to a Member" do
      actor = Scope.for_member(member_fixture(%{co_host: true}))
      member = member_fixture()

      assert {:ok, granted} = Accounts.grant_co_host(actor, member)
      assert granted.co_host
      assert Repo.get!(Member, member.id).co_host
    end

    test "a non-Co-host gets an error and nothing changes" do
      actor = Scope.for_member(member_fixture())
      member = member_fixture()

      assert Accounts.grant_co_host(actor, member) == {:error, :not_co_host}
      refute Repo.get!(Member, member.id).co_host
    end

    test "refuses a stale Scope whose Member is no longer a Co-host in the database" do
      actor_member = member_fixture(%{co_host: true})
      actor = Scope.for_member(actor_member)
      actor_member |> Ecto.Changeset.change(co_host: false) |> Repo.update!()
      member = member_fixture()

      assert Accounts.grant_co_host(actor, member) == {:error, :not_co_host}
      refute Repo.get!(Member, member.id).co_host
    end
  end

  describe "revoke_co_host/2" do
    test "a Co-host revokes another Co-host and gets their session tokens" do
      actor = Scope.for_member(member_fixture(%{co_host: true}))
      target = member_fixture(%{co_host: true})
      current_token = Accounts.generate_member_session_token(target)
      old_token = Accounts.generate_member_session_token(target)
      offset_member_token(old_token, -10, :day)

      assert {:ok, {revoked, tokens}} = Accounts.revoke_co_host(actor, target)
      refute revoked.co_host
      refute Repo.get!(Member, target.id).co_host
      assert Enum.sort(tokens) == Enum.sort([current_token, old_token])
      assert Accounts.get_member_by_session_token(current_token)
    end

    test "does not return another Member's session tokens" do
      actor = Scope.for_member(member_fixture(%{co_host: true}))
      target = member_fixture(%{co_host: true})
      Accounts.generate_member_session_token(member_fixture())

      assert {:ok, {_revoked, []}} = Accounts.revoke_co_host(actor, target)
    end

    test "a Co-host revokes their own flag" do
      member = member_fixture(%{co_host: true})

      assert {:ok, {revoked, _tokens}} = Accounts.revoke_co_host(Scope.for_member(member), member)
      refute revoked.co_host
      refute Repo.get!(Member, member.id).co_host
    end

    test "a non-Co-host gets an error and nothing changes" do
      actor = Scope.for_member(member_fixture())
      target = member_fixture(%{co_host: true})

      assert Accounts.revoke_co_host(actor, target) == {:error, :not_co_host}
      assert Repo.get!(Member, target.id).co_host
    end
  end

  describe "grant_co_host_by_email!/1" do
    test "sets the flag, matching the email regardless of case" do
      member = member_fixture(%{email: "First.Host@Example.com"})

      assert %Member{co_host: true} = Accounts.grant_co_host_by_email!("first.host@example.com")
      assert Repo.get!(Member, member.id).co_host
    end

    test "raises for an unknown email" do
      assert_raise Ecto.NoResultsError, fn ->
        Accounts.grant_co_host_by_email!("nobody@example.com")
      end
    end
  end

  describe "list_directory_members/2" do
    setup do
      %{scope: Scope.for_member(member_fixture())}
    end

    defp ids(members), do: Enum.map(members, & &1.id)

    test "lists Visible confirmed Members by display name, ignoring case", %{scope: scope} do
      zed = member_fixture(%{display_name: "zed", visible: true})
      amy = member_fixture(%{display_name: "Amy", visible: true})
      member_fixture(%{display_name: "Hidden", visible: false})
      member_fixture(%{display_name: "Unconfirmed", visible: true, confirmed_at: nil})

      assert ids(Accounts.list_directory_members(scope, nil)) == [amy.id, zed.id]
    end

    test "breaks display name ties by id", %{scope: scope} do
      first = member_fixture(%{display_name: "Sam", visible: true})
      second = member_fixture(%{display_name: "sam", visible: true})

      assert ids(Accounts.list_directory_members(scope, nil)) == [first.id, second.id]
    end

    test "narrows to Members with the given Status", %{scope: scope} do
      hiring = member_fixture(%{visible: true, hiring: true})
      looking = member_fixture(%{visible: true, looking_for_work: true})
      mentor = member_fixture(%{visible: true, happy_to_mentor: true})
      speaking = member_fixture(%{visible: true, open_to_speaking: true})
      member_fixture(%{visible: false, hiring: true})
      member_fixture(%{visible: true})

      assert ids(Accounts.list_directory_members(scope, :hiring)) == [hiring.id]
      assert ids(Accounts.list_directory_members(scope, :looking_for_work)) == [looking.id]
      assert ids(Accounts.list_directory_members(scope, :happy_to_mentor)) == [mentor.id]
      assert ids(Accounts.list_directory_members(scope, :open_to_speaking)) == [speaking.id]
    end

    test "loads only the fields the Directory shows", %{scope: scope} do
      member_fixture(%{visible: true, role: "Engineer", company: "Acme", hiring: true})

      assert [entry] = Accounts.list_directory_members(scope, nil)
      assert entry.role == "Engineer"
      assert Member.status_labels(entry) == ["Hiring"]

      assert entry |> Map.keys() |> Enum.sort() ==
               ~w(company display_name github_url happy_to_mentor hiring id linkedin_url looking_for_work open_to_speaking role social_url website_url)a
    end

    test "refuses a visitor" do
      assert_raise FunctionClauseError, fn ->
        apply(Accounts, :list_directory_members, [nil, nil])
      end
    end
  end

  describe "update_profile/2" do
    setup do
      member = member_fixture()
      %{member: member, scope: Scope.for_member(member)}
    end

    test "updates every profile field", %{member: member, scope: scope} do
      attrs = %{
        "display_name" => "Ada L",
        "role" => "Engineer",
        "company" => "Acme",
        "github_url" => "https://github.com/ada",
        "linkedin_url" => "https://au.linkedin.com/in/ada",
        "social_url" => "https://bsky.app/profile/ada",
        "website_url" => "https://ada.example.com",
        "hiring" => "true",
        "looking_for_work" => "true",
        "happy_to_mentor" => "true",
        "open_to_speaking" => "true",
        "visible" => "true"
      }

      assert {:ok, _} = Accounts.update_profile(scope, attrs)

      saved = Accounts.get_member!(member.id)
      assert saved.display_name == "Ada L"
      assert saved.role == "Engineer"
      assert saved.company == "Acme"
      assert saved.github_url == "https://github.com/ada"
      assert saved.linkedin_url == "https://au.linkedin.com/in/ada"
      assert saved.social_url == "https://bsky.app/profile/ada"
      assert saved.website_url == "https://ada.example.com"
      assert saved.hiring and saved.looking_for_work and saved.happy_to_mentor
      assert saved.open_to_speaking and saved.visible
    end

    test "requires a display name", %{scope: scope} do
      assert {:error, changeset} = Accounts.update_profile(scope, %{"display_name" => ""})
      assert %{display_name: ["can't be blank"]} = errors_on(changeset)
    end

    test "refuses links that are not https", %{scope: scope} do
      for field <- ["linkedin_url", "social_url", "website_url"] do
        assert {:error, changeset} =
                 Accounts.update_profile(scope, %{field => "http://x.example"})

        assert Map.has_key?(errors_on(changeset), String.to_existing_atom(field))
      end
    end

    test "refuses a GitHub link that is not on github.com", %{scope: scope} do
      attrs = %{"github_url" => "https://example.com/ada"}

      assert {:error, changeset} = Accounts.update_profile(scope, attrs)
      assert %{github_url: ["must be a https://github.com link"]} = errors_on(changeset)
    end

    test "clears a link sent as an empty string", %{member: member, scope: scope} do
      {:ok, _} = Accounts.update_profile(scope, %{"website_url" => "https://ada.example.com"})
      assert {:ok, _} = Accounts.update_profile(scope, %{"website_url" => ""})

      assert Accounts.get_member!(member.id).website_url == nil
    end

    test "sets and clears Statuses", %{member: member, scope: scope} do
      {:ok, _} =
        Accounts.update_profile(scope, %{"hiring" => "true", "happy_to_mentor" => "true"})

      assert Member.status_labels(Accounts.get_member!(member.id)) == [
               "Hiring",
               "Happy to mentor"
             ]

      {:ok, _} = Accounts.update_profile(scope, %{"hiring" => "false"})
      assert Member.status_labels(Accounts.get_member!(member.id)) == ["Happy to mentor"]
    end

    test "ignores email, Co-host and GitHub id", %{member: member, scope: scope} do
      attrs = %{
        "display_name" => "Ada",
        "email" => "attacker@example.com",
        "co_host" => "true",
        "github_id" => "999"
      }

      assert {:ok, _} = Accounts.update_profile(scope, attrs)

      saved = Accounts.get_member!(member.id)
      assert saved.email == member.email
      refute saved.co_host
      assert saved.github_id == nil
    end
  end

  describe "email preferences" do
    setup do
      member = member_fixture()
      %{member: member, scope: Scope.for_member(member)}
    end

    test "switches Announcements and Reminders off and on separately", %{
      member: member,
      scope: scope
    } do
      assert {:ok, _} = Accounts.update_email_preferences(scope, %{"announcements" => "false"})
      saved = Accounts.get_member!(member.id)
      refute saved.announcements
      assert saved.reminders

      assert {:ok, _} =
               Accounts.update_email_preferences(scope, %{
                 "announcements" => "true",
                 "reminders" => "false"
               })

      saved = Accounts.get_member!(member.id)
      assert saved.announcements
      refute saved.reminders
    end

    test "ignores every other field", %{member: member, scope: scope} do
      attrs = %{"co_host" => "true", "email" => "attacker@example.com", "display_name" => "X"}

      assert {:ok, _} = Accounts.update_email_preferences(scope, attrs)

      saved = Accounts.get_member!(member.id)
      refute saved.co_host
      assert saved.email == member.email
      assert saved.display_name == member.display_name
    end
  end

  describe "unsubscribe/1" do
    test "switches off only the named email for only the named Member" do
      member = member_fixture()
      other = member_fixture()

      token = Accounts.unsubscribe_token(member, :reminders)

      assert {:ok, %Member{id: id, reminders: false}, :reminders} = Accounts.unsubscribe(token)
      assert id == member.id
      assert %{announcements: true, reminders: false} = Accounts.get_member!(member.id)
      assert %{announcements: true, reminders: true} = Accounts.get_member!(other.id)

      token = Accounts.unsubscribe_token(member, :announcements)
      assert {:ok, _, :announcements} = Accounts.unsubscribe(token)
      assert %{announcements: false} = Accounts.get_member!(member.id)
    end

    test "works again after switching back on, and never expires" do
      member = member_fixture()
      token = Accounts.unsubscribe_token(member, :announcements)
      assert {:ok, _, :announcements} = Accounts.unsubscribe(token)

      member |> Ecto.Changeset.change(announcements: true) |> Repo.update!()

      assert {:ok, _, :announcements} = Accounts.unsubscribe(token)
      assert %{announcements: false} = Accounts.get_member!(member.id)
    end

    test "refuses forged, malformed and missing tokens" do
      member = member_fixture()
      token = Accounts.unsubscribe_token(member, :announcements)

      assert {:error, :invalid} = Accounts.unsubscribe(token <> "x")
      assert {:error, :invalid} = Accounts.unsubscribe("nonsense")
      assert {:error, :invalid} = Accounts.unsubscribe(nil)
      assert {:error, :invalid} = Accounts.unsubscribe(["a"])
      assert %{announcements: true} = Accounts.get_member!(member.id)
    end

    test "refuses a token for a Member who no longer exists" do
      member = member_fixture()
      token = Accounts.unsubscribe_token(member, :announcements)
      Repo.delete!(member)

      assert {:error, :invalid} = Accounts.unsubscribe(token)
    end

    test "refuses a token signed for another purpose" do
      token = Phoenix.Token.sign(ElixirMelbourneWeb.Endpoint, "other", %{"member_id" => 1})

      assert {:error, :invalid} = Accounts.unsubscribe(token)
    end
  end
end

defmodule ElixirMelbourne.AccountsTest do
  use ElixirMelbourne.DataCase

  import ElixirMelbourne.AccountsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
  alias ElixirMelbourne.Accounts.Scope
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
end

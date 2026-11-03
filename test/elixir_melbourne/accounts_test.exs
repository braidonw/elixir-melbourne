defmodule ElixirMelbourne.AccountsTest do
  use ElixirMelbourne.DataCase

  import ElixirMelbourne.AccountsFixtures

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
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
end

defmodule ElixirMelbourne.Accounts.SignInEmailWorkerTest do
  use ElixirMelbourne.DataCase, async: false

  import ElixirMelbourne.AccountsFixtures
  import Swoosh.TestAssertions

  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Accounts.SignInEmailWorker

  test "emails the Member a link that signs them in" do
    member = member_fixture(%{display_name: "Ada Lovelace", confirmed_at: nil})

    assert {:ok, _} = perform_job(SignInEmailWorker, %{"member_id" => member.id})

    assert_email_sent(fn email ->
      assert email.to == [{"", member.email}]
      assert email.from == {"Elixir Melbourne", "hello@elixir.melbourne"}
      assert email.subject == "Your Elixir Melbourne sign-in link"
      assert email.text_body =~ "15 minutes"
      assert email.text_body =~ "ignore this email"

      [token] =
        Regex.run(~r{/sign-in/link\?token=([\w-]+)}, email.text_body, capture: :all_but_first)

      assert {:ok, signed_in} = Accounts.sign_in_with_magic_link(token)
      assert signed_in.id == member.id
    end)
  end

  test "sends to the bare address whatever the display name holds" do
    member = member_fixture(%{display_name: "me@evil.com, <x@evil.com>"})

    assert {:ok, _} = perform_job(SignInEmailWorker, %{"member_id" => member.id})

    assert_email_sent(fn email -> assert email.to == [{"", member.email}] end)
  end

  test "builds a fresh token on each run" do
    member = member_fixture()

    assert {:ok, _} = perform_job(SignInEmailWorker, %{"member_id" => member.id})
    assert {:ok, _} = perform_job(SignInEmailWorker, %{"member_id" => member.id})

    assert Repo.aggregate(Accounts.MemberToken, :count) == 2
  end

  test "the job args never carry the token" do
    member = member_fixture()

    assert %Oban.Job{args: args} = SignInEmailWorker.enqueue!(member.id)
    assert args == %{"member_id" => member.id}
  end

  test "cancels for a Member who left and sends nothing" do
    member = member_fixture()
    {:ok, _} = Accounts.leave(Scope.for_member(member))

    assert {:cancel, :member_left} = perform_job(SignInEmailWorker, %{"member_id" => member.id})
    assert_no_email_sent()
    assert Repo.aggregate(Accounts.MemberToken, :count) == 0
  end
end

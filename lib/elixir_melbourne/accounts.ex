defmodule ElixirMelbourne.Accounts do
  @moduledoc """
  Members and their sign-in.
  """

  import Ecto.Query, warn: false

  alias Ecto.Changeset
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Repo

  @session_validity_in_days 14

  @type github_identity :: ElixirMelbourne.GitHub.identity()
  @type github_prefill :: %{
          github_id: integer(),
          email: String.t(),
          display_name: String.t(),
          github_url: String.t()
        }

  @doc """
  Resolves a GitHub identity to a Member, a sign-up prefill or an error.

  Emails GitHub has not verified are ignored. A verified email only links to a
  Member with no GitHub identity yet. A sign up is refused when its email already
  belongs to a Member linked to another GitHub account.
  """
  @spec sign_in_with_github(github_identity()) ::
          {:ok, Member.t()}
          | {:sign_up, github_prefill()}
          | {:error, :ambiguous_email | :email_taken | :no_verified_email}
  def sign_in_with_github(identity) do
    case Repo.get_by(Member, github_id: identity.id) do
      %Member{} = member -> {:ok, member}
      nil -> link_or_sign_up(identity)
    end
  end

  defp link_or_sign_up(identity) do
    verified_emails = for %{verified: true, email: email} <- identity.emails, do: email

    case list_unlinked_members_by_email(verified_emails) do
      [member] -> {:ok, member |> Changeset.change(github_id: identity.id) |> Repo.update!()}
      [_, _ | _] -> {:error, :ambiguous_email}
      [] -> sign_up_prefill(identity)
    end
  end

  defp list_unlinked_members_by_email(emails) do
    Repo.all(from m in Member, where: m.email in ^emails and is_nil(m.github_id))
  end

  defp sign_up_prefill(identity) do
    case Enum.find(identity.emails, &(&1.primary and &1.verified)) do
      %{email: email} ->
        if Repo.exists?(from m in Member, where: m.email == ^email) do
          {:error, :email_taken}
        else
          {:sign_up,
           %{
             github_id: identity.id,
             email: email,
             display_name: display_name(identity),
             github_url: identity.html_url
           }}
        end

      nil ->
        {:error, :no_verified_email}
    end
  end

  defp display_name(identity) do
    name = String.trim(identity.name || "")
    display_name = if name == "", do: identity.login, else: name
    String.slice(display_name, 0, 80)
  end

  @doc """
  Creates a Member from a sign-up prefill and the edited form values.
  """
  @spec register_github_member(github_prefill(), map()) ::
          {:ok, Member.t()} | {:error, Changeset.t()}
  def register_github_member(prefill, attrs) do
    prefill
    |> Member.github_registration_changeset(attrs)
    |> Repo.insert()
  end

  @spec change_github_registration(github_prefill(), map()) :: Changeset.t()
  def change_github_registration(prefill, attrs \\ %{}) do
    Member.github_registration_changeset(prefill, attrs)
  end

  @doc """
  Lists Members by display name, ignoring case.
  """
  @spec list_members() :: [Member.t()]
  def list_members do
    Repo.all(from m in Member, order_by: fragment("? COLLATE NOCASE", m.display_name))
  end

  @spec get_member!(integer() | String.t()) :: Member.t()
  def get_member!(id), do: Repo.get!(Member, id)

  ## Profile

  @spec change_profile(Member.t(), map()) :: Changeset.t()
  def change_profile(%Member{} = member, attrs \\ %{}) do
    Member.profile_changeset(member, attrs)
  end

  @doc """
  Updates the signed-in Member's own profile, loading the Member fresh from the database.
  """
  @spec update_profile(Scope.t(), map()) :: {:ok, Member.t()} | {:error, Changeset.t()}
  def update_profile(%Scope{member: %Member{id: id}}, attrs) do
    Member
    |> Repo.get!(id)
    |> Member.profile_changeset(attrs)
    |> Repo.update()
  end

  ## Co-hosts

  @doc """
  Grants the Co-host flag. Only a Co-host may do this, checked against the database.
  """
  @spec grant_co_host(Scope.t(), Member.t()) :: {:ok, Member.t()} | {:error, :not_co_host}
  def grant_co_host(%Scope{} = actor, %Member{} = member) do
    Repo.transact(fn ->
      if co_host?(actor) do
        {:ok, set_co_host!(member, true)}
      else
        {:error, :not_co_host}
      end
    end)
  end

  @doc """
  Revokes the Co-host flag. Only a Co-host may do this, checked against the database.

  Returns the Member's session tokens so the caller can disconnect their open
  LiveViews. The tokens stay valid and the Member stays signed in.
  """
  @spec revoke_co_host(Scope.t(), Member.t()) ::
          {:ok, {Member.t(), [binary()]}} | {:error, :not_co_host}
  def revoke_co_host(%Scope{} = actor, %Member{} = member) do
    Repo.transact(fn ->
      if co_host?(actor) do
        member = set_co_host!(member, false)
        {:ok, {member, list_session_tokens(member)}}
      else
        {:error, :not_co_host}
      end
    end)
  end

  @doc """
  Grants the Co-host flag to the Member with the given email, for the release command.
  """
  @spec grant_co_host_by_email!(String.t()) :: Member.t()
  def grant_co_host_by_email!(email) do
    member = Repo.get_by!(Member, email: email)

    member
    |> Changeset.change(co_host: true)
    |> Repo.update!()
  end

  defp set_co_host!(%Member{id: id}, co_host) do
    Member
    |> Repo.get!(id)
    |> Changeset.change(co_host: co_host)
    |> Repo.update!()
  end

  @doc """
  Whether the scope's Member is a Co-host, checked against the database.
  """
  @spec co_host?(Scope.t()) :: boolean()
  def co_host?(%Scope{member: %Member{id: id}}) do
    Repo.exists?(from m in Member, where: m.id == ^id and m.co_host)
  end

  @doc """
  Lists every Co-host.
  """
  @spec list_co_hosts() :: [Member.t()]
  def list_co_hosts do
    Repo.all(from m in Member, where: m.co_host, order_by: m.id)
  end

  defp list_session_tokens(%Member{id: id}) do
    Repo.all(
      from t in MemberToken,
        where: t.member_id == ^id and t.context == "session",
        select: t.token
    )
  end

  ## Session

  @doc """
  Generates a session token.
  """
  def generate_member_session_token(member) do
    {token, member_token} = MemberToken.build_session_token(member)
    Repo.insert!(member_token)
    token
  end

  @doc """
  Gets the member with the given signed token.

  If the token is valid `{member, token_inserted_at}` is returned, otherwise `nil` is returned.
  """
  def get_member_by_session_token(token) do
    Repo.one(session_member_query(token))
  end

  defp session_member_query(token) do
    from t in MemberToken,
      join: member in assoc(t, :member),
      where: t.token == ^token and t.context == "session",
      where: t.inserted_at > ago(@session_validity_in_days, "day"),
      select: {member, t.inserted_at}
  end

  @doc """
  Deletes the signed token with the given context.
  """
  def delete_member_session_token(token) do
    Repo.delete_all(from(MemberToken, where: [token: ^token, context: "session"]))
    :ok
  end
end

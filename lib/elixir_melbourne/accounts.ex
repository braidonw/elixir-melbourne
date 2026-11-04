defmodule ElixirMelbourne.Accounts do
  @moduledoc """
  Members and their sign-in.
  """

  import Ecto.Query, warn: false

  require Logger

  alias Ecto.Changeset
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.MemberToken
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Accounts.SignInEmailWorker
  alias ElixirMelbourne.Events
  alias ElixirMelbourne.Proposals
  alias ElixirMelbourne.Repo

  @session_validity_in_days 14
  @magic_link_validity_in_minutes 15
  @sign_in_emails_per_hour 50
  @sign_in_emails_per_member_per_hour 3
  @unsubscribe_salt "unsubscribe"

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
      [member] -> {:ok, link_github!(member, identity)}
      [_, _ | _] -> {:error, :ambiguous_email}
      [] -> sign_up_prefill(identity)
    end
  end

  defp link_github!(%Member{confirmed_at: nil} = member, identity) do
    member
    |> Changeset.change(
      github_id: identity.id,
      confirmed_at: DateTime.utc_now(:second),
      display_name: display_name(identity)
    )
    |> Repo.update!()
  end

  defp link_github!(%Member{} = member, identity) do
    member |> Changeset.change(github_id: identity.id) |> Repo.update!()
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
  Lists confirmed Members by display name, ignoring case.
  """
  @spec list_members() :: [Member.t()]
  def list_members do
    Repo.all(
      from m in Member,
        where: not is_nil(m.confirmed_at),
        order_by: fragment("? COLLATE NOCASE", m.display_name)
    )
  end

  @doc """
  Searches confirmed Members by part of their display name, ignoring case.

  Returns at most 8, by display name. A blank query returns none.
  """
  @spec search_members(String.t()) :: [%{id: integer(), display_name: String.t()}]
  def search_members(query) when is_binary(query) do
    case query |> String.slice(0, 80) |> String.trim() do
      "" ->
        []

      term ->
        Repo.all(
          from m in Member,
            where: not is_nil(m.confirmed_at),
            where: like(m.display_name, ^"%#{term}%"),
            order_by: [fragment("? COLLATE NOCASE", m.display_name), m.id],
            limit: 8,
            select: %{id: m.id, display_name: m.display_name}
        )
    end
  end

  @doc """
  Looks up confirmed Members by id, for at most the first 20 ids. Unknown, unconfirmed and Former Members are left out.
  """
  @spec list_confirmed_members([integer()]) :: [%{id: integer(), display_name: String.t()}]
  def list_confirmed_members(ids) do
    Repo.all(
      from m in Member,
        where: m.id in ^Enum.take(ids, 20),
        where: not is_nil(m.confirmed_at),
        select: %{id: m.id, display_name: m.display_name}
    )
  end

  @type directory_status :: :hiring | :looking_for_work | :happy_to_mentor | :open_to_speaking
  @type directory_member :: %{
          id: integer(),
          display_name: String.t(),
          role: String.t() | nil,
          company: String.t() | nil,
          github_url: String.t() | nil,
          linkedin_url: String.t() | nil,
          social_url: String.t() | nil,
          website_url: String.t() | nil,
          hiring: boolean(),
          looking_for_work: boolean(),
          happy_to_mentor: boolean(),
          open_to_speaking: boolean()
        }

  @doc """
  Lists the Visible Members for the Member Directory, optionally narrowed to one Status.

  Only signed-in Members may see it. Only the fields the Directory shows are loaded.
  """
  @spec list_directory_members(Scope.t(), directory_status() | nil) :: [directory_member()]
  def list_directory_members(%Scope{member: %Member{}}, status) do
    Repo.all(
      from m in Member,
        where: m.visible and not is_nil(m.confirmed_at),
        where: ^directory_status_filter(status),
        order_by: [fragment("? COLLATE NOCASE", m.display_name), m.id],
        select: %{
          id: m.id,
          display_name: m.display_name,
          role: m.role,
          company: m.company,
          github_url: m.github_url,
          linkedin_url: m.linkedin_url,
          social_url: m.social_url,
          website_url: m.website_url,
          hiring: m.hiring,
          looking_for_work: m.looking_for_work,
          happy_to_mentor: m.happy_to_mentor,
          open_to_speaking: m.open_to_speaking
        }
    )
  end

  defp directory_status_filter(nil), do: dynamic(true)
  defp directory_status_filter(:hiring), do: dynamic([m], m.hiring)
  defp directory_status_filter(:looking_for_work), do: dynamic([m], m.looking_for_work)
  defp directory_status_filter(:happy_to_mentor), do: dynamic([m], m.happy_to_mentor)
  defp directory_status_filter(:open_to_speaking), do: dynamic([m], m.open_to_speaking)

  @spec get_member!(integer() | String.t()) :: Member.t()
  def get_member!(id), do: Repo.get!(Member, id)

  @doc """
  Lists the ids of the confirmed Members with Announcements on, in Member order.
  """
  @spec list_announcement_member_ids() :: [integer()]
  def list_announcement_member_ids do
    Repo.all(
      from m in Member,
        where: not is_nil(m.confirmed_at) and m.announcements,
        order_by: m.id,
        select: m.id
    )
  end

  @doc """
  Lists those of the given Members who are still confirmed and have Announcements on, in Member order.
  """
  @spec list_announcement_recipients([integer()]) :: [Member.t()]
  def list_announcement_recipients(member_ids) do
    Repo.all(
      from m in Member,
        where: m.id in ^member_ids and not is_nil(m.confirmed_at) and m.announcements,
        order_by: m.id
    )
  end

  ## Profile

  @spec change_profile(Member.t(), map()) :: Changeset.t()
  def change_profile(%Member{} = member, attrs \\ %{}) do
    Member.profile_changeset(member, attrs)
  end

  @doc """
  Updates the signed-in Member's own profile, loading the Member fresh from the database.

  A Member who has left is refused with `{:error, :member_left}`.
  """
  @spec update_profile(Scope.t(), map()) ::
          {:ok, Member.t()} | {:error, Changeset.t() | :member_left}
  def update_profile(%Scope{member: %Member{id: id}}, attrs) do
    update_active_member(id, &Member.profile_changeset(&1, attrs))
  end

  @doc """
  Updates the signed-in Member's own Announcement and Reminder preferences, loading the Member fresh from the database.

  A Member who has left is refused with `{:error, :member_left}`.
  """
  @spec update_email_preferences(Scope.t(), map()) ::
          {:ok, Member.t()} | {:error, Changeset.t() | :member_left}
  def update_email_preferences(%Scope{member: %Member{id: id}}, attrs) do
    update_active_member(id, &Member.email_preferences_changeset(&1, attrs))
  end

  defp update_active_member(id, build_changeset) do
    Repo.transact(fn ->
      case Repo.get!(Member, id) do
        %Member{left_at: nil} = member -> member |> build_changeset.() |> Repo.update()
        %Member{} -> {:error, :member_left}
      end
    end)
  end

  @spec change_email_preferences(Member.t(), map()) :: Changeset.t()
  def change_email_preferences(%Member{} = member, attrs \\ %{}) do
    Member.email_preferences_changeset(member, attrs)
  end

  ## Leaving

  @doc """
  Turns the signed-in Member into a Former Member, loading the Member fresh from the database.

  Their Speaker rows become guests under their current display name. Their Proposals go, except Scheduled ones that still have a Talk. Their sign-in and session tokens are deleted and their profile and email are scrubbed. RSVPs stay.

  Returns the session tokens so the caller can disconnect open LiveViews.
  """
  @spec leave(Scope.t()) :: {:ok, [binary()]} | {:error, :already_left}
  def leave(%Scope{member: %Member{id: id}}) do
    Repo.transact(fn ->
      case Repo.get!(Member, id) do
        %Member{left_at: nil} = member -> {:ok, leave!(member)}
        %Member{} -> {:error, :already_left}
      end
    end)
  end

  defp all_tokens_query(%Member{id: member_id}) do
    from t in MemberToken, where: t.member_id == ^member_id
  end

  defp leave!(%Member{id: id, display_name: display_name} = member) do
    Events.anonymise_speakers!(id, display_name)
    Proposals.delete_unscheduled_and_clear_notes!(id)
    session_tokens = list_session_tokens(member)
    Repo.delete_all(all_tokens_query(member))
    member |> Member.leave_changeset() |> Repo.update!()
    session_tokens
  end

  ## Unsubscribe

  @doc """
  Signs a token for the one-click unsubscribe link of an Announcement or Reminder.

  The token carries the Member and the kind of email and never expires. Rotating the secret key base invalidates every token.
  """
  @spec unsubscribe_token(Member.t(), :announcements | :reminders) :: String.t()
  def unsubscribe_token(%Member{id: id}, kind) when kind in [:announcements, :reminders] do
    Phoenix.Token.sign(
      ElixirMelbourneWeb.Endpoint,
      @unsubscribe_salt,
      %{"member_id" => id, "email" => Atom.to_string(kind)}
    )
  end

  @doc """
  Switches off the kind of email an unsubscribe token names, for the Member it names.

  Needs no sign-in. A token that is forged, malformed or for a Member who no longer exists is invalid.
  """
  @spec unsubscribe(term()) ::
          {:ok, Member.t(), :announcements | :reminders} | {:error, :invalid}
  def unsubscribe(token) do
    case Phoenix.Token.verify(ElixirMelbourneWeb.Endpoint, @unsubscribe_salt, token,
           max_age: :infinity
         ) do
      {:ok, %{"member_id" => id, "email" => "announcements"}} ->
        switch_off(id, :announcements)

      {:ok, %{"member_id" => id, "email" => "reminders"}} ->
        switch_off(id, :reminders)

      {:error, _reason} ->
        {:error, :invalid}
    end
  end

  defp switch_off(member_id, kind) do
    case Repo.get(Member, member_id) do
      %Member{} = member ->
        {:ok, member |> Changeset.change([{kind, false}]) |> Repo.update!(), kind}

      nil ->
        {:error, :invalid}
    end
  end

  ## Co-hosts

  @doc """
  Grants the Co-host flag. Only a Co-host may do this, checked against the database. A Member who has left is refused.
  """
  @spec grant_co_host(Scope.t(), Member.t()) ::
          {:ok, Member.t()} | {:error, :not_co_host | :member_left}
  def grant_co_host(%Scope{} = actor, %Member{id: id}) do
    Repo.transact(fn ->
      if co_host?(actor) do
        case Repo.get!(Member, id) do
          %Member{left_at: nil} = member ->
            {:ok, member |> Changeset.change(co_host: true) |> Repo.update!()}

          %Member{} ->
            {:error, :member_left}
        end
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
  Lists every Co-host who has not left.
  """
  @spec list_co_hosts() :: [Member.t()]
  def list_co_hosts do
    Repo.all(from m in Member, where: m.co_host and is_nil(m.left_at), order_by: m.id)
  end

  defp list_session_tokens(%Member{id: id}) do
    Repo.all(
      from t in MemberToken,
        where: t.member_id == ^id and t.context == "session",
        select: t.token
    )
  end

  ## Magic link

  @spec change_sign_up(map()) :: Changeset.t()
  def change_sign_up(attrs \\ %{}), do: Member.sign_up_changeset(attrs)

  @doc """
  Signs a visitor up and emails them a sign-in link.

  An email that already belongs to a Member gets a sign-in link instead of an error,
  so the result never reveals which addresses are registered.
  """
  @spec sign_up(map()) :: :ok | {:error, Changeset.t()}
  def sign_up(attrs) do
    changeset = change_sign_up(attrs)

    case Changeset.apply_action(changeset, :validate) do
      {:ok, %Member{email: email}} ->
        {:ok, :ok} = Repo.transact(fn -> {:ok, register_and_email(changeset, email)} end)
        :ok

      {:error, %Changeset{} = changeset} ->
        {:error, changeset}
    end
  end

  defp register_and_email(changeset, email) do
    if sign_in_ceiling_reached?() do
      :ok
    else
      member = Repo.get_by(Member, email: email) || Repo.insert!(changeset)
      enqueue_sign_in_email(member)
      :ok
    end
  end

  @doc """
  Emails a sign-in link to the Member with the given address, if there is one.

  Always returns `:ok`, so the result never reveals which addresses are registered.
  """
  @spec request_sign_in_link(String.t()) :: :ok
  def request_sign_in_link(email) when is_binary(email) do
    email = String.trim(email)

    if String.length(email) <= Member.email_max_length() and String.contains?(email, "@") do
      case Repo.get_by(Member, email: email) do
        %Member{} = member -> request_link_for(member)
        nil -> :ok
      end
    else
      :ok
    end
  end

  defp request_link_for(%Member{} = member) do
    if sign_in_ceiling_reached?() do
      :ok
    else
      enqueue_sign_in_email(member)
      :ok
    end
  end

  defp enqueue_sign_in_email(%Member{id: member_id}) do
    if count_recent_sign_in_emails(member_id) >= @sign_in_emails_per_member_per_hour do
      Logger.warning("Sign-in email limit reached for a Member")
    else
      SignInEmailWorker.enqueue!(member_id)
    end
  end

  defp sign_in_ceiling_reached? do
    reached? = count_recent_sign_in_emails() >= @sign_in_emails_per_hour
    if reached?, do: Logger.warning("Sign-in email ceiling reached")
    reached?
  end

  defp count_recent_sign_in_emails do
    Repo.aggregate(recent_sign_in_emails_query(), :count)
  end

  defp count_recent_sign_in_emails(member_id) do
    Repo.aggregate(
      from(j in recent_sign_in_emails_query(),
        where: fragment("json_extract(?, '$.member_id')", j.args) == ^member_id
      ),
      :count
    )
  end

  defp recent_sign_in_emails_query do
    worker = inspect(SignInEmailWorker)
    from j in Oban.Job, where: j.worker == ^worker and j.inserted_at > ago(1, "hour")
  end

  @doc """
  How long a magic-link token works.
  """
  @spec magic_link_validity_in_minutes() :: pos_integer()
  def magic_link_validity_in_minutes, do: @magic_link_validity_in_minutes

  @doc """
  Creates a magic-link token for the Member and returns the URL-safe token to email.
  """
  @spec generate_magic_link_token(Member.t()) :: String.t()
  def generate_magic_link_token(%Member{} = member) do
    {token, member_token} = MemberToken.build_magic_link_token(member)
    Repo.insert!(member_token)
    token
  end

  @doc """
  Gets the Member for a valid magic-link token without using the token up.
  """
  @spec get_member_by_magic_link_token(term()) :: Member.t() | nil
  def get_member_by_magic_link_token(token) do
    case MemberToken.magic_link_hash(token) do
      {:ok, hash} ->
        case Repo.one(magic_link_query(hash)) do
          {member, _member_token} -> member
          nil -> nil
        end

      :error ->
        nil
    end
  end

  @doc """
  Signs in with a magic-link token. The token works once, and confirms the Member's email.
  """
  @spec sign_in_with_magic_link(term()) :: {:ok, Member.t()} | :error
  def sign_in_with_magic_link(token) do
    case MemberToken.magic_link_hash(token) do
      {:ok, hash} -> consume_magic_link(hash)
      :error -> :error
    end
  end

  defp consume_magic_link(hash) do
    result =
      Repo.transact(fn ->
        case Repo.one(magic_link_query(hash)) do
          {member, _member_token} ->
            Repo.delete_all(login_tokens_query(member))
            {:ok, confirm_member!(member)}

          nil ->
            {:error, :invalid_token}
        end
      end)

    case result do
      {:ok, member} -> {:ok, member}
      {:error, :invalid_token} -> :error
    end
  end

  defp login_tokens_query(%Member{id: member_id}) do
    from t in MemberToken, where: t.member_id == ^member_id and t.context == "login"
  end

  defp magic_link_query(hash) do
    from t in MemberToken,
      join: member in assoc(t, :member),
      where: t.token == ^hash and t.context == "login",
      where: t.inserted_at > ago(@magic_link_validity_in_minutes, "minute"),
      where: t.sent_to == member.email,
      select: {member, t}
  end

  defp confirm_member!(%Member{confirmed_at: nil} = member) do
    member |> Changeset.change(confirmed_at: DateTime.utc_now(:second)) |> Repo.update!()
  end

  defp confirm_member!(%Member{} = member), do: member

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

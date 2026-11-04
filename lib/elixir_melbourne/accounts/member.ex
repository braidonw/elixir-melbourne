defmodule ElixirMelbourne.Accounts.Member do
  use Ecto.Schema
  import Ecto.Changeset

  schema "members" do
    field :email, :string
    field :display_name, :string
    field :github_id, :integer
    field :github_url, :string
    field :announcements, :boolean, default: true
    field :reminders, :boolean, default: true
    field :co_host, :boolean, default: false
    field :role, :string
    field :company, :string
    field :linkedin_url, :string
    field :social_url, :string
    field :website_url, :string
    field :hiring, :boolean, default: false
    field :looking_for_work, :boolean, default: false
    field :happy_to_mentor, :boolean, default: false
    field :open_to_speaking, :boolean, default: false
    field :visible, :boolean, default: false
    field :confirmed_at, :utc_datetime
    field :left_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for a new Member from a GitHub sign-in.

  Email and GitHub id come from the prefill only. Only the display name and
  GitHub link are cast from `attrs`.
  """
  def github_registration_changeset(prefill, attrs) do
    %{email: email, github_id: github_id} = prefill

    %__MODULE__{
      email: email,
      github_id: github_id,
      display_name: prefill.display_name,
      github_url: prefill.github_url,
      confirmed_at: DateTime.utc_now(:second)
    }
    |> cast(attrs, [:display_name, :github_url])
    |> validate_required([:display_name])
    |> validate_length(:display_name, max: 80)
    |> validate_length(:github_url, max: 200)
    |> validate_change(:github_url, &validate_github_url/2)
    |> unique_constraint(:email)
    |> unique_constraint(:github_id)
  end

  @email_max_length 160

  @doc """
  The longest email address a Member can have.
  """
  @spec email_max_length() :: pos_integer()
  def email_max_length, do: @email_max_length

  @doc """
  A changeset for a new unconfirmed Member from the sign-up form.
  """
  def sign_up_changeset(attrs) do
    %__MODULE__{}
    |> cast(attrs, [:email, :display_name])
    |> update_change(:email, &String.trim/1)
    |> validate_required([:email, :display_name])
    |> validate_length(:email, max: @email_max_length)
    |> validate_length(:display_name, max: 80)
    |> validate_format(:email, ~r/^[^@\s]+@[^@\s]+$/, message: "must be an email address")
    |> unique_constraint(:email)
  end

  @profile_fields [
    :display_name,
    :role,
    :company,
    :github_url,
    :linkedin_url,
    :social_url,
    :website_url,
    :hiring,
    :looking_for_work,
    :happy_to_mentor,
    :open_to_speaking,
    :visible
  ]

  @doc """
  A changeset for a Member editing their own profile.

  Email, GitHub id, Co-host and the email preferences are never cast.
  """
  def profile_changeset(%__MODULE__{} = member, attrs) do
    member
    |> cast(attrs, @profile_fields)
    |> validate_required([:display_name])
    |> validate_length(:display_name, max: 80)
    |> validate_length(:role, max: 80)
    |> validate_length(:company, max: 80)
    |> validate_length(:github_url, max: 200)
    |> validate_length(:linkedin_url, max: 200)
    |> validate_length(:social_url, max: 200)
    |> validate_length(:website_url, max: 200)
    |> validate_change(:github_url, &validate_github_url/2)
    |> validate_change(:linkedin_url, &validate_https_url/2)
    |> validate_change(:social_url, &validate_https_url/2)
    |> validate_change(:website_url, &validate_https_url/2)
  end

  @doc """
  A changeset for a Member switching their own Announcements and Reminders on or off.
  """
  def email_preferences_changeset(%__MODULE__{} = member, attrs) do
    cast(member, attrs, [:announcements, :reminders])
  end

  @doc """
  A changeset that scrubs a Member who is leaving the site.

  The email becomes a placeholder with no `@`, so no sign-up or sign-in input can match it.
  """
  def leave_changeset(%__MODULE__{id: id} = member) do
    change(member,
      email: "former-#{id}",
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
      confirmed_at: nil,
      left_at: DateTime.utc_now(:second)
    )
  end

  @status_labels [
    hiring: "Hiring",
    looking_for_work: "Looking for work",
    happy_to_mentor: "Happy to mentor",
    open_to_speaking: "Open to speaking"
  ]

  @doc """
  The labels of the Statuses a Member has set, in a fixed order.
  """
  @spec status_labels(%{
          hiring: boolean(),
          looking_for_work: boolean(),
          happy_to_mentor: boolean(),
          open_to_speaking: boolean()
        }) :: [String.t()]
  def status_labels(
        %{hiring: _, looking_for_work: _, happy_to_mentor: _, open_to_speaking: _} = statuses
      ) do
    for {field, label} <- @status_labels, Map.fetch!(statuses, field), do: label
  end

  defp validate_https_url(field, url) do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: host}} when host not in [nil, ""] -> []
      _ -> [{field, "must be a https:// link"}]
    end
  end

  defp validate_github_url(:github_url, url) do
    case URI.new(url) do
      {:ok, %URI{scheme: "https", host: "github.com", path: path}}
      when path not in [nil, "", "/"] ->
        []

      _ ->
        [github_url: "must be a https://github.com link"]
    end
  end
end

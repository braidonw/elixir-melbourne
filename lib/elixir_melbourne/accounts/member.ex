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
      github_url: prefill.github_url
    }
    |> cast(attrs, [:display_name, :github_url])
    |> validate_required([:display_name])
    |> validate_length(:display_name, max: 80)
    |> validate_length(:github_url, max: 200)
    |> validate_change(:github_url, &validate_github_url/2)
    |> unique_constraint(:email)
    |> unique_constraint(:github_id)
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

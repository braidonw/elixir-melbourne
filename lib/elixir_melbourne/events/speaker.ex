defmodule ElixirMelbourne.Events.Speaker do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Events.Talk

  schema "speakers" do
    field :name, :string
    field :link_url, :string

    belongs_to :talk, Talk
    belongs_to :member, Member

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for one Speaker.

  A Speaker is either a Member, with no name or link, or a guest with a name and
  an optional https link.
  """
  def changeset(speaker, attrs) do
    speaker
    |> cast(attrs, [:member_id, :name, :link_url])
    |> validate_length(:name, max: 80)
    |> validate_length(:link_url, max: 500)
    |> validate_change(:link_url, &validate_https_url/2)
    |> validate_member_or_guest()
  end

  @doc """
  The name to show for a Speaker. The Member must be preloaded for a linked Speaker.
  """
  @spec display_name(t()) :: String.t()
  def display_name(%__MODULE__{member_id: nil, name: name}), do: name
  def display_name(%__MODULE__{member: %Member{display_name: name}}), do: name

  defp validate_member_or_guest(changeset) do
    member_id = get_field(changeset, :member_id)
    name = get_field(changeset, :name)
    link_url = get_field(changeset, :link_url)

    cond do
      is_nil(member_id) and is_nil(name) ->
        add_error(changeset, :name, "choose a Member or enter a guest name")

      not is_nil(member_id) and not is_nil(name) ->
        add_error(changeset, :name, "leave the guest fields empty when choosing a Member")

      not is_nil(member_id) and not is_nil(link_url) ->
        add_error(changeset, :link_url, "leave the guest fields empty when choosing a Member")

      true ->
        changeset
    end
  end

  defp validate_https_url(field, value) do
    if https_url?(value), do: [], else: [{field, "must be an https link"}]
  end

  defp https_url?(value) do
    match?(
      {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "",
      URI.new(value)
    )
  end
end

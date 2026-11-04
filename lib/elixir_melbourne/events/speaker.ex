defmodule ElixirMelbourne.Events.Speaker do
  use Ecto.Schema

  import Ecto.Changeset

  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Events.Talk

  schema "speakers" do
    field :name, :string
    field :link_url, :string
    field :kind, Ecto.Enum, values: [:member, :guest], virtual: true

    belongs_to :talk, Talk
    belongs_to :member, Member

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc """
  A changeset for one Speaker.

  A `:member` Speaker needs a Member and has no name or link. A `:guest` Speaker needs a
  name and has no Member, with an optional https link. Without a `kind` it is derived by
  `kind/1`. The fields of the other kind are cleared.
  """
  def changeset(speaker, attrs) do
    speaker
    |> cast(attrs, [:kind, :member_id, :name, :link_url])
    |> apply_kind()
    |> validate_length(:name, max: 80)
    |> validate_length(:link_url, max: 500)
    |> validate_change(:link_url, &validate_https_url/2)
  end

  @doc """
  Whether a Speaker is a `:guest`, with a name and no Member, or otherwise a `:member`.

  Without a `kind`, a name given alongside a `member_id` is dropped.
  """
  @spec kind(t()) :: :member | :guest
  def kind(%__MODULE__{name: name, member_id: member_id}) do
    if is_binary(name) and is_nil(member_id), do: :guest, else: :member
  end

  @doc """
  The name to show for a Speaker. The Member must be preloaded for a linked Speaker.
  """
  @spec display_name(t()) :: String.t()
  def display_name(%__MODULE__{member_id: nil, name: name}), do: name
  def display_name(%__MODULE__{member: %Member{display_name: name}}), do: name

  defp apply_kind(changeset) do
    kind = get_field(changeset, :kind) || changeset |> apply_changes() |> kind()
    changeset = put_change(changeset, :kind, kind)

    case kind do
      :member ->
        changeset
        |> put_change(:name, nil)
        |> put_change(:link_url, nil)
        |> require_member()

      :guest ->
        changeset
        |> put_change(:member_id, nil)
        |> validate_required(:name)
    end
  end

  defp require_member(changeset) do
    if is_nil(get_field(changeset, :member_id)) do
      add_error(changeset, :member_id, "choose a Member", validation: :required)
    else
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

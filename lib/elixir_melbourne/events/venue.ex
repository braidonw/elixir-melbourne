defmodule ElixirMelbourne.Events.Venue do
  use Ecto.Schema

  import Ecto.Changeset

  schema "venues" do
    field :name, :string
    field :address, :string
    field :access_notes, :string
    field :map_url, :string

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  def changeset(venue, attrs) do
    venue
    |> cast(attrs, [:name, :address, :access_notes, :map_url])
    |> validate_required([:name, :address])
    |> validate_length(:name, max: 120)
    |> validate_length(:address, max: 300)
    |> validate_length(:access_notes, max: 2000)
    |> validate_length(:map_url, max: 500)
    |> validate_change(:map_url, &validate_https_url/2)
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

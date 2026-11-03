defmodule ElixirMelbourne.Repo.Migrations.CreateVenues do
  use Ecto.Migration

  def change do
    create table(:venues) do
      add :name, :string, null: false
      add :address, :string, null: false
      add :access_notes, :text
      add :map_url, :string

      timestamps(type: :utc_datetime)
    end
  end
end

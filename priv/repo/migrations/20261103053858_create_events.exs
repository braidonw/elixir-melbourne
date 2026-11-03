defmodule ElixirMelbourne.Repo.Migrations.CreateEvents do
  use Ecto.Migration

  def change do
    create table(:events) do
      add :title, :string, null: false
      add :description, :text, null: false
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime, null: false
      add :state, :string, null: false, default: "draft"
      add :published_at, :utc_datetime
      add :stream_url, :string
      add :venue_id, references(:venues, on_delete: :restrict), null: false

      timestamps(type: :utc_datetime)
    end

    create index(:events, [:venue_id])
  end
end

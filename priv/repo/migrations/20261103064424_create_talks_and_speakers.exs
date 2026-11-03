defmodule ElixirMelbourne.Repo.Migrations.CreateTalksAndSpeakers do
  use Ecto.Migration

  def change do
    create table(:talks) do
      add :event_id, references(:events, on_delete: :restrict), null: false
      add :title, :string, null: false
      add :abstract, :text, null: false
      add :length, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:talks, [:event_id])

    create table(:speakers) do
      add :talk_id, references(:talks, on_delete: :delete_all), null: false
      add :member_id, references(:members, on_delete: :restrict)
      add :name, :string
      add :link_url, :string

      timestamps(type: :utc_datetime)
    end

    create index(:speakers, [:talk_id])
    create index(:speakers, [:member_id])
  end
end

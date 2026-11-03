defmodule ElixirMelbourne.Repo.Migrations.CreateMembers do
  use Ecto.Migration

  def change do
    create table(:members) do
      add :email, :string, null: false, collate: :nocase
      add :display_name, :string, null: false
      add :github_id, :integer
      add :github_url, :string
      add :announcements, :boolean, null: false, default: true
      add :reminders, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:members, [:email])
    create unique_index(:members, [:github_id])

    create table(:members_tokens) do
      add :member_id, references(:members, on_delete: :delete_all), null: false
      add :token, :binary, null: false, size: 32
      add :context, :string, null: false
      add :authenticated_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:members_tokens, [:member_id])
    create unique_index(:members_tokens, [:context, :token])
  end
end

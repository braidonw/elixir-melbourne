defmodule ElixirMelbourne.Repo.Migrations.CreateRsvps do
  use Ecto.Migration

  def change do
    create table(:rsvps) do
      add :event_id, references(:events, on_delete: :restrict), null: false
      add :member_id, references(:members, on_delete: :restrict), null: false
      add :state, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:rsvps, [:event_id, :member_id])
  end
end

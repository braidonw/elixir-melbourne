defmodule ElixirMelbourne.Repo.Migrations.CreateProposals do
  use Ecto.Migration

  def change do
    create table(:proposals) do
      add :member_id, references(:members, on_delete: :restrict), null: false
      add :title, :string, null: false
      add :abstract, :text, null: false
      add :length, :string, null: false
      add :state, :string, null: false, default: "submitted"
      add :notes, :text

      timestamps(type: :utc_datetime)
    end

    create index(:proposals, [:member_id])
  end
end

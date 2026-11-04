defmodule ElixirMelbourne.Repo.Migrations.AddTalkToProposals do
  use Ecto.Migration

  def change do
    alter table(:proposals) do
      add :talk_id, references(:talks, on_delete: :nilify_all)
    end

    create unique_index(:proposals, [:talk_id])
  end
end

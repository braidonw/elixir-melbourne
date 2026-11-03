defmodule ElixirMelbourne.Repo.Migrations.AddCoHostToMembers do
  use Ecto.Migration

  def change do
    alter table(:members) do
      add :co_host, :boolean, null: false, default: false
    end
  end
end

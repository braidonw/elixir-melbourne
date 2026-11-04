defmodule ElixirMelbourne.Repo.Migrations.AddLeftAtToMembers do
  use Ecto.Migration

  def change do
    alter table(:members) do
      add :left_at, :utc_datetime
    end
  end
end

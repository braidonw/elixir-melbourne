defmodule ElixirMelbourne.Repo.Migrations.AddMagicLinkColumns do
  use Ecto.Migration

  def up do
    alter table(:members) do
      add :confirmed_at, :utc_datetime
    end

    alter table(:members_tokens) do
      add :sent_to, :string
    end

    execute "UPDATE members SET confirmed_at = inserted_at"
  end

  def down do
    alter table(:members_tokens) do
      remove :sent_to
    end

    alter table(:members) do
      remove :confirmed_at
    end
  end
end

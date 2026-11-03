defmodule ElixirMelbourne.Repo.Migrations.AddProfileFieldsToMembers do
  use Ecto.Migration

  def change do
    alter table(:members) do
      add :role, :string
      add :company, :string
      add :linkedin_url, :string
      add :social_url, :string
      add :website_url, :string
      add :hiring, :boolean, null: false, default: false
      add :looking_for_work, :boolean, null: false, default: false
      add :happy_to_mentor, :boolean, null: false, default: false
      add :open_to_speaking, :boolean, null: false, default: false
      add :visible, :boolean, null: false, default: false
    end
  end
end

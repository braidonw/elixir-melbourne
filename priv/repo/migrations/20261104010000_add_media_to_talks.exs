defmodule ElixirMelbourne.Repo.Migrations.AddMediaToTalks do
  use Ecto.Migration

  def change do
    alter table(:talks) do
      add :video_url, :string
      add :slides_url, :string
    end
  end
end

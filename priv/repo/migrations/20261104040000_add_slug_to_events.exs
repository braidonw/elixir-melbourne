defmodule ElixirMelbourne.Repo.Migrations.AddSlugToEvents do
  use Ecto.Migration

  def up do
    alter table(:events) do
      add :slug, :string
    end

    flush()
    backfill_slugs()

    create unique_index(:events, [:slug])
  end

  def down do
    drop unique_index(:events, [:slug])

    alter table(:events) do
      remove :slug
    end
  end

  defp backfill_slugs do
    %{rows: rows} = repo().query!("SELECT id, starts_at FROM events ORDER BY starts_at, id")
    now = DateTime.to_iso8601(DateTime.utc_now(:second))

    Enum.reduce(rows, MapSet.new(), fn [id, starts_at], taken ->
      slug = starts_at |> month_slug() |> next_free(taken)
      repo().query!("UPDATE events SET slug = ?, updated_at = ? WHERE id = ?", [slug, now, id])
      MapSet.put(taken, slug)
    end)
  end

  defp month_slug(starts_at) do
    {:ok, utc, 0} = DateTime.from_iso8601(starts_at)
    local = DateTime.shift_zone!(utc, "Australia/Melbourne", Tz.TimeZoneDatabase)
    local |> Calendar.strftime("%b-%Y") |> String.downcase()
  end

  defp next_free(base, taken) do
    suffixed = Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{base}-#{&1}")
    Enum.find(Stream.concat([base], suffixed), &(&1 not in taken))
  end
end

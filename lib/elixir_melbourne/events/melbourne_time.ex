defmodule ElixirMelbourne.Events.MelbourneTime do
  @moduledoc """
  Converts between Melbourne wall-clock time and UTC.
  """

  @zone "Australia/Melbourne"

  @doc """
  Converts Melbourne wall-clock time to UTC.

  Times that are skipped or repeated by a daylight saving change are refused.
  """
  @spec to_utc(NaiveDateTime.t()) :: {:ok, DateTime.t()} | {:error, :daylight_saving}
  def to_utc(%NaiveDateTime{} = naive) do
    case DateTime.from_naive(naive, @zone) do
      {:ok, local} -> {:ok, DateTime.shift_zone!(local, "Etc/UTC")}
      {:ambiguous, _first, _second} -> {:error, :daylight_saving}
      {:gap, _before, _after} -> {:error, :daylight_saving}
    end
  end

  @doc """
  The UTC start of a Melbourne date and the UTC start of the next one.
  """
  @spec day_range(Date.t()) :: {DateTime.t(), DateTime.t()}
  def day_range(%Date{} = date) do
    {midnight_utc(date), midnight_utc(Date.add(date, 1))}
  end

  defp midnight_utc(date) do
    date |> DateTime.new!(~T[00:00:00], @zone) |> DateTime.shift_zone!("Etc/UTC")
  end

  @spec to_local(DateTime.t()) :: DateTime.t()
  def to_local(%DateTime{} = utc), do: DateTime.shift_zone!(utc, @zone)
end

defmodule ElixirMelbourneWeb.EventTime do
  @moduledoc """
  Formats Event times in Melbourne time.
  """

  alias ElixirMelbourne.Events.MelbourneTime

  @doc """
  Formats a start and end, for example `Tuesday 18 November 2026, 6:00pm to 9:00pm`.

  An end on a later Melbourne date carries its own date.
  """
  @spec range(DateTime.t(), DateTime.t()) :: String.t()
  def range(starts_at, ends_at) do
    starts = MelbourneTime.to_local(starts_at)
    ends = MelbourneTime.to_local(ends_at)

    if DateTime.to_date(starts) == DateTime.to_date(ends) do
      "#{date_time(starts)} to #{time(ends)}"
    else
      "#{date_time(starts)} to #{date_time(ends)}"
    end
  end

  @doc """
  Formats a single moment, for example `Tuesday 18 November 2026, 6:00pm`.
  """
  @spec moment(DateTime.t()) :: String.t()
  def moment(datetime), do: datetime |> MelbourneTime.to_local() |> date_time()

  @doc """
  Formats the date of a moment, for example `18 November 2026`.
  """
  @spec date(DateTime.t()) :: String.t()
  def date(datetime), do: datetime |> MelbourneTime.to_local() |> Calendar.strftime("%-d %B %Y")

  @doc """
  Formats the three-letter month of a moment, for example `Nov`.
  """
  @spec month(DateTime.t()) :: String.t()
  def month(datetime), do: datetime |> MelbourneTime.to_local() |> Calendar.strftime("%b")

  @doc """
  Returns the day of the month of a moment in Melbourne time.
  """
  @spec day(DateTime.t()) :: pos_integer()
  def day(datetime), do: MelbourneTime.to_local(datetime).day

  defp date_time(local), do: Calendar.strftime(local, "%A %-d %B %Y, %-I:%M%P")
  defp time(local), do: Calendar.strftime(local, "%-I:%M%P")
end

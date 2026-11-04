defmodule ElixirMelbourneWeb.ProposalComponents do
  @moduledoc """
  Components shared by the Proposal pages.
  """

  use ElixirMelbourneWeb, :html

  @doc """
  Renders a Proposal's state as a badge.
  """
  attr :id, :string, required: true
  attr :proposal, :map, required: true

  def state_badge(assigns) do
    ~H"""
    <span
      id={@id}
      class={["badge self-start font-semibold whitespace-nowrap", state_class(@proposal.state)]}
    >
      {state_label(@proposal.state)}
    </span>
    """
  end

  defp state_label(:submitted), do: "Submitted"
  defp state_label(:accepted), do: "Accepted"
  defp state_label(:declined), do: "Declined"
  defp state_label(:withdrawn), do: "Withdrawn"
  defp state_label(:scheduled), do: "Scheduled"

  defp state_class(:submitted), do: "badge-neutral"
  defp state_class(:accepted), do: "badge-success"
  defp state_class(:declined), do: "badge-error badge-soft"
  defp state_class(:withdrawn), do: "badge-ghost"
  defp state_class(:scheduled), do: "badge-info"
end

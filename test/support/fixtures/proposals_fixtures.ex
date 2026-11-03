defmodule ElixirMelbourne.ProposalsFixtures do
  @moduledoc """
  Test helpers for creating Proposals.
  """

  alias ElixirMelbourne.Proposals.Proposal
  alias ElixirMelbourne.Repo

  def proposal_fixture(member, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        member_id: member.id,
        title: "Proposal #{System.unique_integer([:positive])}",
        abstract: "All about Elixir.",
        length: :full
      })

    Proposal |> struct!(attrs) |> Repo.insert!()
  end
end

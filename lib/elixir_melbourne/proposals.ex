defmodule ElixirMelbourne.Proposals do
  @moduledoc """
  Proposals to give a Talk, the Co-host notes on them and the emails about them.

  A Proposal is private to its author and Co-hosts. Authors edit it while Submitted and
  withdraw it while Submitted or Accepted. Co-hosts accept it while Submitted and decline it
  while Submitted or Accepted. Every transition reloads the Proposal inside a transaction, so
  a refused one returns `{:error, :invalid_transition}` and sends nothing.
  """

  import Ecto.Query

  alias Ecto.Changeset
  alias ElixirMelbourne.Accounts
  alias ElixirMelbourne.Accounts.Member
  alias ElixirMelbourne.Accounts.Scope
  alias ElixirMelbourne.Proposals.EmailWorker
  alias ElixirMelbourne.Proposals.Proposal
  alias ElixirMelbourne.Repo

  @spec change_proposal(Proposal.t(), map()) :: Changeset.t()
  def change_proposal(%Proposal{} = proposal, attrs \\ %{}) do
    Proposal.author_changeset(proposal, attrs)
  end

  @spec change_notes(Proposal.t(), map()) :: Changeset.t()
  def change_notes(%Proposal{} = proposal, attrs \\ %{}) do
    Proposal.notes_changeset(proposal, attrs)
  end

  @doc """
  Submits a Proposal for the scope's Member and emails every other Co-host.
  """
  @spec create_proposal(Scope.t(), map()) :: {:ok, Proposal.t()} | {:error, Changeset.t()}
  def create_proposal(%Scope{member: %Member{id: member_id}}, attrs) do
    Repo.transact(fn ->
      with {:ok, proposal} <-
             %Proposal{member_id: member_id}
             |> Proposal.author_changeset(attrs)
             |> Repo.insert() do
        for co_host <- Accounts.list_co_hosts(), co_host.id != member_id do
          EmailWorker.enqueue!(:submitted, proposal, co_host.id)
        end

        {:ok, proposal}
      end
    end)
  end

  @doc """
  Edits the title, abstract and length of the author's own Submitted Proposal.
  """
  @spec update_proposal(Scope.t(), Proposal.t(), map()) ::
          {:ok, Proposal.t()} | {:error, Changeset.t() | :not_author | :invalid_transition}
  def update_proposal(%Scope{} = scope, %Proposal{} = proposal, attrs) do
    as_author(scope, proposal, fn
      %Proposal{state: :submitted} = stored ->
        stored |> Proposal.author_changeset(attrs) |> Repo.update()

      %Proposal{state: state} when state in [:accepted, :declined, :withdrawn] ->
        {:error, :invalid_transition}
    end)
  end

  @doc """
  Withdraws the author's own Submitted or Accepted Proposal.
  """
  @spec withdraw_proposal(Scope.t(), Proposal.t()) ::
          {:ok, Proposal.t()} | {:error, :not_author | :invalid_transition}
  def withdraw_proposal(%Scope{} = scope, %Proposal{} = proposal) do
    as_author(scope, proposal, fn
      %Proposal{state: state} = stored when state in [:submitted, :accepted] ->
        {:ok, stored |> Changeset.change(state: :withdrawn) |> Repo.update!()}

      %Proposal{state: state} when state in [:declined, :withdrawn] ->
        {:error, :invalid_transition}
    end)
  end

  @doc """
  Accepts a Submitted Proposal and emails its author.
  """
  @spec accept_proposal(Scope.t(), Proposal.t()) ::
          {:ok, Proposal.t()} | {:error, :not_co_host | :own_proposal | :invalid_transition}
  def accept_proposal(%Scope{} = scope, %Proposal{} = proposal) do
    as_co_host(scope, proposal, fn
      %Proposal{state: :submitted} = stored ->
        accepted = stored |> Changeset.change(state: :accepted) |> Repo.update!()
        EmailWorker.enqueue!(:accepted, accepted, accepted.member_id)
        {:ok, accepted}

      %Proposal{state: state} when state in [:accepted, :declined, :withdrawn] ->
        {:error, :invalid_transition}
    end)
  end

  @doc """
  Declines a Submitted or Accepted Proposal. Nothing is sent.
  """
  @spec decline_proposal(Scope.t(), Proposal.t()) ::
          {:ok, Proposal.t()} | {:error, :not_co_host | :own_proposal | :invalid_transition}
  def decline_proposal(%Scope{} = scope, %Proposal{} = proposal) do
    as_co_host(scope, proposal, fn
      %Proposal{state: state} = stored when state in [:submitted, :accepted] ->
        {:ok, stored |> Changeset.change(state: :declined) |> Repo.update!()}

      %Proposal{state: state} when state in [:declined, :withdrawn] ->
        {:error, :invalid_transition}
    end)
  end

  @doc """
  Sets the notes only Co-hosts see, in any state.
  """
  @spec update_notes(Scope.t(), Proposal.t(), map()) ::
          {:ok, Proposal.t()} | {:error, Changeset.t() | :not_co_host | :own_proposal}
  def update_notes(%Scope{} = scope, %Proposal{} = proposal, attrs) do
    as_co_host(scope, proposal, fn stored ->
      stored |> Proposal.notes_changeset(attrs) |> Repo.update()
    end)
  end

  @doc """
  Lists the scope's Member's own Proposals, newest first.
  """
  @spec list_my_proposals(Scope.t()) :: [Proposal.t()]
  def list_my_proposals(%Scope{member: %Member{id: member_id}}) do
    Repo.all(
      from p in Proposal,
        where: p.member_id == ^member_id,
        order_by: [desc: p.inserted_at, desc: p.id]
    )
  end

  @doc """
  Gets one of the scope's Member's own Proposals.

  Raises `Ecto.NoResultsError` for anyone else's Proposal, Co-hosts included.
  """
  @spec get_my_proposal!(Scope.t(), integer() | String.t()) :: Proposal.t()
  def get_my_proposal!(%Scope{member: %Member{id: member_id}}, id) do
    Repo.one!(from p in Proposal, where: p.id == ^id and p.member_id == ^member_id)
  end

  @doc """
  Lists every Proposal but the scope's Member's own, with its author, newest first.

  Raises `Ecto.NoResultsError` unless the scope is a Co-host.
  """
  @spec list_proposals(Scope.t()) :: [Proposal.t()]
  def list_proposals(%Scope{} = scope) do
    if Scope.co_host?(scope) do
      %Scope{member: %Member{id: member_id}} = scope

      Repo.all(
        from p in Proposal,
          where: p.member_id != ^member_id,
          order_by: [desc: p.inserted_at, desc: p.id],
          preload: :member
      )
    else
      raise Ecto.NoResultsError, queryable: Proposal
    end
  end

  @doc """
  Gets any Proposal but the scope's Member's own, with its author.

  Raises `Ecto.NoResultsError` unless the scope is a Co-host, and for the Co-host's own Proposal.
  """
  @spec get_proposal!(Scope.t(), integer() | String.t()) :: Proposal.t()
  def get_proposal!(%Scope{} = scope, id) do
    if Scope.co_host?(scope) do
      %Scope{member: %Member{id: member_id}} = scope

      Repo.one!(
        from p in Proposal,
          where: p.id == ^id and p.member_id != ^member_id,
          preload: :member
      )
    else
      raise Ecto.NoResultsError, queryable: Proposal
    end
  end

  defp as_author(%Scope{member: %Member{id: member_id}}, %Proposal{id: id}, fun) do
    Repo.transact(fn ->
      case Repo.get!(Proposal, id) do
        %Proposal{member_id: ^member_id} = stored -> fun.(stored)
        %Proposal{} -> {:error, :not_author}
      end
    end)
  end

  defp as_co_host(%Scope{member: %Member{id: member_id}} = scope, %Proposal{id: id}, fun) do
    Repo.transact(fn ->
      if Accounts.co_host?(scope) do
        case Repo.get!(Proposal, id) do
          %Proposal{member_id: ^member_id} -> {:error, :own_proposal}
          %Proposal{} = stored -> fun.(stored)
        end
      else
        {:error, :not_co_host}
      end
    end)
  end
end

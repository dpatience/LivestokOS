defmodule LivestokOs.Agent.Audit do
  @moduledoc """
  Audit trail for agent tool executions.

  Every tool call — read or write, successful or failed — is recorded with
  the conversation, user, farm, arguments, and outcome. This is how a farm
  manager reviews *what the AI worker actually did*.
  """

  import Ecto.Query, warn: false
  import LivestokOs.Pagination

  alias LivestokOs.Repo
  alias LivestokOs.Agent.Audit.AgentAction

  def record(attrs) do
    %AgentAction{}
    |> AgentAction.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Actions for a farm, newest first."
  def list_for_farm(farm_id, opts \\ %{}) do
    from(a in AgentAction,
      where: a.farm_id == ^farm_id,
      order_by: [desc: a.inserted_at, desc: a.id]
    )
    |> paginate(opts)
    |> Repo.all()
  end

  @doc "Recent actions across all farms (admin oversight)."
  def list_recent(limit \\ 100) do
    from(a in AgentAction,
      order_by: [desc: a.inserted_at, desc: a.id],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc "Actions within one conversation, oldest first."
  def list_for_conversation(conversation_id) do
    from(a in AgentAction,
      where: a.conversation_id == ^conversation_id,
      order_by: [asc: a.inserted_at, asc: a.id]
    )
    |> Repo.all()
  end
end

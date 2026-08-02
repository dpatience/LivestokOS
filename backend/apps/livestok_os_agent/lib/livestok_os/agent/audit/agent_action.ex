defmodule LivestokOs.Agent.Audit.AgentAction do
  @moduledoc "One tool execution by the Livestock AI — the audit record."
  use Ecto.Schema
  import Ecto.Changeset

  schema "agent_actions" do
    field :conversation_id, :string
    field :farm_id, :id
    field :user_id, :id
    field :tool_name, :string
    field :tier, :string, default: "read"
    field :arguments, :map, default: %{}
    field :result, :map, default: %{}
    field :status, :string, default: "ok"

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(action, attrs) do
    action
    |> cast(attrs, [
      :conversation_id,
      :farm_id,
      :user_id,
      :tool_name,
      :tier,
      :arguments,
      :result,
      :status
    ])
    |> validate_required([:conversation_id, :farm_id, :tool_name, :tier, :status])
    |> validate_inclusion(:tier, ~w(read write destructive))
    |> validate_inclusion(:status, ~w(ok error))
  end
end

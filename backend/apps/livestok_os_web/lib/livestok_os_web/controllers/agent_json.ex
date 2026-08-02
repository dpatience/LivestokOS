defmodule LivestokOsWeb.AgentJSON do
  @moduledoc false

  def reply(%{reply: reply}) do
    %{
      data: %{
        conversation_id: reply.conversation_id,
        response: reply.response,
        actions: Enum.map(reply.actions, &action_summary/1)
      }
    }
  end

  def actions(%{actions: actions}) do
    %{data: Enum.map(actions, &audit_entry/1)}
  end

  def facts(%{facts: facts}) do
    %{data: Enum.map(facts, &fact_data/1)}
  end

  def fact(%{fact: fact}) do
    %{data: fact_data(fact)}
  end

  def tools(%{tools: tools}) do
    %{data: tools}
  end

  defp action_summary(action) do
    %{
      tool: action.tool,
      status: action.status,
      arguments: action.arguments,
      result: action.result
    }
  end

  defp audit_entry(entry) do
    %{
      id: entry.id,
      conversation_id: entry.conversation_id,
      tool_name: entry.tool_name,
      tier: entry.tier,
      status: entry.status,
      arguments: entry.arguments,
      result: entry.result,
      user_id: entry.user_id,
      at: entry.inserted_at
    }
  end

  defp fact_data(fact) do
    %{
      id: fact.id,
      content: fact.content,
      source: fact.source,
      metadata: fact.metadata,
      recorded_at: fact.inserted_at
    }
  end
end

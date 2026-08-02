defmodule LivestokOs.Agent.Tools do
  @moduledoc """
  The tool registry: every capability of the Livestock AI worker, and the
  single execution path all tool calls go through.

  `execute/3` is the choke point: it looks the tool up, runs it inside the
  caller's farm scope, records the outcome in the `agent_actions` audit
  trail, and returns a JSON-safe result for the LLM. There is no other way
  for the agent to touch the system.
  """

  alias LivestokOs.Agent.{Audit, Tool}
  alias LivestokOs.Agent.Tools.{Actions, Read}

  require Logger

  @doc "Every registered tool."
  def all, do: Read.tools() ++ Actions.tools()

  @doc "Provider-neutral specs to hand to the LLM."
  def specs, do: Enum.map(all(), &Tool.spec/1)

  def fetch(name) do
    case Enum.find(all(), &(&1.name == name)) do
      nil -> {:error, :unknown_tool}
      tool -> {:ok, tool}
    end
  end

  @doc """
  Executes `tool_name` with `arguments` inside `scope`
  (`%{farm_id:, user_id:, conversation_id:}`), auditing the outcome.

  Always returns `{status, result_map}` where `result_map` is JSON-safe —
  errors are turned into messages the LLM can read and act on, never raised.
  """
  def execute(tool_name, arguments, scope) when is_map(arguments) do
    case fetch(tool_name) do
      {:error, :unknown_tool} ->
        {:error, %{error: "Unknown tool '#{tool_name}'."}}

      {:ok, %Tool{} = tool} ->
        {status, result} = run(tool, arguments, scope)
        audit(tool, arguments, scope, status, result)
        {status, result}
    end
  end

  defp run(%Tool{} = tool, arguments, scope) do
    case tool.handler.(arguments, scope) do
      {:ok, result} -> {:ok, result}
      {:error, reason} when is_binary(reason) -> {:error, %{error: reason}}
      {:error, reason} -> {:error, %{error: inspect(reason)}}
    end
  rescue
    exception ->
      Logger.error(
        "Agent tool #{tool.name} crashed: #{Exception.format(:error, exception, __STACKTRACE__)}"
      )

      {:error, %{error: "Tool #{tool.name} failed unexpectedly: #{Exception.message(exception)}"}}
  end

  defp audit(tool, arguments, scope, status, result) do
    Audit.record(%{
      conversation_id: scope[:conversation_id] || "adhoc",
      farm_id: scope.farm_id,
      user_id: scope[:user_id],
      tool_name: tool.name,
      tier: Atom.to_string(tool.tier),
      arguments: arguments,
      result: json_safe(result),
      status: Atom.to_string(status)
    })
  rescue
    exception ->
      # Auditing must never take the agent down, but a silent gap in the
      # audit trail is a real problem — log loudly.
      Logger.error("Agent audit write failed: #{Exception.message(exception)}")
  end

  defp json_safe(term) do
    term
    |> Jason.encode!()
    |> Jason.decode!()
  rescue
    _ -> %{"raw" => inspect(term)}
  end
end

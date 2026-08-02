defmodule LivestokOs.Agent.ScriptedLLM do
  @moduledoc """
  Test double for `LLMClient.chat_with_tools/3` that plays back a scripted
  sequence of responses, letting tests drive the agent loop deterministically
  (e.g. "first call two tools, then answer").
  """

  @table __MODULE__

  def script(responses) when is_list(responses) do
    ensure_table()
    :ets.insert(@table, {:queue, responses})
    :ok
  end

  def chat_with_tools(_messages, _tools, _opts \\ []) do
    ensure_table()

    case :ets.lookup(@table, :queue) do
      [{:queue, [next | rest]}] ->
        :ets.insert(@table, {:queue, rest})
        next

      _ ->
        {:ok, %{content: "Scripted responses exhausted.", tool_calls: []}}
    end
  end

  def chat_completion(_messages, _opts \\ []), do: {:ok, "scripted"}

  def embed(_text), do: {:error, :not_configured}

  defp ensure_table do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:named_table, :public, :set])
    end

    :ok
  rescue
    ArgumentError -> :ok
  end
end

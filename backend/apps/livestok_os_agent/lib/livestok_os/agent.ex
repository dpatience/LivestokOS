defmodule LivestokOs.Agent do
  @moduledoc """
  Public entry point for the Livestock AI worker.

  The web layer (REST controller, Phoenix channel) talks only to this module.
  """

  alias LivestokOs.Agent.{Audit, Memory, Session, Tools}
  alias LivestokOs.AI.LLMConfig

  @doc """
  Sends `message` into the conversation and returns the agent's reply plus
  the actions it took.

      {:ok, %{conversation_id: id, response: text, actions: [...]}}

  A fresh conversation id is generated when none is given.
  """
  def chat(farm_id, user_id, message, conversation_id \\ nil) do
    conversation_id = conversation_id || generate_conversation_id()

    case Session.send_message(conversation_id, farm_id, user_id, message) do
      {:ok, result} ->
        {:ok, Map.put(result, :conversation_id, conversation_id)}

      {:error, :llm_not_configured} ->
        {:ok,
         %{
           conversation_id: conversation_id,
           response: LLMConfig.consult_setup_hint(),
           actions: []
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defdelegate list_actions(farm_id, opts \\ %{}), to: Audit, as: :list_for_farm
  defdelegate list_conversation_actions(conversation_id), to: Audit, as: :list_for_conversation
  defdelegate list_facts(farm_id, opts \\ %{}), to: Memory
  defdelegate remember(farm_id, content, opts \\ []), to: Memory
  defdelegate forget(farm_id, fact_id), to: Memory
  defdelegate tool_specs, to: Tools, as: :specs

  defp generate_conversation_id do
    "conv_" <> (:crypto.strong_rand_bytes(12) |> Base.url_encode64(padding: false))
  end
end

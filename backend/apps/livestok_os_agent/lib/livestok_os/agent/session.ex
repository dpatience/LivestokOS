defmodule LivestokOs.Agent.Session do
  @moduledoc """
  One conversation with the Livestock AI: a GenServer holding the message
  history and running the tool-calling loop.

  Flow per user message:

  1. Rebuild the system prompt (live farm situation + relevant memory).
  2. Ask the LLM with the full tool registry.
  3. Execute any tool calls (audited via `Tools.execute/3`), feed results
     back, and repeat — up to #{8} rounds.
  4. Return the final text plus the list of actions taken this turn.

  Sessions are registered by conversation id under `SessionRegistry` and
  time out after #{30} minutes idle; history is in-memory (the durable
  record is the `agent_actions` audit trail and `farm_facts` memory).
  """

  use GenServer, restart: :transient

  alias LivestokOs.Agent.{Prompt, Tools}

  require Logger

  @max_tool_rounds 8
  @idle_timeout :timer.minutes(30)
  # LLM round-trips plus several tool rounds can be slow.
  @call_timeout :timer.minutes(3)

  # ── public API ────────────────────────────────────────────────────────

  @doc """
  Starts (or returns) the session for a conversation id.

  If the conversation already exists it must belong to the same farm —
  conversation ids can be client-supplied, so this guards against one
  tenant resuming another tenant's session.
  """
  def ensure_started(conversation_id, farm_id, user_id) do
    case Registry.lookup(LivestokOs.Agent.SessionRegistry, conversation_id) do
      [{pid, _}] ->
        case GenServer.call(pid, :farm_id) do
          ^farm_id -> {:ok, pid}
          _other -> {:error, :conversation_owned_by_other_farm}
        end

      [] ->
        DynamicSupervisor.start_child(
          LivestokOs.Agent.SessionSupervisor,
          {__MODULE__, conversation_id: conversation_id, farm_id: farm_id, user_id: user_id}
        )
        |> case do
          {:ok, pid} -> {:ok, pid}
          {:error, {:already_started, pid}} -> {:ok, pid}
          error -> error
        end
    end
  end

  @doc """
  Sends a user message and blocks for the agent's reply.

  Returns `{:ok, %{response: text, actions: [%{tool:, status:, ...}]}}`.
  """
  def send_message(conversation_id, farm_id, user_id, text) do
    with {:ok, pid} <- ensure_started(conversation_id, farm_id, user_id) do
      GenServer.call(pid, {:message, text}, @call_timeout)
    end
  end

  def get_history(conversation_id) do
    case Registry.lookup(LivestokOs.Agent.SessionRegistry, conversation_id) do
      [{pid, _}] -> {:ok, GenServer.call(pid, :history)}
      [] -> {:error, :not_found}
    end
  end

  def start_link(opts) do
    conversation_id = Keyword.fetch!(opts, :conversation_id)

    GenServer.start_link(__MODULE__, opts,
      name: {:via, Registry, {LivestokOs.Agent.SessionRegistry, conversation_id}}
    )
  end

  # ── GenServer ─────────────────────────────────────────────────────────

  @impl true
  def init(opts) do
    state = %{
      conversation_id: Keyword.fetch!(opts, :conversation_id),
      farm_id: Keyword.fetch!(opts, :farm_id),
      user_id: Keyword.get(opts, :user_id),
      history: []
    }

    {:ok, state, @idle_timeout}
  end

  @impl true
  def handle_call({:message, text}, _from, state) do
    scope = %{
      farm_id: state.farm_id,
      user_id: state.user_id,
      conversation_id: state.conversation_id
    }

    system = %{role: "system", content: Prompt.system_prompt(state.farm_id, text)}
    user = %{role: "user", content: text}
    messages = [system | state.history] ++ [user]

    case run_loop(messages, scope, [], [], @max_tool_rounds) do
      {:ok, reply, transcript, actions} ->
        LivestokOs.AI.ResearchGaps.maybe_log_from_agent(state.farm_id, text, actions)

        # Persist the turn (minus the per-turn system prompt) for context.
        new_history = state.history ++ [user | transcript]

        {:reply, {:ok, %{response: reply, actions: actions}}, %{state | history: new_history},
         @idle_timeout}

      {:error, reason} ->
        {:reply, {:error, reason}, state, @idle_timeout}
    end
  end

  @impl true
  def handle_call(:history, _from, state) do
    {:reply, state.history, state, @idle_timeout}
  end

  @impl true
  def handle_call(:farm_id, _from, state) do
    {:reply, state.farm_id, state, @idle_timeout}
  end

  @impl true
  def handle_info(:timeout, state) do
    Logger.debug("Agent session #{state.conversation_id} idle — shutting down")
    {:stop, :normal, state}
  end

  # ── the agent loop ────────────────────────────────────────────────────

  # `transcript` accumulates only the messages generated *this turn*
  # (assistant tool-call turns + tool results + final answer) — that is what
  # gets appended to the session history.
  defp run_loop(_messages, _scope, _transcript, _actions, 0) do
    {:error, :too_many_tool_rounds}
  end

  defp run_loop(messages, scope, transcript, actions, rounds_left) do
    case llm_client().chat_with_tools(messages, Tools.specs(), model: model()) do
      {:ok, %{tool_calls: calls} = turn} when is_list(calls) and calls != [] ->
        assistant_msg = %{role: "assistant", content: turn[:content], tool_calls: calls}

        {tool_msgs, new_actions} =
          calls
          |> Enum.map(&execute_call(&1, scope))
          |> Enum.unzip()

        new_msgs = [assistant_msg | tool_msgs]

        run_loop(
          messages ++ new_msgs,
          scope,
          transcript ++ new_msgs,
          actions ++ new_actions,
          rounds_left - 1
        )

      {:ok, %{content: content}} when is_binary(content) ->
        {:ok, content, transcript ++ [%{role: "assistant", content: content}], actions}

      {:error, :llm_not_configured} ->
        {:error, :llm_not_configured}

      {:error, reason} ->
        Logger.warning("Agent LLM call failed: #{inspect(reason)}")
        {:error, :llm_unavailable}
    end
  end

  defp execute_call(%{id: id, name: name, arguments: arguments}, scope) do
    arguments = arguments || %{}
    {status, result} = Tools.execute(name, arguments, scope)

    tool_msg = %{
      role: "tool",
      tool_call_id: id,
      name: name,
      content: Jason.encode!(result)
    }

    action = %{tool: name, arguments: arguments, status: status, result: result}
    {tool_msg, action}
  end

  defp llm_client do
    Application.get_env(:livestok_os_ai, :llm_client, LivestokOs.AI.LLMClient)
  end

  defp model do
    LivestokOs.AI.LLMConfig.thinking_model()
  end
end

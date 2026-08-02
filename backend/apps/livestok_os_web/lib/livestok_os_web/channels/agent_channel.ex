defmodule LivestokOsWeb.AgentChannel do
  @moduledoc """
  Real-time conversation with the Livestock AI worker.

  Join `"agent:farm:<farm_id>"` (must match your own farm unless super
  admin), then push `"message"` events:

      push(channel, "message", %{"message" => "How is cow 302 doing?",
                                 "conversation_id" => optional})

  Replies arrive as `"agent_reply"` pushes carrying the response text and
  the audited actions the agent took. Long tool chains run async so the
  socket stays responsive; an `"agent_thinking"` push acknowledges receipt.
  """
  use Phoenix.Channel

  alias LivestokOs.Agent

  require Logger

  @impl true
  def join("agent:farm:" <> farm_id_str, _params, socket) do
    farm_id = String.to_integer(farm_id_str)

    cond do
      socket.assigns.role == "super_admin" ->
        {:ok, assign(socket, :agent_farm_id, farm_id)}

      socket.assigns.farm_id == farm_id ->
        {:ok, assign(socket, :agent_farm_id, farm_id)}

      true ->
        {:error, %{reason: "You can only talk to your own farm's agent"}}
    end
  end

  @impl true
  def handle_in("message", %{"message" => text} = params, socket) when is_binary(text) do
    farm_id = socket.assigns.agent_farm_id
    user_id = socket.assigns.user_id
    conversation_id = params["conversation_id"]
    channel_pid = self()

    Task.Supervisor.start_child(LivestokOs.Agent.TaskSupervisor, fn ->
      result = Agent.chat(farm_id, user_id, text, conversation_id)
      send(channel_pid, {:agent_result, result})
    end)

    {:reply, {:ok, %{status: "thinking"}}, socket}
  end

  def handle_in("message", _params, socket) do
    {:reply, {:error, %{error: "Payload must include a \"message\" string"}}, socket}
  end

  @impl true
  def handle_info({:agent_result, {:ok, reply}}, socket) do
    push(socket, "agent_reply", %{
      conversation_id: reply.conversation_id,
      response: reply.response,
      actions:
        Enum.map(reply.actions, fn action ->
          %{tool: action.tool, status: action.status, arguments: action.arguments}
        end)
    })

    {:noreply, socket}
  end

  def handle_info({:agent_result, {:error, reason}}, socket) do
    push(socket, "agent_error", %{error: to_string(reason)})
    {:noreply, socket}
  end
end

defmodule LivestokOsWeb.AgentController do
  @moduledoc """
  REST surface for the Livestock AI worker.

  - `POST /api/agent/messages` — talk to the agent (it may take actions)
  - `GET  /api/agent/actions` — audit trail of what the agent did
  - `GET/POST/DELETE /api/agent/facts` — the farm's long-term memory
  - `GET  /api/agent/tools` — the agent's capabilities (transparency)
  """
  use LivestokOsWeb, :controller

  alias LivestokOs.Agent

  action_fallback LivestokOsWeb.FallbackController

  def send_message(conn, %{"message" => message} = params) when is_binary(message) do
    with {:ok, farm_id} <- require_farm(conn) do
      user = Guardian.Plug.current_resource(conn)

      case Agent.chat(farm_id, user.id, message, params["conversation_id"]) do
        {:ok, reply} ->
          render(conn, :reply, reply: reply)

        {:error, :too_many_tool_rounds} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{
            error:
              "The agent could not finish the task within its action budget. Try a smaller request."
          })

        {:error, :conversation_owned_by_other_farm} ->
          conn
          |> put_status(:forbidden)
          |> json(%{error: "This conversation belongs to another farm."})

        {:error, :llm_unavailable} ->
          conn
          |> put_status(:service_unavailable)
          |> json(%{error: "The language model is unreachable right now. Try again shortly."})

        {:error, reason} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{error: inspect(reason)})
      end
    end
  end

  def send_message(conn, _params) do
    conn
    |> put_status(:bad_request)
    |> json(%{error: "Body must include a \"message\" string."})
  end

  def actions(conn, params) do
    with {:ok, farm_id} <- require_farm(conn) do
      actions =
        case params["conversation_id"] do
          nil ->
            Agent.list_actions(farm_id, params)

          conversation_id ->
            conversation_id
            |> Agent.list_conversation_actions()
            |> Enum.filter(&(&1.farm_id == farm_id))
        end

      render(conn, :actions, actions: actions)
    end
  end

  def list_facts(conn, params) do
    with {:ok, farm_id} <- require_farm(conn) do
      render(conn, :facts, facts: Agent.list_facts(farm_id, params))
    end
  end

  def create_fact(conn, %{"content" => content}) when is_binary(content) do
    with {:ok, farm_id} <- require_farm(conn) do
      user = Guardian.Plug.current_resource(conn)

      with {:ok, fact} <- Agent.remember(farm_id, content, source: "user", user_id: user.id) do
        conn
        |> put_status(:created)
        |> render(:fact, fact: fact)
      end
    end
  end

  def delete_fact(conn, %{"id" => id}) do
    with {:ok, farm_id} <- require_farm(conn) do
      case Agent.forget(farm_id, String.to_integer(id)) do
        {:ok, _fact} -> send_resp(conn, :no_content, "")
        {:error, :not_found} -> {:error, :not_found}
      end
    end
  end

  def tools(conn, _params) do
    render(conn, :tools, tools: Agent.tool_specs())
  end

  defp require_farm(conn) do
    case conn.assigns[:current_farm_id] do
      nil -> {:error, :farm_scope_required}
      farm_id -> {:ok, farm_id}
    end
  end
end

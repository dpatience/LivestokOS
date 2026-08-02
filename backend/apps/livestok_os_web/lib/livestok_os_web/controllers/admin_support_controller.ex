defmodule LivestokOsWeb.AdminSupportController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Support

  @doc "GET /api/admin/support/summary"
  def summary(conn, _params) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: Support.summary()})
    end
  end

  @doc "GET /api/admin/support/tickets"
  def list_tickets(conn, params) do
    with :ok <- require_admin(conn) do
      {rows, next_cursor} =
        Support.list_tickets(
          limit: parse_limit(params["limit"], 50),
          cursor: parse_cursor(params["cursor"]),
          status: params["status"],
          priority: params["priority"],
          farm_id: parse_optional_int(params["farm_id"]),
          assigned_to: params["assigned_to"]
        )

      json(conn, %{data: rows, meta: %{next_cursor: next_cursor}})
    end
  end

  @doc "GET /api/admin/support/tickets/:id"
  def show_ticket(conn, %{"id" => id}) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: Support.get_ticket!(String.to_integer(id))})
    end
  end

  @doc "POST /api/admin/support/tickets/:id/messages"
  def add_message(conn, %{"id" => id} = params) do
    with :ok <- require_admin(conn),
         user when not is_nil(user) <- Guardian.Plug.current_resource(conn),
         body when is_binary(body) and byte_size(body) > 0 <- params["body"] do

      message =
        Support.add_message!(
          String.to_integer(id),
          user.id,
          String.trim(body),
          params["is_internal"] in [true, "true"]
        )

      json(conn, %{data: serialize_message(message, user)})
    else
      _ ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Message body is required"})
    end
  end

  @doc "PATCH /api/admin/support/tickets/:id"
  def update_ticket(conn, %{"id" => id} = params) do
    with :ok <- require_admin(conn) do
      attrs =
        params
        |> Map.take(["status", "priority", "assigned_to_user_id", "category"])
        |> Enum.reject(fn {_k, v} -> is_nil(v) or v == "" end)
        |> Map.new()

      ticket = Support.update_ticket!(String.to_integer(id), attrs)
      json(conn, %{data: %{id: ticket.id, status: ticket.status, priority: ticket.priority}})
    end
  end

  defp serialize_message(message, user) do
    %{
      id: message.id,
      body: message.body,
      is_internal: message.is_internal,
      author_user_id: message.author_user_id,
      author_name: user.name,
      author_email: user.email,
      inserted_at: message.inserted_at
    }
  end

  defp require_admin(conn) do
    user = Guardian.Plug.current_resource(conn)

    if user && user.role == "super_admin" do
      :ok
    else
      conn
      |> put_status(:forbidden)
      |> json(%{error: "Platform admin access required"})
      |> halt()
    end
  end

  defp parse_limit(val, default) do
    case Integer.parse(to_string(val || "")) do
      {n, _} when n > 0 and n <= 200 -> n
      _ -> default
    end
  end

  defp parse_cursor(nil), do: nil
  defp parse_cursor(""), do: nil

  defp parse_cursor(val) do
    case Integer.parse(to_string(val)) do
      {n, _} when n > 0 -> n
      _ -> nil
    end
  end

  defp parse_optional_int(nil), do: nil
  defp parse_optional_int(""), do: nil

  defp parse_optional_int(val) do
    case Integer.parse(to_string(val)) do
      {n, _} -> n
      _ -> nil
    end
  end
end

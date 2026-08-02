defmodule LivestokOsWeb.AdminBillingController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Billing

  @doc "GET /api/admin/billing/summary"
  def summary(conn, _params) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: Billing.summary()})
    end
  end

  @doc "GET /api/admin/billing/accounts"
  def list_accounts(conn, params) do
    with :ok <- require_admin(conn) do
      {rows, next_cursor} =
        Billing.list_accounts(
          limit: parse_limit(params["limit"], 50),
          cursor: parse_cursor(params["cursor"]),
          status: params["status"],
          plan: params["plan"]
        )

      json(conn, %{data: rows, meta: %{next_cursor: next_cursor}})
    end
  end

  @doc "GET /api/admin/billing/accounts/:farm_id"
  def show_account(conn, %{"farm_id" => farm_id}) do
    with :ok <- require_admin(conn) do
      json(conn, %{data: Billing.get_account!(String.to_integer(farm_id))})
    end
  end

  @doc "GET /api/admin/billing/accounts/:farm_id/invoices"
  def list_invoices(conn, %{"farm_id" => farm_id} = params) do
    with :ok <- require_admin(conn) do
      {rows, next_cursor} =
        Billing.list_invoices(
          String.to_integer(farm_id),
          limit: parse_limit(params["limit"], 24),
          cursor: parse_cursor(params["cursor"])
        )

      json(conn, %{data: rows, meta: %{next_cursor: next_cursor}})
    end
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
end

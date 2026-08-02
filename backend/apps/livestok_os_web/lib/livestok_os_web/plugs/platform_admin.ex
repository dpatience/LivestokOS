defmodule LivestokOsWeb.Plugs.PlatformAdmin do
  @moduledoc """
  Restricts a pipeline to platform administrators (`super_admin` role).

  Used for `/api/admin/*` routes from the livestock administration frontend.
  Unlike `FarmScope`, this plug does not require a farm assignment — admins
  operate across all tenants. An optional `farm_id` query param still scopes
  destructive actions to one farm when present.
  """
  import Plug.Conn
  alias LivestokOs.User

  def init(opts), do: opts

  def call(conn, _opts) do
    user = Guardian.Plug.current_resource(conn)

    if User.admin?(user) do
      farm_id = conn.params["farm_id"] || conn.query_params["farm_id"]

      assign(conn, :current_farm_id, parse_farm_id(farm_id))
    else
      conn
      |> put_status(:forbidden)
      |> Phoenix.Controller.json(%{error: "Platform admin access required"})
      |> halt()
    end
  end

  defp parse_farm_id(nil), do: nil
  defp parse_farm_id(id) when is_integer(id), do: id
  defp parse_farm_id(id) when is_binary(id), do: String.to_integer(id)
end

defmodule LivestokOsWeb.GeofenceController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Infrastructure
  alias LivestokOs.Infrastructure.Geofence
  alias LivestokOs.Satellite.NdviReadings

  action_fallback LivestokOsWeb.FallbackController

  def index(conn, params) do
    farm_id = conn.assigns[:current_farm_id]
    params = if farm_id, do: Map.put(params, "farm_id", farm_id), else: params
    geofences = Infrastructure.list_geofences(params)
    render(conn, :index, geofences: geofences)
  end

  def create(conn, %{"geofence" => geofence_params}) do
    case conn.assigns[:current_farm_id] do
      nil ->
        conn
        |> put_status(:forbidden)
        |> json(%{error: "Farm scope required to create paddocks"})

      farm_id ->
        attrs =
          geofence_params
          |> Map.put("farm_id", farm_id)
          |> Map.put_new("enforcement_scope", "keep_in")
          |> Map.put_new("is_active", true)

        with {:ok, %Geofence{} = geofence} <- Infrastructure.create_geofence(attrs) do
          if geofence.enforcement_scope == "keep_in" and geofence.is_active do
            Task.start(fn ->
              NdviReadings.refresh_paddock_ndvi(geofence.id, farm_id)
            end)
          end

          conn
          |> put_status(:created)
          |> put_resp_header("location", ~p"/api/geofences/#{geofence}")
          |> render(:show, geofence: geofence)
        end
    end
  end

  def show(conn, %{"id" => id}) do
    with {:ok, geofence} <- fetch_geofence(conn, id) do
      render(conn, :show, geofence: geofence)
    end
  end

  def update(conn, %{"id" => id, "geofence" => geofence_params}) do
    with {:ok, geofence} <- fetch_geofence(conn, id),
         {:ok, %Geofence{} = geofence} <-
           Infrastructure.update_geofence(geofence, geofence_params) do
      render(conn, :show, geofence: geofence)
    end
  end

  def delete(conn, %{"id" => id}) do
    with {:ok, geofence} <- fetch_geofence(conn, id),
         {:ok, %Geofence{}} <- Infrastructure.delete_geofence(geofence) do
      send_resp(conn, :no_content, "")
    end
  end

  defp fetch_geofence(conn, id) do
    farm_id = conn.assigns[:current_farm_id]

    if is_nil(farm_id) do
      {:error, :not_found}
    else
      Infrastructure.get_geofence_for_farm(parse_id(id), farm_id)
    end
  end

  defp parse_id(id) when is_integer(id), do: id
  defp parse_id(id) when is_binary(id), do: String.to_integer(id)
end

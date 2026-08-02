defmodule LivestokOsWeb.SatelliteController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Satellite.History

  action_fallback LivestokOsWeb.FallbackController

  @doc "GET /api/satellite/probe — check Copernicus Sentinel Hub reachability (no mock removal)"
  def probe(conn, _params) do
    ndvi_provider =
      Application.get_env(
        :livestok_os_satellite,
        :ndvi_provider,
        LivestokOs.Satellite.MockProvider
      )

    configured? = sentinel_configured?()

    sentinel_status =
      if configured? do
        case LivestokOs.Satellite.SentinelHubProvider.probe() do
          :ok -> %{reachable: true}
          {:error, reason} -> %{reachable: false, error: inspect(reason)}
        end
      else
        %{reachable: false, error: "credentials_not_configured"}
      end

    json(conn, %{
      data: %{
        ndvi_provider: provider_label(ndvi_provider),
        sentinel_configured: configured?,
        sentinel: sentinel_status,
        mock_available: true,
        hint:
          if(configured? && sentinel_status.reachable,
            do: "Real Sentinel Hub is reachable; NDVI jobs try satellite first, mock on failure.",
            else:
              "Set SENTINEL_HUB_CLIENT_ID/SECRET (or SATELLITE_CLIENT_ID/SECRET) in backend/.env and restart phx.server."
          )
      }
    })
  end

  @doc "GET /api/satellite/records — List satellite records for the scoped farm"
  def index(conn, params) do
    farm_id = conn.assigns[:current_farm_id]

    if is_nil(farm_id) do
      conn |> put_status(:bad_request) |> json(%{error: "farm_id required"})
    else
      records = History.list_records(farm_id, params)
      json(conn, %{data: Enum.map(records, &serialize/1)})
    end
  end

  @doc "GET /api/satellite/ndvi — NDVI time series for graphing"
  def ndvi_series(conn, params) do
    farm_id = conn.assigns[:current_farm_id]
    days = Map.get(params, "days", "90") |> String.to_integer()

    series = History.ndvi_time_series(farm_id, days)
    json(conn, %{data: series})
  end

  @doc "GET /api/satellite/gallery — Historical satellite images"
  def gallery(conn, params) do
    farm_id = conn.assigns[:current_farm_id]
    limit = Map.get(params, "limit", "20") |> String.to_integer()

    images = History.image_gallery(farm_id, limit)
    json(conn, %{data: images})
  end

  @doc "POST /api/satellite/capture — Manually trigger a satellite snapshot"
  def capture(conn, %{"latitude" => lat, "longitude" => lng} = params) do
    farm_id = conn.assigns[:current_farm_id]
    zone_id = Map.get(params, "zone_id")

    case History.capture_snapshot(farm_id, lat, lng, %{zone_id: zone_id}) do
      {:ok, record} ->
        conn |> put_status(:created) |> json(%{data: serialize(record)})

      {:error, reason} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
    end
  end

  defp serialize(record) do
    %{
      id: record.id,
      farm_id: record.farm_id,
      zone_id: record.zone_id,
      ndvi_score: record.ndvi_score,
      carbon_metric: record.carbon_metric,
      soil_health: record.soil_health,
      image_url: record.image_url,
      captured_at: record.captured_at,
      source: record.source
    }
  end

  defp sentinel_configured? do
    cfg = Application.get_env(:livestok_os_satellite, :sentinel_hub, [])
    cfg[:client_id] not in [nil, ""] and cfg[:client_secret] not in [nil, ""]
  end

  defp provider_label(LivestokOs.Satellite.FallbackProvider), do: "fallback (sentinel → mock)"
  defp provider_label(LivestokOs.Satellite.SentinelHubProvider), do: "sentinel_hub"
  defp provider_label(LivestokOs.Satellite.MockProvider), do: "mock"
  defp provider_label(other), do: other |> Module.split() |> List.last()
end

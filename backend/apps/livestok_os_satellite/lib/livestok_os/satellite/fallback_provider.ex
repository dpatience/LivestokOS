defmodule LivestokOs.Satellite.FallbackProvider do
  @moduledoc """
  Tries real Sentinel Hub NDVI first; falls back to `MockProvider` when
  credentials are missing or the satellite API is unreachable.

  Keeps mock data available for dev/CI without removing the real provider path.
  """

  @behaviour LivestokOs.Satellite.Provider

  alias LivestokOs.Satellite.{MockProvider, SentinelHubProvider}

  require Logger

  @impl true
  def fetch_ndvi(paddock_id, geometry) do
    case SentinelHubProvider.fetch_ndvi(paddock_id, geometry) do
      {:ok, _} = ok ->
        ok

      {:error, :sentinel_hub_not_configured} ->
        MockProvider.fetch_ndvi(paddock_id, geometry)

      {:error, reason} ->
        Logger.warning(
          "[FallbackProvider] Sentinel NDVI failed for paddock #{paddock_id} (#{inspect(reason)}); using mock"
        )

        MockProvider.fetch_ndvi(paddock_id, geometry)
    end
  end

  @impl true
  def fetch_weather(lat, lng) do
    weather_module =
      Application.get_env(
        :livestok_os_satellite,
        :weather_provider,
        MockProvider
      )

    weather_module.fetch_weather(lat, lng)
  end
end

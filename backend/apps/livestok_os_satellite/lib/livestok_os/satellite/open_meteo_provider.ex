defmodule LivestokOs.Satellite.OpenMeteoProvider do
  @moduledoc """
  Real weather provider backed by Open-Meteo (https://open-meteo.com) —
  free, no API key required.

  Requests a 7-day daily forecast of precipitation and max temperature and
  normalises it to the shape `WeatherJob` expects:

      %{
        "daily_precipitation_sum" => [floats, mm/day],
        "daily_temperature_2m_max" => [floats, °C],
        "source" => "open-meteo"
      }
  """

  @behaviour LivestokOs.Satellite.Provider

  require Logger

  @impl true
  def fetch_ndvi(_paddock_id, _geometry), do: {:error, :ndvi_not_supported}

  @impl true
  def fetch_weather(lat, lng) do
    params = [
      latitude: lat,
      longitude: lng,
      daily: "precipitation_sum,temperature_2m_max",
      forecast_days: 7,
      timezone: "UTC"
    ]

    case Req.get("#{base_url()}/v1/forecast",
           params: params,
           receive_timeout: 15_000,
           retry: false
         ) do
      {:ok, %Req.Response{status: 200, body: %{"daily" => daily}}} when is_map(daily) ->
        {:ok,
         %{
           "daily_precipitation_sum" => numeric_list(daily["precipitation_sum"]),
           "daily_temperature_2m_max" => numeric_list(daily["temperature_2m_max"]),
           "source" => "open-meteo"
         }}

      {:ok, %Req.Response{status: 200, body: body}} ->
        {:error, {:unexpected_response, body}}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("[OpenMeteo] forecast returned #{status}: #{inspect(body)}")
        {:error, {:open_meteo_error, status}}

      {:error, reason} ->
        {:error, {:open_meteo_request_failed, reason}}
    end
  end

  # Open-Meteo uses `null` for days without data — drop them so downstream
  # Enum.sum never sees nils.
  defp numeric_list(values) when is_list(values), do: Enum.filter(values, &is_number/1)
  defp numeric_list(_), do: []

  defp base_url do
    Application.get_env(
      :livestok_os_satellite,
      :open_meteo_base_url,
      "https://api.open-meteo.com"
    )
  end
end

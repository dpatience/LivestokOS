defmodule LivestokOs.Satellite.SentinelHubProvider do
  @moduledoc """
  Real NDVI provider backed by the Copernicus Data Space Ecosystem
  Sentinel Hub **Statistical API** (`POST /api/v1/statistics`).

  The Statistical API is the right tool for paddock NDVI: it aggregates the
  NDVI raster over the paddock polygon and returns the mean, rather than
  sampling a single pixel. Sentinel-2 revisits every ~5 days, so we request
  a 10-day window and take the most recent aggregation interval that has
  data.

  ## Auth

  OAuth2 client-credentials against the CDSE identity server. Register an
  OAuth client at https://shapps.dataspace.copernicus.eu/dashboard and set:

      SENTINEL_HUB_CLIENT_ID=...
      SENTINEL_HUB_CLIENT_SECRET=...

  Tokens are cached in `:persistent_term` and refreshed 60s before expiry.

  ## Geometry

  Paddock geometries are stored in the app's own format (`polygon`,
  `rectangle`, `circle`) and converted to GeoJSON here. Circles are
  approximated by their bounding box — adequate for a vegetation average.
  """

  @behaviour LivestokOs.Satellite.Provider

  require Logger

  @token_cache_key {__MODULE__, :token}

  @evalscript """
  //VERSION=3
  function setup() {
    return {
      input: [{ bands: ["B04", "B08", "dataMask"] }],
      output: [
        { id: "ndvi", bands: 1, sampleType: "FLOAT32" },
        { id: "dataMask", bands: 1 }
      ]
    };
  }
  function evaluatePixel(s) {
    let ndvi = (s.B08 - s.B04) / (s.B08 + s.B04);
    return { ndvi: [ndvi], dataMask: [s.dataMask] };
  }
  """

  @doc """
  Checks OAuth connectivity to Copernicus without requesting NDVI.
  Returns `:ok` or `{:error, reason}`.
  """
  def probe do
    case access_token() do
      {:ok, _token} -> :ok
      {:error, _} = err -> err
    end
  end

  @impl true
  def fetch_ndvi(paddock_id, geometry) do
    with {:ok, geojson} <- to_geojson(geometry),
         {:ok, token} <- access_token() do
      request_statistics(paddock_id, geojson, token)
    end
  end

  @impl true
  def fetch_weather(_lat, _lng), do: {:error, :weather_not_supported}

  # ── Statistical API ───────────────────────────────────────────────────

  defp request_statistics(paddock_id, geojson, token) do
    today = Date.utc_today()
    from_date = Date.add(today, -10)

    body = %{
      input: %{
        bounds: %{
          geometry: geojson,
          properties: %{crs: "http://www.opengis.net/def/crs/EPSG/0/4326"}
        },
        data: [%{type: "sentinel-2-l2a", dataFilter: %{maxCloudCoverage: 60}}]
      },
      aggregation: %{
        timeRange: %{
          from: "#{Date.to_iso8601(from_date)}T00:00:00Z",
          to: "#{Date.to_iso8601(today)}T23:59:59Z"
        },
        aggregationInterval: %{of: "P10D"},
        evalscript: @evalscript,
        resx: 10,
        resy: 10
      }
    }

    case Req.post("#{base_url()}/api/v1/statistics",
           json: body,
           headers: [{"authorization", "Bearer #{token}"}],
           receive_timeout: 30_000,
           retry: false
         ) do
      {:ok, %Req.Response{status: 200, body: resp}} ->
        parse_statistics(paddock_id, resp)

      {:ok, %Req.Response{status: 401}} ->
        # Token may have been revoked — drop the cache so the next attempt
        # re-authenticates.
        :persistent_term.erase(@token_cache_key)
        {:error, :unauthorized}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("[SentinelHub] statistics returned #{status}: #{inspect(body)}")
        {:error, {:sentinel_hub_error, status}}

      {:error, reason} ->
        {:error, {:sentinel_hub_request_failed, reason}}
    end
  end

  defp parse_statistics(paddock_id, %{"data" => intervals}) when is_list(intervals) do
    mean =
      intervals
      |> Enum.reverse()
      |> Enum.find_value(fn interval ->
        get_in(interval, ["outputs", "ndvi", "bands", "B0", "stats", "mean"])
      end)

    case mean do
      m when is_number(m) ->
        {:ok, clamp(m)}

      nil ->
        Logger.info("[SentinelHub] No NDVI data in window for paddock #{paddock_id} (clouds?)")
        {:error, :no_data_in_window}
    end
  end

  defp parse_statistics(_paddock_id, other) do
    {:error, {:unexpected_response, other}}
  end

  defp clamp(v), do: v |> max(-1.0) |> min(1.0)

  # ── OAuth2 token (client credentials, cached) ─────────────────────────

  defp access_token do
    now = System.system_time(:second)

    case :persistent_term.get(@token_cache_key, nil) do
      {token, expires_at} when expires_at > now + 60 ->
        {:ok, token}

      _ ->
        fetch_token(now)
    end
  end

  defp fetch_token(now) do
    config = config()

    cond do
      config[:client_id] in [nil, ""] or config[:client_secret] in [nil, ""] ->
        {:error, :sentinel_hub_not_configured}

      true ->
        form = [
          grant_type: "client_credentials",
          client_id: config[:client_id],
          client_secret: config[:client_secret]
        ]

        case Req.post(token_url(), form: form, receive_timeout: 15_000, retry: false) do
          {:ok, %Req.Response{status: 200, body: %{"access_token" => token} = body}} ->
            expires_in = body["expires_in"] || 600
            :persistent_term.put(@token_cache_key, {token, now + expires_in})
            {:ok, token}

          {:ok, %Req.Response{status: status}} ->
            {:error, {:sentinel_hub_auth_failed, status}}

          {:error, reason} ->
            {:error, {:sentinel_hub_auth_failed, reason}}
        end
    end
  end

  # ── geometry conversion ───────────────────────────────────────────────

  @doc """
  Converts the app's paddock geometry format to a GeoJSON Polygon.
  Exposed for tests.
  """
  def to_geojson(%{"type" => "polygon", "coordinates" => coords})
      when is_list(coords) and length(coords) >= 3 do
    ring = coords ++ [List.first(coords)]
    {:ok, %{type: "Polygon", coordinates: [ring]}}
  end

  def to_geojson(%{
        "type" => "rectangle",
        "min_lat" => min_lat,
        "max_lat" => max_lat,
        "min_lng" => min_lng,
        "max_lng" => max_lng
      }) do
    ring = [
      [min_lng, min_lat],
      [max_lng, min_lat],
      [max_lng, max_lat],
      [min_lng, max_lat],
      [min_lng, min_lat]
    ]

    {:ok, %{type: "Polygon", coordinates: [ring]}}
  end

  def to_geojson(%{
        "type" => "circle",
        "center_lat" => lat,
        "center_lng" => lng,
        "radius_m" => radius_m
      }) do
    # Bounding box around the circle. 1 degree latitude ≈ 111,320 m.
    dlat = radius_m / 111_320.0
    dlng = radius_m / (111_320.0 * max(:math.cos(lat * :math.pi() / 180.0), 0.01))

    to_geojson(%{
      "type" => "rectangle",
      "min_lat" => lat - dlat,
      "max_lat" => lat + dlat,
      "min_lng" => lng - dlng,
      "max_lng" => lng + dlng
    })
  end

  def to_geojson(other) do
    {:error, {:unsupported_geometry, other["type"]}}
  end

  # ── config ────────────────────────────────────────────────────────────

  defp config, do: Application.get_env(:livestok_os_satellite, :sentinel_hub, [])

  defp base_url do
    config()[:base_url] || "https://sh.dataspace.copernicus.eu"
  end

  defp token_url do
    config()[:token_url] ||
      "https://identity.dataspace.copernicus.eu/auth/realms/CDSE/protocol/openid-connect/token"
  end
end

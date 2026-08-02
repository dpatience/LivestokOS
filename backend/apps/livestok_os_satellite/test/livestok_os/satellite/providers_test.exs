defmodule LivestokOs.Satellite.ProvidersTest do
  use ExUnit.Case, async: true

  alias LivestokOs.Satellite.{OpenMeteoProvider, SentinelHubProvider}

  describe "SentinelHubProvider.to_geojson/1" do
    test "closes polygon rings" do
      geometry = %{
        "type" => "polygon",
        "coordinates" => [[36.8, -1.3], [36.9, -1.3], [36.9, -1.2]]
      }

      assert {:ok, %{type: "Polygon", coordinates: [ring]}} =
               SentinelHubProvider.to_geojson(geometry)

      assert length(ring) == 4
      assert List.first(ring) == List.last(ring)
    end

    test "converts rectangles to a closed 5-point ring" do
      geometry = %{
        "type" => "rectangle",
        "min_lat" => -1.3,
        "max_lat" => -1.2,
        "min_lng" => 36.8,
        "max_lng" => 36.9
      }

      assert {:ok, %{type: "Polygon", coordinates: [ring]}} =
               SentinelHubProvider.to_geojson(geometry)

      assert length(ring) == 5
      assert List.first(ring) == [36.8, -1.3]
      assert List.first(ring) == List.last(ring)
    end

    test "approximates circles by their bounding box" do
      geometry = %{
        "type" => "circle",
        "center_lat" => -1.25,
        "center_lng" => 36.85,
        "radius_m" => 500
      }

      assert {:ok, %{type: "Polygon", coordinates: [ring]}} =
               SentinelHubProvider.to_geojson(geometry)

      lats = Enum.map(ring, fn [_lng, lat] -> lat end)
      lngs = Enum.map(ring, fn [lng, _lat] -> lng end)

      assert Enum.min(lats) < -1.25 and Enum.max(lats) > -1.25
      assert Enum.min(lngs) < 36.85 and Enum.max(lngs) > 36.85
    end

    test "rejects unsupported geometry" do
      assert {:error, {:unsupported_geometry, "hexagon"}} =
               SentinelHubProvider.to_geojson(%{"type" => "hexagon"})
    end
  end

  describe "SentinelHubProvider.probe/0" do
    test "errors cleanly when credentials are missing" do
      assert {:error, :sentinel_hub_not_configured} = SentinelHubProvider.probe()
    end
  end

  describe "SentinelHubProvider.fetch_ndvi/2" do
    test "errors cleanly when credentials are missing" do
      geometry = %{
        "type" => "rectangle",
        "min_lat" => -1.3,
        "max_lat" => -1.2,
        "min_lng" => 36.8,
        "max_lng" => 36.9
      }

      assert {:error, :sentinel_hub_not_configured} =
               SentinelHubProvider.fetch_ndvi(1, geometry)
    end
  end

  describe "provider capability boundaries" do
    test "OpenMeteo does not serve NDVI" do
      assert {:error, :ndvi_not_supported} = OpenMeteoProvider.fetch_ndvi(1, %{})
    end

    test "SentinelHub does not serve weather" do
      assert {:error, :weather_not_supported} = SentinelHubProvider.fetch_weather(0.0, 0.0)
    end
  end
end

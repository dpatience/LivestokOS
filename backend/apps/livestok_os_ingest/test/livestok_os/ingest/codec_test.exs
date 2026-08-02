defmodule LivestokOs.Ingest.CodecTest do
  use ExUnit.Case, async: true

  alias LivestokOs.Ingest.Codec

  describe "codec selection" do
    test "defaults to JSON for unknown or missing codec names" do
      assert Codec.for_name("json") == Codec.Json
      assert Codec.for_name("nope") == Codec.Json
      assert Codec.for_name(nil) == Codec.Json
    end

    test "maps chip codecs" do
      assert Codec.for_name("gps_collar_v1") == Codec.GpsCollarV1
      assert Codec.for_name("rumen_bolus_v1") == Codec.RumenBolusV1
      assert Codec.for_name("cayenne_lpp") == Codec.CayenneLpp
    end
  end

  describe "Json" do
    test "passes through a readings list" do
      assert {:ok, [%{"a" => 1}]} = Codec.Json.decode(%{"readings" => [%{"a" => 1}]}, %{})
    end

    test "wraps a single reading map" do
      assert {:ok, [%{"latitude" => 1.0}]} = Codec.Json.decode(%{"latitude" => 1.0}, %{})
    end
  end

  describe "GpsCollarV1" do
    test "decodes a single 14-byte frame" do
      lat = round(-0.78930 * 100_000)
      lng = round(36.43160 * 100_000)
      # speed 0.42 m/s, battery 87%, behavior 1 (grazing), confidence 92%, stored flag
      frame = <<lat::signed-32, lng::signed-32, 42::16, 87, 1, 92, 1>>

      assert {:ok, [reading]} = Codec.GpsCollarV1.decode(frame, %{})
      assert_in_delta reading["latitude"], -0.7893, 0.00001
      assert_in_delta reading["longitude"], 36.4316, 0.00001
      assert reading["speed_mps"] == 0.42
      assert reading["battery_level"] == 87.0
      assert reading["behavior_label"] == "grazing"
      assert reading["behavior_confidence"] == 0.92
      assert reading["data"]["stored_reading"] == true
    end

    test "decodes concatenated frames (offline flush)" do
      frame = <<100_000::signed-32, 200_000::signed-32, 0::16, 50, 4, 80, 0>>
      assert {:ok, readings} = Codec.GpsCollarV1.decode(frame <> frame <> frame, %{})
      assert length(readings) == 3
      assert Enum.all?(readings, &(&1["behavior_label"] == "resting"))
    end

    test "rejects malformed frame lengths" do
      assert {:error, {:invalid_frame_length, 3}} = Codec.GpsCollarV1.decode(<<1, 2, 3>>, %{})
    end
  end

  describe "RumenBolusV1" do
    test "decodes temperature and pH without GPS" do
      # 38.75 °C, pH 6.20, battery 64%
      frame = <<3875::signed-16, 620::unsigned-16, 64, 0>>

      assert {:ok, [reading]} = Codec.RumenBolusV1.decode(frame, %{})
      assert reading["data"]["temperature_c"] == 38.75
      assert reading["data"]["rumen_ph"] == 6.2
      assert reading["battery_level"] == 64.0
      refute Map.has_key?(reading, "latitude")
    end
  end

  describe "CayenneLpp" do
    test "decodes GPS + temperature + battery channels into one reading" do
      gps = <<1, 0x88, -7893::signed-24, 364_316::signed-24, 190_000::signed-24>>
      temp = <<2, 0x67, 387::signed-16>>
      battery = <<1, 0x02, 8700::signed-16>>

      assert {:ok, [reading]} = Codec.CayenneLpp.decode(gps <> temp <> battery, %{})
      assert_in_delta reading["latitude"], -0.7893, 0.0001
      assert_in_delta reading["longitude"], 36.4316, 0.0001
      assert reading["data"]["temperature_c"] == 38.7
      assert reading["battery_level"] == 87.0
    end

    test "rejects unsupported LPP types" do
      assert {:error, {:unsupported_lpp_data, _}} = Codec.CayenneLpp.decode(<<1, 0xFF>>, %{})
    end
  end

  describe "decode_for_device/2" do
    test "base64-decodes string payloads before running the codec" do
      frame = <<3875::signed-16, 620::unsigned-16, 64, 0>>
      device = %{codec: "rumen_bolus_v1"}

      assert {:ok, [reading]} = Codec.decode_for_device(Base.encode64(frame), device)
      assert reading["data"]["rumen_ph"] == 6.2
    end
  end
end

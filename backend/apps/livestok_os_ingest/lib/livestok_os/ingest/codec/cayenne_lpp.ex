defmodule LivestokOs.Ingest.Codec.CayenneLpp do
  @moduledoc """
  Decoder for the Cayenne Low Power Payload (LPP) format used by many
  off-the-shelf LoRaWAN sensors.

  Supported LPP types:

  | Type | Meaning        | Mapped to                    |
  |------|----------------|------------------------------|
  | 0x88 | GPS            | latitude / longitude         |
  | 0x67 | Temperature    | data.temperature_c           |
  | 0x68 | Humidity       | data.humidity_pct            |
  | 0x02 | Analog input   | battery_level (channel 1)    |
  | 0x00 | Digital input  | data.digital_ch{N}           |
  | 0x71 | Accelerometer  | data.accelerometer           |

  All channels of one frame are merged into a single reading.
  """
  @behaviour LivestokOs.Ingest.Codec

  @impl true
  def decode(raw, _meta) when is_binary(raw) do
    case parse(raw, %{"activity" => "unknown", "data" => %{}}) do
      {:ok, reading} -> {:ok, [reading]}
      {:error, _} = error -> error
    end
  end

  def decode(_other, _meta), do: {:error, :expected_binary_frame}

  defp parse(<<>>, reading), do: {:ok, reading}

  # GPS: lat/lng 0.0001° signed 24-bit, altitude 0.01m signed 24-bit
  defp parse(<<_ch, 0x88, lat::signed-24, lng::signed-24, alt::signed-24, rest::binary>>, reading) do
    reading =
      reading
      |> Map.put("latitude", lat / 10_000)
      |> Map.put("longitude", lng / 10_000)
      |> put_data("altitude_m", alt / 100)

    parse(rest, reading)
  end

  # Temperature: 0.1 °C signed
  defp parse(<<_ch, 0x67, temp::signed-16, rest::binary>>, reading) do
    parse(rest, put_data(reading, "temperature_c", temp / 10))
  end

  # Humidity: 0.5 % unsigned
  defp parse(<<_ch, 0x68, hum::unsigned-8, rest::binary>>, reading) do
    parse(rest, put_data(reading, "humidity_pct", hum / 2))
  end

  # Analog input: 0.01 signed — channel 1 is battery by convention
  defp parse(<<ch, 0x02, value::signed-16, rest::binary>>, reading) do
    value = value / 100

    reading =
      if ch == 1,
        do: Map.put(reading, "battery_level", value),
        else: put_data(reading, "analog_ch#{ch}", value)

    parse(rest, reading)
  end

  # Digital input
  defp parse(<<ch, 0x00, value::unsigned-8, rest::binary>>, reading) do
    parse(rest, put_data(reading, "digital_ch#{ch}", value))
  end

  # Accelerometer: 0.001 G signed per axis
  defp parse(<<_ch, 0x71, x::signed-16, y::signed-16, z::signed-16, rest::binary>>, reading) do
    parse(
      rest,
      put_data(reading, "accelerometer", %{"x" => x / 1000, "y" => y / 1000, "z" => z / 1000})
    )
  end

  defp parse(other, _reading), do: {:error, {:unsupported_lpp_data, other}}

  defp put_data(reading, key, value) do
    Map.update(reading, "data", %{key => value}, &Map.put(&1, key, value))
  end
end

defmodule LivestokOs.Ingest.Codec do
  @moduledoc """
  Behaviour for chip/collar payload decoders.

  A gateway (or the ChirpStack MQTT bridge) delivers either already-decoded
  JSON readings or a raw base64 frame. Each device row carries a `codec`
  string that selects the decoder for its raw frames, so one farm can mix
  GPS collars, rumen boluses, and Cayenne LPP sensors.

  A decoder turns one raw frame (binary) or decoded object (map) into a list
  of reading attribute maps compatible with
  `LivestokOs.Telemetry.SensorReading`.
  """

  alias LivestokOs.Ingest.Codec

  @codecs %{
    "json" => Codec.Json,
    "gps_collar_v1" => Codec.GpsCollarV1,
    "rumen_bolus_v1" => Codec.RumenBolusV1,
    "cayenne_lpp" => Codec.CayenneLpp
  }

  @doc """
  Decodes a payload into a list of reading attribute maps.

  `payload` is either a map (already decoded upstream) or a raw binary frame.
  `meta` carries decode context (at least `:device`).
  """
  @callback decode(payload :: map() | binary(), meta :: map()) ::
              {:ok, [map()]} | {:error, term()}

  @doc "Returns the decoder module for a codec name (defaults to JSON)."
  def for_name(name) when is_binary(name), do: Map.get(@codecs, name, Codec.Json)
  def for_name(_), do: Codec.Json

  @doc "Lists supported codec names."
  def names, do: Map.keys(@codecs)

  @doc """
  Decodes with the codec configured on `device`. Base64-encoded string frames
  are decoded to raw bytes first (LoRaWAN network servers deliver frames as
  base64).
  """
  def decode_for_device(payload, device) when is_binary(payload) do
    raw =
      case Base.decode64(payload) do
        {:ok, bytes} -> bytes
        :error -> payload
      end

    codec = for_name(device && device.codec)
    codec.decode(raw, %{device: device})
  end

  def decode_for_device(payload, device) when is_map(payload) do
    codec = for_name(device && device.codec)
    codec.decode(payload, %{device: device})
  end
end

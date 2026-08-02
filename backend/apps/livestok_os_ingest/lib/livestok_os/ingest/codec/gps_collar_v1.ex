defmodule LivestokOs.Ingest.Codec.GpsCollarV1 do
  @moduledoc """
  Binary frame decoder for the LivestokOS reference GPS collar (v1).

  Frame layout (big-endian, 14 bytes):

      byte 0-3   latitude  — signed 32-bit integer, degrees × 1e-5
      byte 4-7   longitude — signed 32-bit integer, degrees × 1e-5
      byte 8-9   speed     — unsigned 16-bit, cm/s
      byte 10    battery   — unsigned 8-bit, percent (0–100)
      byte 11    behavior  — unsigned 8-bit code (see `@behaviors`)
      byte 12    behavior confidence — unsigned 8-bit, percent
      byte 13    flags     — bit 0: stored/offline reading

  Multiple frames may be concatenated in one uplink (collars flush stored
  readings when they regain gateway coverage).
  """
  @behaviour LivestokOs.Ingest.Codec

  import Bitwise

  @frame_size 14

  @behaviors %{
    0 => "unknown",
    1 => "grazing",
    2 => "ruminating",
    3 => "walking",
    4 => "resting",
    5 => "idle",
    6 => "running"
  }

  @impl true
  def decode(raw, _meta) when is_binary(raw) do
    if byte_size(raw) >= @frame_size and rem(byte_size(raw), @frame_size) == 0 do
      readings =
        for <<frame::binary-size(@frame_size) <- raw>> do
          decode_frame(frame)
        end

      {:ok, readings}
    else
      {:error, {:invalid_frame_length, byte_size(raw)}}
    end
  end

  def decode(_other, _meta), do: {:error, :expected_binary_frame}

  defp decode_frame(
         <<lat::signed-32, lng::signed-32, speed_cmps::unsigned-16, battery::unsigned-8,
           behavior_code::unsigned-8, confidence::unsigned-8, flags::unsigned-8>>
       ) do
    behavior = Map.get(@behaviors, behavior_code, "unknown")

    %{
      "latitude" => lat * 1.0e-5,
      "longitude" => lng * 1.0e-5,
      "speed_mps" => speed_cmps / 100,
      "battery_level" => battery * 1.0,
      "activity" => behavior,
      "behavior_label" => behavior,
      "behavior_confidence" => confidence / 100,
      "data" => %{"stored_reading" => (flags &&& 1) == 1}
    }
  end
end

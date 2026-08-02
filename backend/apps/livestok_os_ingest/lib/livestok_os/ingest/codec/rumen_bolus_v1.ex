defmodule LivestokOs.Ingest.Codec.RumenBolusV1 do
  @moduledoc """
  Binary frame decoder for rumen bolus chips (v1) — no GPS, reports core
  temperature and rumen pH.

  Frame layout (big-endian, 6 bytes):

      byte 0-1   temperature — signed 16-bit, °C × 100
      byte 2-3   pH          — unsigned 16-bit, pH × 100
      byte 4     battery     — unsigned 8-bit, percent
      byte 5     reserved
  """
  @behaviour LivestokOs.Ingest.Codec

  @frame_size 6

  @impl true
  def decode(raw, _meta) when is_binary(raw) and byte_size(raw) == @frame_size do
    <<temp::signed-16, ph::unsigned-16, battery::unsigned-8, _reserved::unsigned-8>> = raw

    {:ok,
     [
       %{
         "activity" => "unknown",
         "battery_level" => battery * 1.0,
         "data" => %{
           "temperature_c" => temp / 100,
           "rumen_ph" => ph / 100
         }
       }
     ]}
  end

  def decode(raw, _meta) when is_binary(raw),
    do: {:error, {:invalid_frame_length, byte_size(raw)}}

  def decode(_other, _meta), do: {:error, :expected_binary_frame}
end

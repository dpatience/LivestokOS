defmodule LivestokOs.Ingest.Codec.Json do
  @moduledoc """
  Pass-through codec for gateways that decode frames themselves and forward
  JSON readings (the original LivestokOS gateway format), and for ChirpStack
  `object` payloads decoded by a network-server codec.
  """
  @behaviour LivestokOs.Ingest.Codec

  @impl true
  def decode(%{"readings" => readings}, _meta) when is_list(readings), do: {:ok, readings}
  def decode(reading, _meta) when is_map(reading), do: {:ok, [reading]}
  def decode(_other, _meta), do: {:error, :unsupported_payload}
end

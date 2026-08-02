defmodule LivestokOs.LoRaWAN.Downlink do
  @moduledoc """
  Queues downlink commands on the ChirpStack network server so collars with
  downlink support (class A receive windows) get deterrent/config commands
  pushed instead of polling.

  Command frame (fPort #{10}):

      byte 0  command code
      byte 1+ optional payload

  | Command             | Code |
  |---------------------|------|
  | noop                | 0x00 |
  | return_to_paddock   | 0x01 |
  | audio_warning       | 0x02 |
  | pulse               | 0x03 |
  """

  alias LivestokOs.LoRaWAN.ChirpStack

  require Logger

  @f_port 10

  @command_codes %{
    "return_to_paddock" => 0x01,
    "audio_warning" => 0x02,
    "pulse" => 0x03
  }

  @doc """
  Pushes a deterrent command to the device's ChirpStack downlink queue.

  Returns `{:ok, queue_item_id}`, `{:error, :not_configured}` when no
  ChirpStack API is configured, or `{:error, reason}` on HTTP failure.
  """
  def push_command(dev_eui, command_type, payload \\ %{}) do
    if ChirpStack.downlink_enabled?() do
      do_push(dev_eui, command_type, payload)
    else
      {:error, :not_configured}
    end
  end

  @doc false
  def encode_frame(command_type, _payload) do
    code = Map.get(@command_codes, command_type, 0x00)
    <<code>>
  end

  defp do_push(dev_eui, command_type, payload) do
    url = String.trim_trailing(ChirpStack.api_url(), "/") <> "/api/devices/#{dev_eui}/queue"

    body = %{
      "queueItem" => %{
        "confirmed" => true,
        "fPort" => @f_port,
        "data" => Base.encode64(encode_frame(command_type, payload))
      }
    }

    headers = [
      {"authorization", "Bearer #{ChirpStack.api_token()}"},
      {"grpc-metadata-authorization", "Bearer #{ChirpStack.api_token()}"}
    ]

    case Req.post(url, json: body, headers: headers, retry: false, receive_timeout: 10_000) do
      {:ok, %Req.Response{status: status, body: resp}} when status in 200..299 ->
        {:ok, resp["id"]}

      {:ok, %Req.Response{status: status, body: resp}} ->
        Logger.warning("ChirpStack downlink for #{dev_eui} failed (#{status}): #{inspect(resp)}")
        {:error, {:http_status, status}}

      {:error, reason} ->
        Logger.warning("ChirpStack downlink for #{dev_eui} failed: #{inspect(reason)}")
        {:error, reason}
    end
  end
end

defmodule LivestokOs.LoRaWAN.ChirpStackHandler do
  @moduledoc """
  MQTT handler consuming ChirpStack v4 uplink events and feeding them into
  the same ingest path as HTTP gateway posts.

  Subscribed topic: `application/+/device/+/event/up`

  ChirpStack uplink JSON (fields we use):

      {
        "deviceInfo": {"devEui": "..."},
        "time": "2026-07-27T10:00:00Z",
        "object": { ...decoded payload, when a codec runs on the LNS... },
        "data": "base64 raw frame",
        "rxInfo": [{"gatewayId": "...", "rssi": -60, "snr": 9.5}]
      }

  When `object` is present it is used as the decoded reading; otherwise the
  raw `data` frame is decoded by the device's configured codec.
  """
  use Tortoise311.Handler

  alias LivestokOs.LoRaWAN.Gateway

  require Logger

  @impl true
  def init(args), do: {:ok, args}

  @impl true
  def connection(status, state) do
    Logger.info("ChirpStack MQTT connection: #{inspect(status)}")
    {:ok, state}
  end

  @impl true
  def handle_message(["application", _app_id, "device", dev_eui, "event", "up"], payload, state) do
    case Jason.decode(payload) do
      {:ok, event} ->
        event
        |> to_gateway_payload(dev_eui)
        |> Gateway.ingest_payload()
        |> log_result(dev_eui)

      {:error, reason} ->
        Logger.warning("ChirpStack uplink for #{dev_eui} is not valid JSON: #{inspect(reason)}")
    end

    {:ok, state}
  end

  def handle_message(topic, _payload, state) do
    Logger.debug("ChirpStack MQTT message on unhandled topic #{Enum.join(topic, "/")}")
    {:ok, state}
  end

  @impl true
  def subscription(status, topic_filter, state) do
    Logger.info("ChirpStack MQTT subscription #{topic_filter}: #{inspect(status)}")
    {:ok, state}
  end

  @impl true
  def terminate(reason, _state) do
    Logger.warning("ChirpStack MQTT handler terminating: #{inspect(reason)}")
    :ok
  end

  # ── Mapping ───────────────────────────────────────────────────────────

  @doc false
  def to_gateway_payload(event, dev_eui) do
    base = %{
      "gateway_eui" => gateway_id(event),
      "dev_eui" => (event["deviceInfo"] || %{})["devEui"] || dev_eui
    }

    cond do
      is_map(event["object"]) ->
        reading =
          event["object"]
          |> Map.put_new("timestamp", event["time"])
          |> Map.put_new("rssi", rx_meta(event, "rssi"))
          |> Map.put_new("snr", rx_meta(event, "snr"))

        Map.put(base, "readings", [reading])

      is_binary(event["data"]) ->
        Map.put(base, "data", event["data"])

      true ->
        Map.put(base, "readings", [])
    end
  end

  defp gateway_id(%{"rxInfo" => [rx | _]}), do: rx["gatewayId"]
  defp gateway_id(_), do: nil

  defp rx_meta(%{"rxInfo" => [rx | _]}, key), do: rx[key]
  defp rx_meta(_, _key), do: nil

  defp log_result({:ok, %{accepted: n}}, dev_eui) do
    Logger.debug("ChirpStack uplink from #{dev_eui}: #{n} readings accepted")
  end

  defp log_result({:error, reason}, dev_eui) do
    Logger.warning("ChirpStack uplink from #{dev_eui} rejected: #{inspect(reason)}")
  end
end

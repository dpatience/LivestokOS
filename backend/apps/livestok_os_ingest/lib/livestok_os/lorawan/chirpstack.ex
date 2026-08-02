defmodule LivestokOs.LoRaWAN.ChirpStack do
  @moduledoc """
  Configuration access for the ChirpStack LoRaWAN network server integration.

  ChirpStack runs on the farm's edge server (K3s) next to the backend. Two
  integration surfaces are used:

  - **MQTT** — uplink events are consumed from the embedded broker
    (`application/+/device/+/event/up`) by `LivestokOs.LoRaWAN.ChirpStackHandler`.
  - **REST API** — downlinks are queued through the ChirpStack API by
    `LivestokOs.LoRaWAN.Downlink`.

  Environment variables (see `.env.example`):

      CHIRPSTACK_MQTT_HOST     — MQTT broker host (enables the uplink bridge)
      CHIRPSTACK_MQTT_PORT     — default 1883
      CHIRPSTACK_MQTT_USERNAME / CHIRPSTACK_MQTT_PASSWORD — optional
      CHIRPSTACK_API_URL       — REST API base, e.g. http://chirpstack:8090
      CHIRPSTACK_API_TOKEN     — API token (enables downlink)

  Gateways must still be provisioned in `lora_gateways` (their ChirpStack
  gateway ID as `gateway_eui`) — unknown gateways are rejected at ingest.
  """

  def config, do: Application.get_env(:livestok_os_ingest, :chirpstack, [])

  def mqtt_enabled?, do: present?(config()[:mqtt_host])

  def downlink_enabled?, do: present?(config()[:api_url]) and present?(config()[:api_token])

  def mqtt_host, do: config()[:mqtt_host]
  def mqtt_port, do: config()[:mqtt_port] || 1883
  def mqtt_username, do: config()[:mqtt_username]
  def mqtt_password, do: config()[:mqtt_password]
  def api_url, do: config()[:api_url]
  def api_token, do: config()[:api_token]

  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?(_), do: true
end

defmodule LivestokOsIngest.Application do
  @moduledoc false
  use Application

  alias LivestokOs.LoRaWAN.ChirpStack

  @impl true
  def start(_type, _args) do
    children =
      [
        LivestokOs.Ingest.Pipeline,
        {Oban, Application.fetch_env!(:livestok_os_ingest, Oban)}
      ] ++ downlink_children() ++ mqtt_children()

    Supervisor.start_link(children, strategy: :one_for_one, name: LivestokOsIngest.Supervisor)
  end

  # Downlink dispatch only runs when a ChirpStack API is configured;
  # otherwise deterrent commands stay in `queued` for the polling API.
  defp downlink_children do
    if ChirpStack.downlink_enabled?() do
      [LivestokOs.LoRaWAN.DownlinkDispatcher]
    else
      []
    end
  end

  # ChirpStack MQTT uplink bridge — only when a broker host is configured.
  defp mqtt_children do
    if ChirpStack.mqtt_enabled?() do
      [
        {Tortoise311.Connection,
         [
           client_id: "livestok_os_#{node() |> to_string() |> String.replace("@", "_")}",
           server:
             {Tortoise311.Transport.Tcp,
              host: to_charlist(ChirpStack.mqtt_host()), port: ChirpStack.mqtt_port()},
           handler: {LivestokOs.LoRaWAN.ChirpStackHandler, []},
           subscriptions: [{"application/+/device/+/event/up", 0}],
           user_name: ChirpStack.mqtt_username(),
           password: ChirpStack.mqtt_password()
         ]}
      ]
    else
      []
    end
  end
end

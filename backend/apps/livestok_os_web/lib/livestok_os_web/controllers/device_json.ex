defmodule LivestokOsWeb.DeviceJSON do
  alias LivestokOs.Telemetry.Device

  def index(%{devices: devices}) do
    %{data: Enum.map(devices, &data/1)}
  end

  def show(%{device: device}) do
    %{data: data(device)}
  end

  def events(%{events: events}) do
    %{data: Enum.map(events, &event_data/1)}
  end

  defp data(%Device{} = device) do
    %{
      id: device.id,
      serial: device.serial,
      hardware_type: device.hardware_type,
      firmware_version: device.firmware_version,
      status: device.status,
      last_seen_at: device.last_seen_at,
      metadata: device.metadata || %{},
      codec: device.codec,
      iso_tag: device.iso_tag,
      retired_at: device.retired_at,
      retirement_reason: device.retirement_reason,
      cow: cow_summary(device.cow),
      farm_id: device.farm_id
    }
  end

  defp event_data(event) do
    %{
      id: event.id,
      event: event.event,
      reason: event.reason,
      metadata: event.metadata || %{},
      occurred_at: event.occurred_at
    }
  end

  defp cow_summary(nil), do: nil

  defp cow_summary(cow) do
    %{
      id: cow.id,
      tag_id: cow.tag_id,
      name: cow.name,
      farm_id: cow.farm_id
    }
  end
end

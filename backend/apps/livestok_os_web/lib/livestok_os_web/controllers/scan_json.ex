defmodule LivestokOsWeb.ScanJSON do
  alias LivestokOs.Telemetry.ScanEvent

  def index(%{scans: scans}) do
    %{data: Enum.map(scans, &data/1)}
  end

  def show(%{scan: scan}) do
    %{data: data(scan)}
  end

  defp data(%ScanEvent{} = scan) do
    %{
      id: scan.id,
      tag_value: scan.tag_value,
      tag_type: scan.tag_type,
      reader_id: scan.reader_id,
      purpose: scan.purpose,
      scanned_at: scan.scanned_at,
      metadata: scan.metadata || %{},
      farm_id: scan.farm_id,
      cow: cow_summary(scan.cow),
      device: device_summary(scan.device)
    }
  end

  defp cow_summary(nil), do: nil
  defp cow_summary(%Ecto.Association.NotLoaded{}), do: nil

  defp cow_summary(cow) do
    %{id: cow.id, tag_id: cow.tag_id, name: cow.name}
  end

  defp device_summary(nil), do: nil
  defp device_summary(%Ecto.Association.NotLoaded{}), do: nil

  defp device_summary(device) do
    %{id: device.id, serial: device.serial, hardware_type: device.hardware_type}
  end
end

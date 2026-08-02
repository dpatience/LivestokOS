defmodule LivestokOs.Scans do
  @moduledoc """
  Chip scan events from RFID/NFC/QR readers.

  Sources:
  - Farm PWA NFC tap (handheld identification in the paddock)
  - Fixed ISO 11784/11785 readers (milking parlor race, walk-through gates)
  - QR scans on digital passports

  Each scan is resolved against the farm's chip registry
  (`LivestokOs.Fleet.resolve_identity/2`) so downstream consumers (milking
  association, dosing gates, presence tracking) get the animal, not just a
  raw tag value. Unresolved tags are still recorded — they surface
  provisioning gaps.
  """

  import Ecto.Query, warn: false
  import LivestokOs.Pagination

  alias LivestokOs.{Fleet, Repo, Telemetry}
  alias LivestokOs.Telemetry.ScanEvent

  @doc """
  Records a scan, resolving the tag to a cow/device when possible.

  Returns `{:ok, scan_event}`; `scan_event.cow_id` is nil for unknown tags.
  """
  def record_scan(farm_id, attrs) do
    tag_value = attrs["tag_value"] || attrs[:tag_value]

    {cow_id, device_id, matched_by} =
      case Fleet.resolve_identity(farm_id, tag_value) do
        {:ok, %{cow: cow, device: device, matched_by: matched_by}} ->
          {cow && cow.id, device && device.id, matched_by}

        {:error, :unknown_tag} ->
          {nil, nil, nil}
      end

    metadata =
      (attrs["metadata"] || attrs[:metadata] || %{})
      |> Map.put("matched_by", matched_by)

    result =
      %ScanEvent{}
      |> ScanEvent.changeset(%{
        farm_id: farm_id,
        tag_value: tag_value,
        tag_type: attrs["tag_type"] || attrs[:tag_type] || "nfc",
        cow_id: cow_id,
        device_id: device_id,
        reader_id: attrs["reader_id"] || attrs[:reader_id],
        purpose: attrs["purpose"] || attrs[:purpose],
        scanned_at: attrs["scanned_at"] || attrs[:scanned_at] || DateTime.utc_now(),
        metadata: metadata
      })
      |> Repo.insert()

    with {:ok, scan} <- result do
      touch_device(device_id, scan.scanned_at)
      {:ok, Repo.preload(scan, [:cow, :device])}
    end
  end

  @doc "Lists scans for a farm, newest first. Supports pagination opts."
  def list_scans(farm_id, opts \\ %{}) do
    from(s in ScanEvent,
      where: s.farm_id == ^farm_id,
      order_by: [desc: s.scanned_at],
      preload: [:cow, :device]
    )
    |> maybe_filter_cow(opts)
    |> paginate(opts)
    |> Repo.all()
  end

  defp maybe_filter_cow(query, opts) do
    case opts["cow_id"] || opts[:cow_id] do
      nil -> query
      cow_id -> where(query, [s], s.cow_id == ^cow_id)
    end
  end

  # A passive-RFID read proves the chip is alive and nearby.
  defp touch_device(nil, _at), do: :ok

  defp touch_device(device_id, at) do
    case Telemetry.get_device!(device_id) do
      device -> Telemetry.update_device(device, %{last_seen_at: at})
    end
  rescue
    Ecto.NoResultsError -> :ok
  end
end

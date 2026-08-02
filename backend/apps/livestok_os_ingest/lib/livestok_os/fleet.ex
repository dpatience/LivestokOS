defmodule LivestokOs.Fleet do
  @moduledoc """
  Device fleet lifecycle and identity resolution.

  ## Lifecycle

      provision ──► bind (to animal) ──► active ──► unbind ──► retire
                        ▲                              │
                        └──────── rebind ◄─────────────┘

  Every transition is recorded in `device_events`, giving an auditable
  history of which chip was on which animal when — the substrate for
  agent actions like *"delete the cow necklace 302, we sold it"* (resolve →
  unbind → retire, never a hard DELETE).

  ## Identity

  `resolve_identity/2` maps any chip identifier (LoRa dev EUI, ISO
  11784/11785 RFID, NFC UID stored as device serial, or visual ear-tag
  number) to the device and animal it belongs to, scoped to one farm.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.Repo
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Telemetry
  alias LivestokOs.Telemetry.{Device, DeviceEvent}

  # ── Lifecycle ─────────────────────────────────────────────────────────

  @doc "Registers a new device and records a `provisioned` event."
  def provision_device(attrs) do
    with {:ok, device} <- Telemetry.create_device(attrs) do
      log_event(device, "provisioned", nil, %{
        "hardware_type" => device.hardware_type,
        "codec" => device.codec
      })

      {:ok, device}
    end
  end

  @doc "Binds a device to an animal (collar put on cow)."
  def bind_device(%Device{} = device, cow_id, reason \\ nil) do
    with :ok <- ensure_not_retired(device),
         {:ok, updated} <- Telemetry.update_device(device, %{cow_id: cow_id}) do
      log_event(updated, "bound", reason, %{"cow_id" => cow_id})
      {:ok, updated}
    end
  end

  @doc "Unbinds a device from its animal (collar taken off)."
  def unbind_device(%Device{} = device, reason \\ nil) do
    previous_cow_id = device.cow_id

    with {:ok, updated} <- Telemetry.update_device(device, %{cow_id: nil}) do
      log_event(updated, "unbound", reason, %{"previous_cow_id" => previous_cow_id})
      {:ok, updated}
    end
  end

  @doc """
  Retires a device: unbinds it from any animal and marks it `retired` with a
  reason (sold animal, dead hardware, reassignment). Retired devices are
  rejected at ingest and excluded from fleet health checks. This is a
  soft-delete — history and readings are preserved.
  """
  def retire_device(%Device{} = device, reason) do
    previous_cow_id = device.cow_id

    attrs = %{
      cow_id: nil,
      status: "retired",
      retired_at: DateTime.utc_now() |> DateTime.truncate(:second),
      retirement_reason: reason
    }

    with {:ok, updated} <- Telemetry.update_device(device, attrs) do
      log_event(updated, "retired", reason, %{"previous_cow_id" => previous_cow_id})
      {:ok, updated}
    end
  end

  @doc "Reactivates a retired device (undo of `retire_device/2`)."
  def reactivate_device(%Device{} = device) do
    attrs = %{status: "online", retired_at: nil, retirement_reason: nil}

    with {:ok, updated} <- Telemetry.update_device(device, attrs) do
      log_event(updated, "reactivated", nil, %{})
      {:ok, updated}
    end
  end

  @doc "Lifecycle history for a device, most recent first."
  def list_device_events(device_id) do
    from(e in DeviceEvent,
      where: e.device_id == ^device_id,
      order_by: [desc: e.occurred_at, desc: e.id]
    )
    |> Repo.all()
  end

  @doc false
  def log_event(%Device{} = device, event, reason, metadata) do
    %DeviceEvent{}
    |> DeviceEvent.changeset(%{
      device_id: device.id,
      farm_id: device.farm_id,
      event: event,
      reason: reason,
      metadata: metadata || %{},
      occurred_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })
    |> Repo.insert()
    |> case do
      {:ok, event} ->
        {:ok, event}

      {:error, changeset} ->
        require Logger
        Logger.warning("Failed to log device event: #{inspect(changeset.errors)}")
        {:error, changeset}
    end
  end

  defp ensure_not_retired(%Device{status: "retired"}), do: {:error, :device_retired}
  defp ensure_not_retired(_), do: :ok

  # ── Identity resolution ───────────────────────────────────────────────

  @doc """
  Resolves any chip identifier to `%{device: device_or_nil, cow: cow_or_nil,
  matched_by: how}` within one farm.

  Match order: device serial (dev EUI / NFC UID) → device ISO RFID tag →
  cow visual ear-tag number.
  """
  def resolve_identity(farm_id, tag_value) when is_binary(tag_value) do
    cond do
      device = get_farm_device_by(farm_id, :serial, tag_value) ->
        {:ok, %{device: device, cow: device.cow, matched_by: "device_serial"}}

      device = get_farm_device_by(farm_id, :iso_tag, tag_value) ->
        {:ok, %{device: device, cow: device.cow, matched_by: "iso_tag"}}

      cow = get_farm_cow_by_tag(farm_id, tag_value) ->
        {:ok, %{device: nil, cow: cow, matched_by: "cow_tag"}}

      true ->
        {:error, :unknown_tag}
    end
  end

  def resolve_identity(_farm_id, _tag_value), do: {:error, :unknown_tag}

  defp get_farm_device_by(farm_id, field, value) do
    from(d in Device, where: d.farm_id == ^farm_id and field(d, ^field) == ^value)
    |> Repo.one()
    |> case do
      nil -> nil
      device -> Repo.preload(device, :cow)
    end
  end

  defp get_farm_cow_by_tag(farm_id, tag) do
    Repo.get_by(Cow, farm_id: farm_id, tag_id: tag)
  end
end

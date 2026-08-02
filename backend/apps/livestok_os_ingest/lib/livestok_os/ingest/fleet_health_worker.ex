defmodule LivestokOs.Ingest.FleetHealthWorker do
  @moduledoc """
  Hourly Oban worker that watches the chip/gateway fleet:

  - **Silent devices** — active devices with no uplink for
    `@device_silent_hours` are marked `offline` (+ `DEVICE_OFFLINE` alert).
  - **Recovered devices** — offline devices seen again are marked `online`.
  - **Low battery** — devices whose latest reading reports battery below
    `@low_battery_pct` raise a `LOW_BATTERY` alert.
  - **Silent gateways** — gateways unseen for `@gateway_silent_hours` raise
    a `GATEWAY_OFFLINE` alert.

  Alerts are deduplicated: at most one unresolved alert of the same type per
  device/gateway within `@dedup_hours`.
  """
  use Oban.Worker, queue: :fleet, max_attempts: 3

  import Ecto.Query, warn: false

  alias LivestokOs.{Fleet, Operations, Repo}
  alias LivestokOs.Infrastructure.LoraGateway
  alias LivestokOs.Operations.Alert
  alias LivestokOs.Telemetry.{Device, SensorReading}

  require Logger

  @device_silent_hours 12
  @gateway_silent_hours 2
  @low_battery_pct 15.0
  @dedup_hours 24

  @impl Oban.Worker
  def perform(_job) do
    now = DateTime.utc_now()

    marked_offline = mark_silent_devices_offline(now)
    recovered = mark_recovered_devices_online(now)
    low_battery = alert_low_battery_devices()
    gateway_alerts = alert_silent_gateways(now)

    Logger.info(
      "FleetHealthWorker: #{marked_offline} offline, #{recovered} recovered, " <>
        "#{low_battery} low-battery alerts, #{gateway_alerts} gateway alerts"
    )

    :ok
  end

  # ── Silent devices ────────────────────────────────────────────────────

  defp mark_silent_devices_offline(now) do
    cutoff = DateTime.add(now, -@device_silent_hours * 3600, :second)

    from(d in Device,
      where:
        d.status in ["online", "active"] and
          not is_nil(d.last_seen_at) and
          d.last_seen_at < ^cutoff
    )
    |> Repo.all()
    |> Enum.count(fn device ->
      with {:ok, updated} <- update_status(device, "offline"),
           _ <- Fleet.log_event(updated, "offline", "no uplink for #{@device_silent_hours}h", %{}) do
        maybe_alert(
          device.farm_id,
          device.cow_id,
          "DEVICE_OFFLINE",
          "Device #{device.serial} silent for over #{@device_silent_hours}h — check chip/collar",
          "warning"
        )

        true
      else
        _ -> false
      end
    end)
  end

  defp mark_recovered_devices_online(now) do
    cutoff = DateTime.add(now, -@device_silent_hours * 3600, :second)

    from(d in Device,
      where: d.status == "offline" and d.last_seen_at >= ^cutoff
    )
    |> Repo.all()
    |> Enum.count(fn device ->
      with {:ok, updated} <- update_status(device, "online"),
           _ <- Fleet.log_event(updated, "online", "uplink resumed", %{}) do
        true
      else
        _ -> false
      end
    end)
  end

  defp update_status(device, status) do
    device
    |> Ecto.Changeset.change(%{status: status})
    |> Repo.update()
  end

  # ── Battery ───────────────────────────────────────────────────────────

  defp alert_low_battery_devices do
    latest_battery_by_device()
    |> Enum.count(fn {device, battery} ->
      if battery < @low_battery_pct do
        maybe_alert(
          device.farm_id,
          device.cow_id,
          "LOW_BATTERY",
          "Device #{device.serial} battery at #{round(battery)}% — replace or recharge soon",
          "warning"
        )
      else
        false
      end
    end)
  end

  defp latest_battery_by_device do
    latest =
      from(r in SensorReading,
        distinct: r.device_id,
        where: not is_nil(r.battery_level) and not is_nil(r.device_id),
        order_by: [asc: r.device_id, desc: r.timestamp],
        select: {r.device_id, r.battery_level}
      )
      |> Repo.all()
      |> Map.new()

    from(d in Device, where: d.status not in ["retired"] and d.id in ^Map.keys(latest))
    |> Repo.all()
    |> Enum.map(fn device -> {device, Map.fetch!(latest, device.id)} end)
  end

  # ── Gateways ──────────────────────────────────────────────────────────

  defp alert_silent_gateways(now) do
    cutoff = DateTime.add(now, -@gateway_silent_hours * 3600, :second)

    from(g in LoraGateway,
      where: not is_nil(g.last_seen_at) and g.last_seen_at < ^cutoff
    )
    |> Repo.all()
    |> Enum.count(fn gateway ->
      maybe_alert(
        gateway.farm_id,
        nil,
        "GATEWAY_OFFLINE",
        "Gateway #{gateway.gateway_eui} silent for over #{@gateway_silent_hours}h — " <>
          "collar coverage degraded",
        "critical"
      )
    end)
  end

  # ── Alert dedup ───────────────────────────────────────────────────────

  # Creates the alert unless an unresolved one with the same type and message
  # prefix exists within the dedup window. Returns true when created.
  defp maybe_alert(farm_id, cow_id, type, message, severity) do
    prefix = message |> String.split("—") |> hd() |> String.trim()
    cutoff = DateTime.add(DateTime.utc_now(), -@dedup_hours * 3600, :second)

    exists? =
      from(a in Alert,
        where:
          a.type == ^type and
            a.is_resolved == false and
            like(a.message, ^"#{prefix}%") and
            a.inserted_at >= ^cutoff
      )
      |> scope_farm(farm_id)
      |> Repo.exists?()

    if exists? do
      false
    else
      case Operations.create_alert(%{
             type: type,
             message: message,
             is_resolved: false,
             farm_id: farm_id,
             cow_id: cow_id,
             severity: severity
           }) do
        {:ok, _alert} -> true
        {:error, _} -> false
      end
    end
  end

  defp scope_farm(query, nil), do: query
  defp scope_farm(query, farm_id), do: where(query, [a], a.farm_id == ^farm_id)
end

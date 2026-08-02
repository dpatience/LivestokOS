defmodule LivestokOs.Ingest.RetentionWorker do
  @moduledoc """
  Prunes append-only audit/event tables that would otherwise grow without
  bound. Complements `DownsamplerWorker`, which handles high-frequency
  `sensor_readings` via rollup — this worker handles the lower-volume event
  logs where old rows have no analytical value once past their window.

  Retention windows (days) are config-overridable:

      config :livestok_os_ingest, :retention,
        device_events: 180,
        scan_events: 365,
        geofence_events: 180,
        agent_actions: 365,
        resolved_alerts: 90

  Set any window to `:infinity` to keep a table forever. Deletes run in
  bounded batches to avoid long locks.
  """
  use Oban.Worker, queue: :maintenance, unique: [period: 86_400], max_attempts: 3

  import Ecto.Query, warn: false

  alias LivestokOs.Repo

  require Logger

  @defaults [
    device_events: 180,
    scan_events: 365,
    geofence_events: 180,
    agent_actions: 365,
    resolved_alerts: 90
  ]

  @batch 5_000

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    config = Keyword.merge(@defaults, Application.get_env(:livestok_os_ingest, :retention, []))

    results = %{
      device_events: prune("device_events", :inserted_at, config[:device_events]),
      scan_events: prune("scan_events", :scanned_at, config[:scan_events]),
      geofence_events: prune("geofence_events", :inserted_at, config[:geofence_events]),
      agent_actions: prune("agent_actions", :inserted_at, config[:agent_actions]),
      resolved_alerts: prune_resolved_alerts(config[:resolved_alerts])
    }

    Logger.info("[RetentionWorker] pruned #{inspect(results)}")
    :ok
  end

  defp prune(_table, _column, :infinity), do: 0
  defp prune(_table, _column, nil), do: 0

  defp prune(table, column, days) when is_integer(days) do
    cutoff = DateTime.utc_now() |> DateTime.add(-days * 86_400, :second)
    delete_in_batches(fn -> select_ids(table, column, cutoff) end, table)
  end

  defp prune_resolved_alerts(:infinity), do: 0
  defp prune_resolved_alerts(nil), do: 0

  defp prune_resolved_alerts(days) when is_integer(days) do
    cutoff = DateTime.utc_now() |> DateTime.add(-days * 86_400, :second)

    delete_in_batches(
      fn ->
        from(a in "alerts",
          where: a.is_resolved == true and a.inserted_at < ^cutoff,
          select: a.id,
          limit: @batch
        )
        |> Repo.all()
      end,
      "alerts"
    )
  end

  defp select_ids(table, column, cutoff) do
    from(t in table,
      where: field(t, ^column) < ^cutoff,
      select: t.id,
      limit: @batch
    )
    |> Repo.all()
  end

  # Repeatedly fetch a bounded batch of ids and delete them until none remain.
  defp delete_in_batches(fetch_ids_fun, table, acc \\ 0) do
    case fetch_ids_fun.() do
      [] ->
        acc

      ids ->
        {deleted, _} =
          from(t in table, where: t.id in ^ids) |> Repo.delete_all()

        if deleted < @batch do
          acc + deleted
        else
          delete_in_batches(fetch_ids_fun, table, acc + deleted)
        end
    end
  end
end

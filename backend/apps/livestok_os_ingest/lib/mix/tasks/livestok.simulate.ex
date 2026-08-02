defmodule Mix.Tasks.Livestok.Simulate do
  @moduledoc """
  Feeds synthetic collar telemetry into the ingest pipeline for a farm.

      # one burst (one reading per active animal with a bound device)
      mix livestok.simulate --farm 1

      # continuous stream every 2s for 60s
      mix livestok.simulate --farm 1 --stream --interval 2000 --duration 60000

  Useful for exercising the digital twin, geofence enforcement, and alerts
  without physical hardware. Not for production.
  """
  use Mix.Task

  @shortdoc "Push simulated device telemetry for a farm"

  @switches [farm: :integer, stream: :boolean, interval: :integer, duration: :integer]

  @impl Mix.Task
  def run(args) do
    {opts, _, _} = OptionParser.parse(args, switches: @switches)

    farm_id = opts[:farm] || Mix.raise("--farm <id> is required")

    Mix.Task.run("app.start")

    if opts[:stream] do
      interval = opts[:interval] || 5_000
      duration = opts[:duration] || 30_000

      {:ok, pid} = LivestokOs.Ingest.Simulator.start_stream(farm_id, interval_ms: interval)
      Mix.shell().info("Streaming farm #{farm_id} for #{duration}ms (every #{interval}ms)…")
      Process.sleep(duration)
      LivestokOs.Ingest.Simulator.stop(pid)
      Mix.shell().info("Simulation stream stopped.")
    else
      {count, _positions} = LivestokOs.Ingest.Simulator.tick(farm_id)
      Mix.shell().info("Pushed #{count} simulated readings for farm #{farm_id}.")
    end
  end
end

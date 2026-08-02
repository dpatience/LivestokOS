defmodule LivestokOs.Satellite.Scheduler do
  @moduledoc """
  Daily Oban cron worker that fans out satellite work for every farm:

  - one `NdviJob` per active keep_in paddock (deduped by the job's own
    4-day unique window, matching the Sentinel-2 revisit cycle)
  - one `WeatherJob` per active keep_in paddock (unique per day)

  Farms without the `:satellite_ndvi` feature are filtered again inside the
  jobs, so enqueuing here is optimistic and cheap.
  """
  use Oban.Worker, queue: :satellite, max_attempts: 2

  import Ecto.Query, warn: false

  alias LivestokOs.Repo
  alias LivestokOs.Infrastructure.Geofence
  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Satellite.{NdviJob, WeatherJob}

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    paddocks =
      Repo.all(
        from(g in Geofence,
          join: f in Farm,
          on: f.id == g.farm_id,
          where:
            g.is_active == true and g.enforcement_scope == "keep_in" and
              f.grazing_mode in [:pasture, :mixed],
          select: {g.id, g.farm_id}
        )
      )

    Enum.each(paddocks, fn {paddock_id, farm_id} ->
      args = %{paddock_id: paddock_id, farm_id: farm_id}

      Oban.insert(NdviJob.new(args))
      Oban.insert(WeatherJob.new(args))
    end)

    Logger.info(
      "[Satellite.Scheduler] Enqueued NDVI + weather jobs for #{length(paddocks)} paddocks"
    )

    :ok
  end
end

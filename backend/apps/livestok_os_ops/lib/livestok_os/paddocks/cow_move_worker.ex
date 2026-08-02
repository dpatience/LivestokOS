defmodule LivestokOs.Paddocks.CowMoveWorker do
  @moduledoc """
  Gradually moves a cow's synthetic GPS from one point to another when
  reassigned between paddocks (manual assignment or herd rotation).

  Inserts interpolated `sensor_readings` every few seconds so live maps show
  the herd walking to the new paddock instead of teleporting.
  """
  use Oban.Worker, queue: :satellite, max_attempts: 3

  import Ecto.Query, warn: false

  alias LivestokOs.Repo
  alias LivestokOs.Telemetry.SensorReading

  @steps 10
  @interval_sec 6

  @doc "Schedules the first step of a gradual move (or continues from `step`)."
  def schedule(args, step \\ 1) do
    schedule_in = if step == 1, do: 0, else: @interval_sec

    args
    |> Map.put("step", step)
    |> Map.put("total", @steps)
    |> new(schedule_in: schedule_in)
    |> Oban.insert()
  end

  @doc """
  Starts a gradual move when `from` and `to` differ; otherwise seeds one reading at `to`.
  """
  def start_move(farm_id, cow_id, from_lat, from_lng, to_lat, to_lng) do
    if same_point?(from_lat, from_lng, to_lat, to_lng) do
      insert_position(farm_id, cow_id, to_lat, to_lng)
      :ok
    else
      schedule(%{
        "farm_id" => farm_id,
        "cow_id" => cow_id,
        "from_lat" => from_lat,
        "from_lng" => from_lng,
        "to_lat" => to_lat,
        "to_lng" => to_lng
      })
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    step = args["step"]
    total = args["total"]
    t = step / total

    lat = lerp(args["from_lat"], args["to_lat"], t)
    lng = lerp(args["from_lng"], args["to_lng"], t)

    insert_position(args["farm_id"], args["cow_id"], lat, lng)

    if step < total do
      schedule(args, step + 1)
    end

    :ok
  end

  defp insert_position(farm_id, cow_id, lat, lng) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    %SensorReading{}
    |> SensorReading.changeset(%{
      cow_id: cow_id,
      farm_id: farm_id,
      latitude: lat,
      longitude: lng,
      timestamp: now,
      source: "manual_assignment",
      activity: "grazing"
    })
    |> Repo.insert()
  end

  defp lerp(a, b, t) when is_number(a) and is_number(b), do: a + (b - a) * t

  defp same_point?(a_lat, a_lng, b_lat, b_lng) do
    abs(a_lat - b_lat) < 0.00001 and abs(a_lng - b_lng) < 0.00001
  end
end

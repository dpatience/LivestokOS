defmodule LivestokOs.Ingest.Simulator do
  @moduledoc """
  Synthetic device fleet for development, demos, and load testing.

  Generates realistic GPS-collar telemetry for a farm's animals and pushes it
  through the *real* ingest pipeline (`Producer` → Broadway → digital twin →
  geofence enforcement), so the whole system can be exercised end-to-end
  without physical chips.

  Each animal does a bounded random walk around a base coordinate (the farm's
  first keep-in paddock centroid when available), with a plausible behavior,
  speed, and slowly-draining battery. State is held per animal so successive
  ticks form a coherent track.

  Run a one-off burst:

      LivestokOs.Ingest.Simulator.tick(farm_id)

  Or a continuous stream (returns a pid; stop with `stop/1`):

      {:ok, pid} = LivestokOs.Ingest.Simulator.start_stream(farm_id, interval_ms: 2_000)
  """
  use GenServer

  import Ecto.Query, warn: false

  alias LivestokOs.Ingest.Producer
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Repo
  alias LivestokOs.Telemetry.Device

  require Logger

  @behaviors ~w(grazing ruminating walking resting)
  @default_base {-1.2921, 36.8219}

  # ── one-off ─────────────────────────────────────────────────────────

  @doc """
  Emits one reading per animal on the farm. Returns the number pushed.
  `opts[:positions]` may carry a per-cow `%{cow_id => {lat, lng}}` map to
  continue a track (used by the streaming server).
  """
  def tick(farm_id, opts \\ []) do
    positions = Keyword.get(opts, :positions, %{})
    base = base_coord(farm_id)

    animals = animals_with_devices(farm_id)

    messages =
      Enum.map(animals, fn {cow, device} ->
        {lat, lng} = Map.get(positions, cow.id, jitter(base))
        build_message(cow, device, {lat, lng})
      end)

    if messages != [] do
      Producer.push_many(Enum.map(messages, & &1.message))
    end

    new_positions =
      Map.new(messages, fn %{cow_id: id, position: pos} -> {id, pos} end)

    {length(messages), new_positions}
  end

  # ── streaming ───────────────────────────────────────────────────────

  def start_stream(farm_id, opts \\ []) do
    GenServer.start_link(__MODULE__, {farm_id, opts})
  end

  def stop(pid), do: GenServer.stop(pid, :normal)

  @impl true
  def init({farm_id, opts}) do
    interval = Keyword.get(opts, :interval_ms, 5_000)
    Logger.info("[Simulator] streaming farm #{farm_id} every #{interval}ms")
    send(self(), :tick)
    {:ok, %{farm_id: farm_id, interval: interval, positions: %{}}}
  end

  @impl true
  def handle_info(:tick, state) do
    {count, positions} = tick(state.farm_id, positions: state.positions)
    Logger.debug("[Simulator] pushed #{count} readings for farm #{state.farm_id}")
    Process.send_after(self(), :tick, state.interval)
    {:noreply, %{state | positions: positions}}
  end

  # ── internals ───────────────────────────────────────────────────────

  defp animals_with_devices(farm_id) do
    from(c in Cow,
      where: c.farm_id == ^farm_id and c.status == "active",
      join: d in Device,
      on: d.cow_id == c.id and d.status != "retired",
      select: {c, d}
    )
    |> Repo.all()
  end

  defp build_message(cow, device, {lat, lng}) do
    behavior = Enum.random(@behaviors)

    reading_attrs = %{
      "timestamp" => DateTime.utc_now() |> DateTime.truncate(:second),
      "latitude" => lat,
      "longitude" => lng,
      "activity" => behavior,
      "behavior_label" => behavior,
      "behavior_confidence" => Float.round(0.6 + :rand.uniform() * 0.4, 3),
      "speed_mps" => speed_for(behavior),
      "battery_level" => Float.round(60.0 + :rand.uniform() * 40.0, 2),
      "source" => device.hardware_type || "sim_collar",
      "device_id" => device.id,
      "cow_id" => cow.id,
      "farm_id" => cow.farm_id,
      "data" => %{"simulated" => true}
    }

    %{
      cow_id: cow.id,
      position: {lat, lng},
      message: %{cow_id: cow.id, reading_attrs: reading_attrs}
    }
  end

  defp speed_for("walking"), do: Float.round(0.8 + :rand.uniform() * 0.6, 2)
  defp speed_for("grazing"), do: Float.round(:rand.uniform() * 0.3, 2)
  defp speed_for(_), do: 0.0

  # ~11 m of jitter per step (0.0001° ≈ 11 m at the equator).
  defp jitter({lat, lng}) do
    {lat + (:rand.uniform() - 0.5) * 0.0002, lng + (:rand.uniform() - 0.5) * 0.0002}
  end

  defp base_coord(farm_id) do
    case Repo.one(
           from(g in "geofences",
             where: g.farm_id == ^farm_id and g.is_active == true,
             select: g.geometry,
             limit: 1
           )
         ) do
      %{"type" => "circle", "center_lat" => lat, "center_lng" => lng} -> {lat, lng}
      %{"coordinates" => [[lng, lat] | _]} -> {lat, lng}
      _ -> @default_base
    end
  rescue
    _ -> @default_base
  end
end

defmodule LivestokOsWeb.Admin.Analytics do
  @moduledoc """
  Aggregate admin metrics without loading full device or agent-action tables.

  Used by the admin portal overview counts and the platform analyst LLM.
  """

  import Ecto.Query

  alias LivestokOs.Repo
  alias LivestokOs.Agent.Audit.AgentAction
  alias LivestokOs.AI.ConfirmedCase
  alias LivestokOs.Infrastructure.LoraGateway
  alias LivestokOs.Inventory
  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Paddocks
  alias LivestokOs.Satellite.NdviReading
  alias LivestokOs.Telemetry.{Device, SensorReading}

  @online_threshold_hours 24
  @max_problems 20

  @doc "Parse `from` / `to` ISO8601 params; defaults to the last 7 days."
  def parse_window(params) do
    to = parse_datetime(params["to"]) || DateTime.utc_now(:second)
    from = parse_datetime(params["from"]) || DateTime.add(to, -7, :day)
    {from, to}
  end

  @doc "Farm-scoped AI usage aggregates for a time window (no full action dump)."
  def ai_usage_summary(farm_id, from, to) do
    farm = Repo.get!(Farm, farm_id)
    base = action_query(farm_id, from, to)

    total = Repo.aggregate(base, :count, :id)

    conversations =
      Repo.one(
        from(a in base,
          select: count(a.conversation_id, :distinct)
        )
      ) || 0

    by_tier =
      Repo.all(
        from(a in base,
          group_by: a.tier,
          select: {a.tier, count(a.id)}
        )
      )
      |> Map.new()

    by_status =
      Repo.all(
        from(a in base,
          group_by: a.status,
          select: {a.status, count(a.id)}
        )
      )
      |> Map.new()

    top_tools =
      Repo.all(
        from(a in base,
          group_by: a.tool_name,
          select: %{tool: a.tool_name, count: count(a.id)},
          order_by: [desc: count(a.id)],
          limit: 8
        )
      )

    recent_failures =
      Repo.all(
        from(a in base,
          where: a.status == "error",
          order_by: [desc: a.inserted_at],
          limit: 5,
          select: %{
            id: a.id,
            tool_name: a.tool_name,
            tier: a.tier,
            conversation_id: a.conversation_id,
            inserted_at: a.inserted_at,
            error: fragment("?->>'error'", a.result)
          }
        )
      )

    cases_base =
      from(c in ConfirmedCase,
        where:
          c.farm_id == ^farm_id and not is_nil(c.confirmed_at) and
            c.confirmed_at >= ^from and c.confirmed_at <= ^to
      )

    cases_total = Repo.aggregate(cases_base, :count, :id)

    case_samples =
      Repo.all(
        from(c in cases_base,
          order_by: [desc: c.confirmed_at],
          limit: 5,
          select: %{
            id: c.id,
            situation_summary: c.situation_summary,
            confirmed_at: c.confirmed_at
          }
        )
      )

    %{
      farm: %{id: farm.id, name: farm.name, location: farm.location},
      window: %{from: from, to: to},
      agent_actions: %{
        total: total,
        conversations: conversations,
        by_tier: by_tier,
        by_status: by_status,
        top_tools: top_tools,
        recent_failures: recent_failures
      },
      confirmed_cases: %{total: cases_total, samples: case_samples}
    }
  end

  @doc """
  Device fleet aggregates. With `farm_id`, scopes to one tenant; otherwise platform-wide.
  Returns counts plus a capped list of problem devices only.
  """
  def device_fleet_summary(farm_id \\ nil) do
    online_cutoff = DateTime.utc_now() |> DateTime.add(-@online_threshold_hours * 3600, :second)

    device_base =
      if farm_id do
        from(d in Device, where: d.farm_id == ^farm_id)
      else
        Device
      end

    devices = Repo.all(device_base)
    device_ids = Enum.map(devices, & &1.id)

    battery_by_device = latest_batteries(device_ids)

    online =
      Enum.count(devices, fn d ->
        d.status in ["online", "active"] and d.last_seen_at &&
          DateTime.compare(d.last_seen_at, online_cutoff) != :lt
      end)

    offline = length(devices) - online

    low_battery =
      Enum.count(devices, fn d ->
        bat = Map.get(battery_by_device, d.id)
        bat != nil and bat < 30
      end)

    unpaired = Enum.count(devices, fn d -> is_nil(d.cow_id) end)
    retired = Enum.count(devices, fn d -> d.status == "retired" end)

    problems = build_problem_devices(devices, battery_by_device, online_cutoff)

    gateway_base =
      if farm_id do
        from(g in LoraGateway, where: g.farm_id == ^farm_id)
      else
        LoraGateway
      end

    gateways = Repo.all(gateway_base)

    gateway_offline =
      Enum.count(gateways, fn g ->
        g.status not in ["online", "active", nil] or
          (g.last_seen_at && DateTime.compare(g.last_seen_at, online_cutoff) == :lt)
      end)

    farms_breakdown =
      if farm_id do
        []
      else
        platform_farm_device_counts(online_cutoff)
      end

    %{
      farm_id: farm_id,
      counts: %{
        total: length(devices),
        online: online,
        offline: offline,
        low_battery: low_battery,
        unpaired: unpaired,
        retired: retired,
        gateways: length(gateways),
        gateways_offline: gateway_offline
      },
      problems: problems,
      farms_breakdown: farms_breakdown
    }
  end

  @doc """
  Farm-scoped paddock NDVI aggregates for a time window.

  Returns per-paddock stats and a capped list of flagged paddocks only —
  not a full reading dump.
  """
  def ndvi_paddock_summary(farm_id, from, to) do
    farm = Repo.get!(Farm, farm_id)
    satellite_enabled = Inventory.feature_enabled?(farm_id, :satellite_ndvi)
    paddocks = Paddocks.overview(farm_id)

    readings_by_paddock =
      from(r in NdviReading,
        where:
          r.farm_id == ^farm_id and r.captured_at >= ^from and r.captured_at <= ^to,
        order_by: [asc: r.captured_at],
        select: %{
          paddock_id: r.paddock_id,
          ndvi_score: r.ndvi_score,
          captured_at: r.captured_at,
          is_stale: r.is_stale
        }
      )
      |> Repo.all()
      |> Enum.group_by(& &1.paddock_id)

    paddock_rows =
      Enum.map(paddocks, fn p ->
        window = Map.get(readings_by_paddock, p.id, [])
        window_stats = window_stats(window)
        flags = ndvi_flags(p.ndvi, window_stats)
        severity = length(flags)

        {severity,
         %{
           id: p.id,
           name: p.name,
           cow_count: p.cow_count,
           current_ndvi: p.ndvi,
           last_rotation_at: p.last_rotation_at,
           window: window_stats,
           flags: flags
         }}
      end)

    problems =
      paddock_rows
      |> Enum.filter(fn {severity, _} -> severity > 0 end)
      |> Enum.sort_by(fn {severity, _} -> -severity end)
      |> Enum.take(@max_problems)
      |> Enum.map(fn {_, row} -> row end)

    paddocks_summary = paddock_rows |> Enum.map(fn {_, row} -> row end)

    health_counts =
      paddocks
      |> Enum.map(fn p -> ndvi_health(p.ndvi) end)
      |> Enum.frequencies()

    readings_in_window =
      readings_by_paddock
      |> Map.values()
      |> List.flatten()
      |> length()

    with_current =
      Enum.count(paddocks, fn p -> p.ndvi != nil end)

    stale_current =
      Enum.count(paddocks, fn p ->
        p.ndvi && Map.get(p.ndvi, :is_stale)
      end)

    scores =
      paddocks
      |> Enum.flat_map(fn p ->
        case p.ndvi do
          %{score: s} when is_number(s) -> [s]
          _ -> []
        end
      end)

    farm_avg =
      if scores == [], do: nil, else: Float.round(Enum.sum(scores) / length(scores), 3)

    %{
      farm: %{
        id: farm.id,
        name: farm.name,
        location: farm.location,
        grazing_mode: farm.grazing_mode,
        satellite_ndvi_enabled: satellite_enabled
      },
      window: %{from: from, to: to},
      counts: %{
        paddocks_total: length(paddocks),
        with_current_ndvi: with_current,
        stale_current: stale_current,
        readings_in_window: readings_in_window,
        flagged_paddocks: length(problems),
        farm_avg_ndvi: farm_avg,
        by_health: %{
          healthy: Map.get(health_counts, "healthy", 0),
          moderate: Map.get(health_counts, "moderate", 0),
          sparse: Map.get(health_counts, "sparse", 0),
          bare: Map.get(health_counts, "bare", 0),
          stale: Map.get(health_counts, "stale", 0),
          unknown: Map.get(health_counts, "unknown", 0)
        }
      },
      paddocks: paddocks_summary,
      problems: problems
    }
  end

  defp window_stats([]) do
    %{
      readings_count: 0,
      avg: nil,
      min: nil,
      max: nil,
      first_at: nil,
      last_at: nil,
      recent_samples: []
    }
  end

  defp window_stats(readings) do
    scores = Enum.map(readings, & &1.ndvi_score)

    %{
      readings_count: length(readings),
      avg: Float.round(Enum.sum(scores) / length(scores), 3),
      min: Enum.min(scores) |> Float.round(3),
      max: Enum.max(scores) |> Float.round(3),
      first_at: List.first(readings).captured_at,
      last_at: List.last(readings).captured_at,
      recent_samples:
        readings
        |> Enum.take(-3)
        |> Enum.map(fn r ->
          %{ndvi_score: Float.round(r.ndvi_score, 3), captured_at: r.captured_at}
        end)
    }
  end

  defp ndvi_flags(current, %{readings_count: count}) do
    []
    |> maybe_add(count == 0, "no_readings_in_window")
    |> maybe_add(current == nil, "no_current_ndvi")
    |> maybe_add(current != nil && Map.get(current, :is_stale), "stale_current")
    |> maybe_add(
      current != nil && is_number(Map.get(current, :score)) && current.score < 0.4,
      "low_biomass"
    )
    |> maybe_add(
      current != nil && ndvi_health(current) in ["bare", "sparse"],
      "poor_health"
    )
  end

  defp ndvi_health(nil), do: "unknown"

  defp ndvi_health(%{is_stale: true}), do: "stale"
  defp ndvi_health(%{score: score}) when score >= 0.6, do: "healthy"
  defp ndvi_health(%{score: score}) when score >= 0.4, do: "moderate"
  defp ndvi_health(%{score: score}) when score >= 0.2, do: "sparse"
  defp ndvi_health(_), do: "bare"

  defp action_query(farm_id, from, to) do
    from(a in AgentAction,
      where: a.farm_id == ^farm_id and a.inserted_at >= ^from and a.inserted_at <= ^to
    )
  end

  defp latest_batteries([]), do: %{}

  defp latest_batteries(device_ids) do
    from(r in SensorReading,
      where: r.device_id in ^device_ids and not is_nil(r.battery_level),
      distinct: r.device_id,
      order_by: [asc: r.device_id, desc: r.timestamp],
      select: {r.device_id, r.battery_level}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp build_problem_devices(devices, battery_by_device, online_cutoff) do
    devices
    |> Enum.map(fn d ->
      bat = Map.get(battery_by_device, d.id)
      reasons = problem_reasons(d, bat, online_cutoff)
      severity = length(reasons)

      {severity, %{
        id: d.id,
        serial: d.serial,
        farm_id: d.farm_id,
        hardware_type: d.hardware_type,
        status: d.status,
        battery_level: bat,
        last_seen_at: d.last_seen_at,
        paired: not is_nil(d.cow_id),
        reasons: reasons
      }}
    end)
    |> Enum.filter(fn {severity, _} -> severity > 0 end)
    |> Enum.sort_by(fn {severity, _} -> -severity end)
    |> Enum.take(@max_problems)
    |> Enum.map(fn {_, row} -> row end)
  end

  defp problem_reasons(d, bat, online_cutoff) do
    []
    |> maybe_add(d.status == "retired", "retired")
    |> maybe_add(
      d.status not in ["online", "active"] or is_nil(d.last_seen_at) or
        DateTime.compare(d.last_seen_at, online_cutoff) == :lt,
      "offline"
    )
    |> maybe_add(bat != nil and bat < 30, "low_battery")
    |> maybe_add(is_nil(d.cow_id) and d.status != "retired", "unpaired")
    |> maybe_add(d.status == "error", "error_status")
  end

  defp maybe_add(list, true, reason), do: list ++ [reason]
  defp maybe_add(list, false, _reason), do: list

  defp platform_farm_device_counts(online_cutoff) do
    from(d in Device,
      group_by: d.farm_id,
      select: {d.farm_id, count(d.id)}
    )
    |> Repo.all()
    |> Enum.map(fn {farm_id, total} ->
      farm = Repo.get(Farm, farm_id)

      online =
        Repo.aggregate(
          from(d in Device,
            where:
              d.farm_id == ^farm_id and d.status in ["online", "active"] and
                not is_nil(d.last_seen_at) and d.last_seen_at >= ^online_cutoff
          ),
          :count,
          :id
        )

      %{
        farm_id: farm_id,
        farm_name: farm && farm.name,
        total: total,
        online: online,
        offline: total - online
      }
    end)
    |> Enum.sort_by(& &1.total, :desc)
  end

  defp parse_datetime(nil), do: nil

  defp parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> DateTime.truncate(dt, :second)
      _ -> nil
    end
  end

  defp parse_datetime(%DateTime{} = dt), do: DateTime.truncate(dt, :second)
  defp parse_datetime(_), do: nil
end

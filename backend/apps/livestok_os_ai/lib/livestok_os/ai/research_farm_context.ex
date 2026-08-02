defmodule LivestokOs.AI.ResearchFarmContext do
  @moduledoc """
  Aggregates farm data from the LivestokOS database for research synthesis.

  Caps samples so prompts stay bounded — never dumps full tables.
  """

  import Ecto.Query

  alias LivestokOs.Repo
  alias LivestokOs.AI.ResearchFarmContext.{AgentActionRow, FarmFactRow}
  alias LivestokOs.AI.ConfirmedCase
  alias LivestokOs.Infrastructure.Geofence
  alias LivestokOs.Inventory.{Cow, Farm}
  alias LivestokOs.Operations.{Alert, DiaryEntry}
  alias LivestokOs.Satellite.NdviReading
  alias LivestokOs.Telemetry.Device

  @sample_limit 5

  @doc "Farm-scoped operational snapshot for research papers."
  def farm_snapshot(farm_id) when is_integer(farm_id) do
    farm = Repo.get!(Farm, farm_id)
    cutoff = DateTime.add(DateTime.utc_now(), -30, :day)

    %{
      farm: %{
        id: farm.id,
        name: farm.name,
        location: farm.location,
        grazing_mode: farm.grazing_mode,
        timezone: Map.get(farm, :timezone)
      },
      herd: herd_summary(farm_id),
      alerts: alerts_summary(farm_id),
      devices: devices_summary(farm_id),
      paddocks: paddocks_summary(farm_id),
      confirmed_cases: case_samples(farm_id),
      farm_facts: fact_samples(farm_id),
      diary: diary_samples(farm_id),
      agent_activity: agent_summary(farm_id, cutoff)
    }
  end

  @doc "Platform-wide rollup when no single farm is selected."
  def platform_snapshot do
    farms =
      Repo.all(from(f in Farm, order_by: [asc: f.name], limit: 20, select: %{id: f.id, name: f.name}))

    %{
      farms_total: Repo.aggregate(Farm, :count, :id),
      farms: farms,
      herd_total: Repo.aggregate(Cow, :count, :id),
      open_alerts: Repo.aggregate(from(a in Alert, where: a.is_resolved == false), :count, :id),
      devices_total: Repo.aggregate(Device, :count, :id),
      per_farm: Enum.map(farms, fn f -> Map.put(f, :snapshot, farm_snapshot(f.id)) end)
    }
  end

  defp herd_summary(farm_id) do
    cows =
      from(c in Cow, where: c.farm_id == ^farm_id, select: {c.status, count(c.id)}, group_by: c.status)
      |> Repo.all()
      |> Map.new()

    %{
      total: Enum.sum(Map.values(cows)),
      by_status: cows
    }
  end

  defp alerts_summary(farm_id) do
    open =
      from(a in Alert,
        where: a.farm_id == ^farm_id and a.is_resolved == false,
        order_by: [desc: a.inserted_at],
        limit: @sample_limit,
        select: %{type: a.type, message: a.message, severity: a.severity, inserted_at: a.inserted_at}
      )
      |> Repo.all()

    %{
      open_count:
        Repo.aggregate(from(a in Alert, where: a.farm_id == ^farm_id and a.is_resolved == false), :count, :id),
      samples: open
    }
  end

  defp devices_summary(farm_id) do
    online_cutoff = DateTime.add(DateTime.utc_now(), -24 * 3600, :second)

    total = Repo.aggregate(from(d in Device, where: d.farm_id == ^farm_id), :count, :id)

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

    %{total: total, online: online}
  end

  defp paddocks_summary(farm_id) do
    paddocks =
      from(g in Geofence,
        where: g.farm_id == ^farm_id and g.is_active == true,
        order_by: [asc: g.name],
        limit: @sample_limit,
        select: %{id: g.id, name: g.name}
      )
      |> Repo.all()

    Enum.map(paddocks, fn p ->
      ndvi =
        from(r in NdviReading,
          where: r.paddock_id == ^p.id,
          order_by: [desc: r.captured_at],
          limit: 1,
          select: %{ndvi_score: r.ndvi_score, captured_at: r.captured_at, is_stale: r.is_stale}
        )
        |> Repo.one()

      cow_count =
        Repo.aggregate(
          from(c in Cow, where: c.farm_id == ^farm_id and c.assigned_paddock_id == ^p.id),
          :count,
          :id
        )

      %{name: p.name, cow_count: cow_count, ndvi: ndvi}
    end)
  end

  defp case_samples(farm_id) do
    from(c in ConfirmedCase,
      where: c.farm_id == ^farm_id and not is_nil(c.confirmed_at),
      order_by: [desc: c.confirmed_at],
      limit: @sample_limit,
      select: %{
        situation_summary: c.situation_summary,
        confirmed_at: c.confirmed_at
      }
    )
    |> Repo.all()
  end

  defp fact_samples(farm_id) do
    from(f in FarmFactRow,
      where: f.farm_id == ^farm_id,
      order_by: [desc: f.inserted_at],
      limit: @sample_limit,
      select: %{content: f.content, source: f.source, inserted_at: f.inserted_at}
    )
    |> Repo.all()
  end

  defp diary_samples(farm_id) do
    from(d in DiaryEntry,
      where: d.farm_id == ^farm_id,
      order_by: [desc: d.recorded_at],
      limit: @sample_limit,
      select: %{
        category: d.category,
        note: d.note,
        recorded_at: d.recorded_at
      }
    )
    |> Repo.all()
  end

  defp agent_summary(farm_id, cutoff) do
    base = from(a in AgentActionRow, where: a.farm_id == ^farm_id and a.inserted_at >= ^cutoff)

    top_tools =
      from(a in base,
        group_by: a.tool_name,
        select: {a.tool_name, count(a.id)},
        order_by: [desc: count(a.id)],
        limit: 5
      )
      |> Repo.all()
      |> Map.new()

    %{actions_30d: Repo.aggregate(base, :count, :id), top_tools: top_tools}
  end
end

defmodule LivestokOs.AI.ResearchFarmContext.FarmFactRow do
  @moduledoc false
  use Ecto.Schema

  @primary_key {:id, :id, autogenerate: true}
  schema "farm_facts" do
    field :farm_id, :id
    field :content, :string
    field :source, :string
    field :inserted_at, :utc_datetime
  end
end

defmodule LivestokOs.AI.ResearchFarmContext.AgentActionRow do
  @moduledoc false
  use Ecto.Schema

  @primary_key {:id, :id, autogenerate: true}
  schema "agent_actions" do
    field :farm_id, :id
    field :tool_name, :string
    field :inserted_at, :utc_datetime
  end
end

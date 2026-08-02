defmodule LivestokOs.Satellite.NdviReadings do
  @moduledoc """
  Context for querying NDVI readings per paddock.

  This is the primary interface used by Stage 4 carbon math and Stage 6
  grass recovery to access satellite data.
  """

  import Ecto.Query, warn: false
  alias LivestokOs.Repo
  alias LivestokOs.Infrastructure.Geofence
  alias LivestokOs.Inventory
  alias LivestokOs.Satellite.{NdviJob, NdviReading}

  @doc """
  Returns the most recent NDVI reading for a paddock.

  Returns:
  - `{:ok, %NdviReading{}}` — fresh reading found
  - `{:error, :stale}` — reading exists but `is_stale = true`
  - `{:error, :no_data}` — no reading exists for this paddock
  """
  def latest_ndvi_for_paddock(paddock_id) do
    reading =
      from(r in NdviReading,
        where: r.paddock_id == ^paddock_id,
        order_by: [desc: r.captured_at],
        limit: 1
      )
      |> Repo.one()

    case reading do
      nil -> {:error, :no_data}
      %NdviReading{is_stale: true} -> {:error, :stale}
      %NdviReading{} = r -> {:ok, r}
    end
  end

  @doc """
  Enqueues an NdviJob for a single paddock (async). Skips farms without
  `:satellite_ndvi` (zero-grazing-only farms).
  """
  def enqueue_paddock_ndvi(paddock_id, farm_id)
      when is_integer(paddock_id) and is_integer(farm_id) do
    if Inventory.feature_enabled?(farm_id, :satellite_ndvi) do
      %{paddock_id: paddock_id, farm_id: farm_id}
      |> NdviJob.new()
      |> Oban.insert()
    else
      {:ok, :skipped}
    end
  end

  @doc """
  Enqueues an NdviJob for every active keep_in paddock in a farm.
  Returns `{:ok, count}` or `{:error, :feature_disabled}`.
  """
  def enqueue_farm_ndvi_jobs(farm_id) when is_integer(farm_id) do
    if Inventory.feature_enabled?(farm_id, :satellite_ndvi) do
      paddocks = list_farm_paddocks(farm_id)

      count =
        Enum.count(paddocks, fn paddock ->
          match?({:ok, _}, enqueue_paddock_ndvi(paddock.id, farm_id))
        end)

      {:ok, count}
    else
      {:error, :feature_disabled}
    end
  end

  @doc """
  Fetches NDVI immediately for every paddock on a farm (runs jobs inline).
  Used after paddock creation and from the farm app's "Refresh satellite" action.
  """
  def refresh_farm_ndvi(farm_id) when is_integer(farm_id) do
    if Inventory.feature_enabled?(farm_id, :satellite_ndvi) do
      results =
        farm_id
        |> list_farm_paddocks()
        |> Enum.map(&refresh_paddock_ndvi(&1.id, farm_id))

      {:ok, results}
    else
      {:error, :feature_disabled}
    end
  end

  @doc """
  Fetches NDVI for one paddock synchronously. Returns a result map suitable for APIs.
  """
  def refresh_paddock_ndvi(paddock_id, farm_id)
      when is_integer(paddock_id) and is_integer(farm_id) do
    base = %{paddock_id: paddock_id, farm_id: farm_id}

    if Inventory.feature_enabled?(farm_id, :satellite_ndvi) do
      job = %Oban.Job{args: %{"paddock_id" => paddock_id, "farm_id" => farm_id}}

      case NdviJob.perform(job) do
        {:ok, %NdviReading{ndvi_score: score}} ->
          Map.merge(base, %{status: "ok", ndvi_score: score})

        {:error, reason} ->
          Map.merge(base, %{status: "error", reason: inspect(reason)})

        {:discard, reason} ->
          Map.merge(base, %{status: "skipped", reason: inspect(reason)})

        other ->
          Map.merge(base, %{status: "error", reason: inspect(other)})
      end
    else
      Map.merge(base, %{status: "skipped", reason: "feature_disabled"})
    end
  end

  @doc """
  Coverage report: paddocks per farm and how many have at least one NDVI reading.
  """
  def coverage_by_farm do
    paddock_counts =
      from(g in Geofence,
        where: g.is_active == true and g.enforcement_scope == "keep_in",
        group_by: g.farm_id,
        select: {g.farm_id, count(g.id)}
      )
      |> Repo.all()
      |> Map.new()

    ndvi_counts =
      from(r in NdviReading,
        join: g in Geofence,
        on: g.id == r.paddock_id,
        where: g.is_active == true and g.enforcement_scope == "keep_in",
        distinct: r.paddock_id,
        select: {g.farm_id, r.paddock_id}
      )
      |> Repo.all()
      |> Enum.group_by(fn {farm_id, _} -> farm_id end, fn {_, paddock_id} -> paddock_id end)
      |> Map.new(fn {farm_id, ids} -> {farm_id, length(ids)} end)

    Enum.map(paddock_counts, fn {farm_id, paddock_count} ->
      %{
        farm_id: farm_id,
        paddock_count: paddock_count,
        paddocks_with_ndvi: Map.get(ndvi_counts, farm_id, 0)
      }
    end)
  end

  defp list_farm_paddocks(farm_id) do
    Repo.all(
      from(g in Geofence,
        where:
          g.farm_id == ^farm_id and g.is_active == true and
            g.enforcement_scope == "keep_in"
      )
    )
  end
end

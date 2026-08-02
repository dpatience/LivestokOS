defmodule LivestokOs.Paddocks do
  @moduledoc """
  Paddock dashboard context: geofence paddocks with NDVI health, cow positions,
  and manual herd rotation.
  """

  import Ecto.Query, warn: false
  alias LivestokOs.Repo
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Infrastructure.{Geofence, GeofenceEnforcer, RotationEvent, DeterrentCommands}
  alias LivestokOs.Satellite.NdviReading
  alias LivestokOs.Telemetry.SensorReading
  alias LivestokOs.Operations
  alias LivestokOs.Paddocks.CowMoveWorker

  @position_cutoff_hours 24

  @doc """
  Returns paddocks for a farm with latest NDVI, cow counts, and last rotation.
  """
  def overview(farm_id) when is_integer(farm_id) do
    paddocks = list_paddocks(farm_id)
    ndvi_map = latest_ndvi_by_paddock(farm_id)
    positions = latest_cow_positions(farm_id)
    assigned_map = assigned_cows_by_paddock(farm_id)
    assignment_by_cow = assignment_map(farm_id)
    rotation_map = last_rotation_by_paddock(farm_id)

    Enum.map(paddocks, fn paddock ->
      ndvi = Map.get(ndvi_map, paddock.id)
      assigned_ids = Map.get(assigned_map, paddock.id, [])
      cows_inside = cows_in_paddock(paddock, positions, assigned_ids, assignment_by_cow)

      %{
        id: paddock.id,
        name: paddock.name,
        enforcement_scope: paddock.enforcement_scope,
        geometry: paddock.geometry,
        is_active: paddock.is_active,
        description: paddock.description,
        inserted_at: paddock.inserted_at,
        ndvi: serialize_ndvi(ndvi),
        cow_count: length(cows_inside),
        cow_ids: Enum.map(cows_inside, fn {cow_id, _, _} -> cow_id end),
        last_rotation_at: Map.get(rotation_map, paddock.id)
      }
    end)
  end

  @doc """
  Sets which cows are manually assigned to a paddock.

  Cows not in `cow_ids` but previously assigned here are cleared.
  Each assigned cow gets a synthetic GPS reading at the paddock centroid so
  rotation and live maps work even without collar telemetry.
  """
  def assign_cows(farm_id, paddock_id, cow_ids) when is_list(cow_ids) do
    with {:ok, paddock} <- fetch_paddock(paddock_id, farm_id) do
      cow_ids = cow_ids |> Enum.map(&parse_id/1) |> Enum.uniq()
      positions = latest_positions_map(farm_id)
      {to_lat, to_lng} = paddock_centroid(paddock.geometry)

      Repo.transaction(fn ->
        valid_cows =
          from(c in Cow,
            where: c.farm_id == ^farm_id and c.id in ^cow_ids
          )
          |> Repo.all()

        valid_ids = valid_cows |> Enum.map(& &1.id) |> MapSet.new()

        if MapSet.size(valid_ids) != length(cow_ids) do
          Repo.rollback(:invalid_cows)
        end

        from(c in Cow,
          where:
            c.farm_id == ^farm_id and c.assigned_paddock_id == ^paddock.id and
              c.id not in ^cow_ids
        )
        |> Repo.update_all(set: [assigned_paddock_id: nil])

        from(c in Cow,
          where:
            c.farm_id == ^farm_id and c.id in ^cow_ids and
              (is_nil(c.assigned_paddock_id) or c.assigned_paddock_id != ^paddock.id)
        )
        |> Repo.update_all(set: [assigned_paddock_id: paddock.id])

        Enum.each(valid_cows, fn cow ->
          from_pos = Map.get(positions, cow.id)
          {from_lat, from_lng} = position_or_centroid(from_pos, paddock)

          if cow.assigned_paddock_id != paddock.id do
            clear_manual_readings(farm_id, cow.id)
            CowMoveWorker.start_move(farm_id, cow.id, from_lat, from_lng, to_lat, to_lng)
          end
        end)

        %{paddock_id: paddock.id, cow_ids: cow_ids}
      end)
      |> case do
        {:ok, result} -> {:ok, result}
        {:error, :invalid_cows} -> {:error, :invalid_cows}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc """
  Records a manual herd rotation from one paddock to another.

  Creates a rotation event on the source paddock and issues move commands
  for each cow currently inside the source paddock.
  """
  def rotate_herd(farm_id, from_paddock_id, to_paddock_id) do
    with {:ok, from_paddock} <- fetch_paddock(from_paddock_id, farm_id),
         {:ok, to_paddock} <- fetch_paddock(to_paddock_id, farm_id),
         false <- from_paddock_id == to_paddock_id do
      positions = latest_cow_positions(farm_id)
      assigned_ids = list_assigned_cow_ids(farm_id, from_paddock.id)
      assignment_by_cow = assignment_map(farm_id)
      gps_inside = cows_in_paddock(from_paddock, positions, assigned_ids, assignment_by_cow)
      cows_inside = dedupe_cows(gps_inside)
      {to_lat, to_lng} = paddock_centroid(to_paddock.geometry)

      if cows_inside == [] do
        {:error, :no_cows_in_paddock}
      else
        {centroid_lat, centroid_lng} = compute_centroid(cows_inside)
        now = DateTime.utc_now()

        rotation =
          %RotationEvent{}
          |> RotationEvent.changeset(%{
            paddock_id: from_paddock.id,
            farm_id: farm_id,
            occurred_at: now,
            centroid_lat: centroid_lat,
            centroid_lng: centroid_lng
          })
          |> Repo.insert!()

        commands =
          Enum.map(cows_inside, fn {cow_id, lat, lng} ->
            {:ok, cmd} =
              DeterrentCommands.create_command(%{
                cow_id: cow_id,
                farm_id: farm_id,
                geofence_id: to_paddock.id,
                command_type: "move_to_paddock",
                issued_at: now,
                payload: %{
                  from_paddock_id: from_paddock.id,
                  from_paddock_name: from_paddock.name,
                  target_paddock_id: to_paddock.id,
                  target_paddock_name: to_paddock.name
                }
              })

            Operations.create_alert(%{
              cow_id: cow_id,
              type: "GRAZING_RECOMMENDATION",
              message:
                "Herd rotation: move from \"#{from_paddock.name}\" to \"#{to_paddock.name}\".",
              is_resolved: false
            })

            from(c in Cow, where: c.id == ^cow_id)
            |> Repo.update_all(set: [assigned_paddock_id: to_paddock.id])

            clear_manual_readings(farm_id, cow_id)
            {from_lat, from_lng} = position_or_centroid({lat, lng}, from_paddock)
            CowMoveWorker.start_move(farm_id, cow_id, from_lat, from_lng, to_lat, to_lng)

            cmd
          end)

        {:ok,
         %{
           rotation_event_id: rotation.id,
           cows_rotated: length(commands),
           from_paddock_id: from_paddock.id,
           to_paddock_id: to_paddock.id
         }}
      end
    else
      true -> {:error, :same_paddock}
      {:error, _} = err -> err
    end
  end

  @doc "Latest sensor positions for cows in a farm (24h window)."
  def cow_sensor_positions(farm_id) when is_integer(farm_id) do
    latest_cow_positions(farm_id)
    |> Enum.map(fn {cow_id, lat, lng} ->
      %{cow_id: cow_id, latitude: lat, longitude: lng, source: "sensor"}
    end)
  end

  @doc false
  def latest_positions_map(farm_id) do
    latest_cow_positions(farm_id) |> Map.new(fn {cow_id, lat, lng} -> {cow_id, {lat, lng}} end)
  end

  @doc false
  def list_farm_cows(farm_id) do
    Repo.all(from(c in Cow, where: c.farm_id == ^farm_id, order_by: [asc: c.name]))
  end

  # ---------------------------------------------------------------------------

  defp list_paddocks(farm_id) do
    Repo.all(
      from(g in Geofence,
        where:
          g.farm_id == ^farm_id and g.is_active == true and
            g.enforcement_scope == "keep_in",
        order_by: [asc: g.name]
      )
    )
  end

  defp fetch_paddock(id, farm_id) do
    case Repo.get_by(Geofence, id: id, farm_id: farm_id, is_active: true) do
      nil -> {:error, :not_found}
      paddock -> {:ok, paddock}
    end
  end

  defp latest_ndvi_by_paddock(farm_id) do
    subquery =
      from(r in NdviReading,
        where: r.farm_id == ^farm_id,
        distinct: r.paddock_id,
        order_by: [asc: r.paddock_id, desc: r.captured_at],
        select: %{
          paddock_id: r.paddock_id,
          ndvi_score: r.ndvi_score,
          captured_at: r.captured_at,
          is_stale: r.is_stale
        }
      )

    subquery
    |> Repo.all()
    |> Map.new(fn r -> {r.paddock_id, r} end)
  end

  defp last_rotation_by_paddock(farm_id) do
    from(e in RotationEvent,
      where: e.farm_id == ^farm_id,
      distinct: e.paddock_id,
      order_by: [asc: e.paddock_id, desc: e.occurred_at],
      select: {e.paddock_id, e.occurred_at}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp latest_cow_positions(farm_id) do
    cutoff = DateTime.add(DateTime.utc_now(), -@position_cutoff_hours * 3600, :second)

    from(r in SensorReading,
      where:
        r.farm_id == ^farm_id and not is_nil(r.latitude) and not is_nil(r.longitude) and
          r.timestamp >= ^cutoff,
      distinct: r.cow_id,
      order_by: [desc: r.timestamp]
    )
    |> Repo.all()
    |> Enum.map(fn r -> {r.cow_id, r.latitude, r.longitude} end)
  end

  defp cows_in_paddock(paddock, positions, assigned_ids, assignment_by_cow) do
    position_map = Map.new(positions, fn {id, lat, lng} -> {id, {lat, lng}} end)

    assigned_entries =
      Enum.map(assigned_ids, fn cow_id ->
        case Map.get(position_map, cow_id) do
          {lat, lng} -> {cow_id, lat, lng}
          nil -> {cow_id, nil, nil}
        end
      end)

    unassigned_gps =
      Enum.filter(positions, fn {cow_id, lat, lng} ->
        Map.get(assignment_by_cow, cow_id) == nil and
          GeofenceEnforcer.point_inside?(lat, lng, paddock.geometry)
      end)

    dedupe_cows(assigned_entries ++ unassigned_gps)
    |> Enum.reject(fn {cow_id, _, _} ->
      case Map.get(assignment_by_cow, cow_id) do
        nil -> false
        assigned_id when assigned_id != paddock.id -> true
        _ -> false
      end
    end)
  end

  defp assignment_map(farm_id) do
    from(c in Cow,
      where: c.farm_id == ^farm_id and not is_nil(c.assigned_paddock_id),
      select: {c.id, c.assigned_paddock_id}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp position_or_centroid({lat, lng}, _paddock) when is_number(lat) and is_number(lng),
    do: {lat, lng}

  defp position_or_centroid(_pos, paddock) do
    paddock_centroid(paddock.geometry)
  end

  defp clear_manual_readings(farm_id, cow_id) do
    from(r in SensorReading,
      where:
        r.farm_id == ^farm_id and r.cow_id == ^cow_id and r.source == "manual_assignment"
    )
    |> Repo.delete_all()
  end

  defp dedupe_cows(cows) do
    cows
    |> Enum.reverse()
    |> Enum.uniq_by(fn {cow_id, _, _} -> cow_id end)
    |> Enum.reverse()
  end

  defp assigned_cows_by_paddock(farm_id) do
    from(c in Cow,
      where: c.farm_id == ^farm_id and not is_nil(c.assigned_paddock_id),
      select: {c.assigned_paddock_id, c.id}
    )
    |> Repo.all()
    |> Enum.group_by(fn {paddock_id, _} -> paddock_id end, fn {_, cow_id} -> cow_id end)
  end

  defp list_assigned_cow_ids(farm_id, paddock_id) do
    from(c in Cow,
      where: c.farm_id == ^farm_id and c.assigned_paddock_id == ^paddock_id,
      select: c.id
    )
    |> Repo.all()
  end

  defp paddock_centroid(%{"type" => "polygon", "coordinates" => coords}) when is_list(coords) do
    ring =
      coords
      |> Enum.filter(fn
        [lng, lat] when is_number(lng) and is_number(lat) -> true
        _ -> false
      end)

    case ring do
      [] ->
        {0.0, 0.0}

      points ->
        {sum_lat, sum_lng} =
          Enum.reduce(points, {0.0, 0.0}, fn [lng, lat], {a, b} -> {a + lat, b + lng} end)

        count = length(points)
        {sum_lat / count, sum_lng / count}
    end
  end

  defp paddock_centroid(%{"center_lat" => lat, "center_lng" => lng}) when is_number(lat) and is_number(lng),
    do: {lat, lng}

  defp paddock_centroid(_), do: {0.0, 0.0}

  defp parse_id(id) when is_integer(id), do: id
  defp parse_id(id) when is_binary(id), do: String.to_integer(id)

  defp compute_centroid(cows) do
    with_coords =
      Enum.filter(cows, fn {_id, lat, lng} -> is_number(lat) and is_number(lng) end)

    case with_coords do
      [] ->
        {0.0, 0.0}

      list ->
        count = length(list)

        {sum_lat, sum_lng} =
          Enum.reduce(list, {0.0, 0.0}, fn {_id, lat, lng}, {a, b} -> {a + lat, b + lng} end)

        {sum_lat / count, sum_lng / count}
    end
  end

  defp serialize_ndvi(nil), do: nil

  defp serialize_ndvi(%{ndvi_score: score, captured_at: at, is_stale: stale}) do
    %{
      score: score,
      captured_at: at,
      is_stale: stale,
      health: ndvi_health_label(score, stale)
    }
  end

  defp ndvi_health_label(_score, true), do: "stale"
  defp ndvi_health_label(score, _) when score >= 0.6, do: "healthy"
  defp ndvi_health_label(score, _) when score >= 0.4, do: "moderate"
  defp ndvi_health_label(score, _) when score >= 0.2, do: "sparse"
  defp ndvi_health_label(_, _), do: "bare"
end

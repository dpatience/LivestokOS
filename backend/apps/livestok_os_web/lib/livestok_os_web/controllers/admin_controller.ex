defmodule LivestokOsWeb.AdminController do
  use LivestokOsWeb, :controller

  import Ecto.Query

  alias LivestokOs.{CarbonLedger, Gateways, Repo, Telemetry, User}
  alias LivestokOs.Agent.Audit.AgentAction
  alias LivestokOs.Carbon.CarbonLedgerEntry
  alias LivestokOs.Infrastructure.LoraGateway
  alias LivestokOs.Inventory
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Operations.Alert
  alias LivestokOs.Telemetry.{Device, SensorReading}
  alias LivestokOs.Telemetry.StateHistory

  action_fallback LivestokOsWeb.FallbackController

  @doc "GET /api/admin/farms — List all farms (super_admin only)"
  def list_farms(conn, params) do
    with :ok <- require_admin(conn) do
      farms = Inventory.list_farms(Map.put_new(params, "limit", "200"))
      json(conn, %{data: Enum.map(farms, &serialize_farm/1)})
    end
  end

  @doc "GET /api/admin/farms/:farm_id — Single farm with aggregate stats"
  def show_farm(conn, %{"farm_id" => farm_id}) do
    with :ok <- require_admin(conn) do
      farm = Inventory.get_farm!(String.to_integer(farm_id))
      json(conn, %{data: serialize_farm(farm)})
    end
  end

  @doc "GET /api/admin/users — List platform users (super_admin only)"
  def list_users(conn, _params) do
    with :ok <- require_admin(conn) do
      users =
        from(u in User,
          left_join: f in assoc(u, :farm),
          order_by: [asc: u.role, asc: u.email],
          select: %{
            id: u.id,
            email: u.email,
            name: u.name,
            role: u.role,
            farm_id: u.farm_id,
            farm_name: f.name,
            inserted_at: u.inserted_at
          }
        )
        |> Repo.all()

      json(conn, %{data: users})
    end
  end

  @doc "GET /api/admin/users/summary — role and farm assignment counts"
  def users_summary(conn, _params) do
    with :ok <- require_admin(conn) do
      total = Repo.aggregate(User, :count, :id)

      by_role =
        from(u in User, group_by: u.role, select: {u.role, count(u.id)})
        |> Repo.all()
        |> Map.new()

      platform_admins = Map.get(by_role, "super_admin", 0)
      farm_scoped = Map.get(by_role, "farm_owner", 0) + Map.get(by_role, "farm_worker", 0)

      unassigned =
        Repo.aggregate(from(u in User, where: is_nil(u.farm_id) and u.role != "super_admin"), :count, :id)

      farms_with_users =
        Repo.one(
          from(u in User,
            where: not is_nil(u.farm_id),
            select: count(u.farm_id, :distinct)
          )
        ) || 0

      json(conn, %{
        data: %{
          total: total,
          by_role: %{
            super_admin: Map.get(by_role, "super_admin", 0),
            farm_owner: Map.get(by_role, "farm_owner", 0),
            farm_worker: Map.get(by_role, "farm_worker", 0)
          },
          platform_admins: platform_admins,
          farm_scoped: farm_scoped,
          unassigned_farm_users: unassigned,
          farms_with_users: farms_with_users
        }
      })
    end
  end

  @doc "GET /api/admin/agent_actions — Recent Livestock AI tool audit trail"
  def list_agent_actions(conn, params) do
    with :ok <- require_admin(conn) do
      limit =
        case Integer.parse(to_string(params["limit"] || "100")) do
          {n, _} when n > 0 and n <= 500 -> n
          _ -> 100
        end

      actions =
        from(a in AgentAction,
          order_by: [desc: a.inserted_at, desc: a.id],
          limit: ^limit
        )
        |> Repo.all()
        |> Enum.map(fn a ->
          %{
            id: a.id,
            conversation_id: a.conversation_id,
            farm_id: a.farm_id,
            user_id: a.user_id,
            tool_name: a.tool_name,
            tier: a.tier,
            status: a.status,
            arguments: a.arguments,
            result: a.result,
            inserted_at: a.inserted_at
          }
        end)

      json(conn, %{data: actions})
    end
  end

  @doc "DELETE /api/admin/cows/:cow_id/history — Reset cow historical data"
  def reset_cow_history(conn, %{"cow_id" => cow_id}) do
    with :ok <- require_admin(conn) do
      cow_id = String.to_integer(cow_id)
      {deleted, _} = StateHistory.clear_cow_history(cow_id)
      json(conn, %{data: %{deleted_records: deleted}})
    end
  end

  @doc "DELETE /api/admin/farms/:farm_id/telemetry — Reset farm telemetry"
  def reset_farm_telemetry(conn, %{"farm_id" => farm_id}) do
    with :ok <- require_admin(conn) do
      farm_id = String.to_integer(farm_id)
      {cow_deleted, _} = StateHistory.clear_farm_history(farm_id)

      import Ecto.Query

      {readings_deleted, _} =
        from(r in LivestokOs.Telemetry.SensorReading, where: r.farm_id == ^farm_id)
        |> LivestokOs.Repo.delete_all()

      {satellite_deleted, _} =
        from(r in LivestokOs.Satellite.SatelliteRecord, where: r.farm_id == ^farm_id)
        |> LivestokOs.Repo.delete_all()

      json(conn, %{
        data: %{
          state_logs_deleted: cow_deleted,
          sensor_readings_deleted: readings_deleted,
          satellite_records_deleted: satellite_deleted
        }
      })
    end
  end

  @doc "GET /api/admin/gateways — list LoRaWAN gateways (token hashes never exposed)"
  def list_gateways(conn, _params) do
    with :ok <- require_admin(conn) do
      gateways = Repo.all(from(g in LoraGateway, order_by: [asc: g.gateway_eui]))
      json(conn, %{data: Enum.map(gateways, &serialize_gateway/1)})
    end
  end

  @doc """
  POST /api/admin/gateways — provision a gateway and issue its auth token.
  The plaintext token is returned ONCE here and never again.
  """
  def provision_gateway(conn, params) do
    with :ok <- require_admin(conn) do
      attrs = Map.take(params, ["gateway_eui", "name", "farm_id", "metadata"])

      case Gateways.provision(attrs) do
        {:ok, gateway, token} ->
          conn
          |> put_status(:created)
          |> json(%{
            data: Map.put(serialize_gateway(gateway), :auth_token, token),
            warning: "Store this token now — it cannot be retrieved again."
          })

        {:error, changeset} ->
          {:error, changeset}
      end
    end
  end

  @doc "POST /api/admin/gateways/:id/rotate_token — issue a fresh token (old one stops working)"
  def rotate_gateway_token(conn, %{"id" => id}) do
    with :ok <- require_admin(conn) do
      case Repo.get(LoraGateway, id) do
        nil ->
          {:error, :not_found}

        gateway ->
          {:ok, gateway, token} = Gateways.rotate_token(gateway)

          json(conn, %{
            data: Map.put(serialize_gateway(gateway), :auth_token, token),
            warning: "Store this token now — it cannot be retrieved again."
          })
      end
    end
  end

  defp serialize_gateway(%LoraGateway{} = gateway) do
    %{
      id: gateway.id,
      gateway_eui: gateway.gateway_eui,
      name: gateway.name,
      farm_id: gateway.farm_id,
      status: gateway.status,
      last_seen_at: gateway.last_seen_at,
      token_issued_at: gateway.token_issued_at,
      has_token: not is_nil(gateway.auth_token_hash)
    }
  end

  defp require_admin(conn) do
    user = Guardian.Plug.current_resource(conn)

    if user.role == "super_admin" do
      :ok
    else
      conn
      |> put_status(:forbidden)
      |> json(%{error: "Super admin access required"})
      |> halt()
    end
  end

  defp serialize_farm(farm) do
    device_stats = device_stats_for_farm(farm.id)
    alert_count = unresolved_alert_count(farm.id)

    %{
      id: farm.id,
      name: farm.name,
      grazing_mode: farm.grazing_mode,
      location: farm.location,
      timezone: farm.timezone,
      inserted_at: farm.inserted_at,
      unresolved_alerts: alert_count,
      devices_total: device_stats.total,
      devices_online: device_stats.online,
      cows_total: cow_count(farm.id),
      users_total: user_count(farm.id)
    }
  end

  defp cow_count(farm_id) do
    from(c in Cow, where: c.farm_id == ^farm_id)
    |> Repo.aggregate(:count)
  end

  defp user_count(farm_id) do
    from(u in User, where: u.farm_id == ^farm_id)
    |> Repo.aggregate(:count)
  end

  @online_threshold_hours 24

  def list_devices(conn, params) do
    with :ok <- require_admin(conn) do
      limit = parse_limit(params["limit"], 500)
      devices = Telemetry.list_devices(%{"limit" => limit})
      json(conn, %{data: Enum.map(devices, &serialize_admin_device/1)})
    end
  end

  @doc "GET /api/admin/devices/summary — fleet counts and problem devices only"
  def devices_summary(conn, params) do
    with :ok <- require_admin(conn) do
      farm_id =
        case params["farm_id"] do
          nil -> nil
          id -> String.to_integer(id)
        end

      json(conn, %{data: LivestokOsWeb.Admin.Analytics.device_fleet_summary(farm_id)})
    end
  end

  @doc "GET /api/admin/ndvi/summary — paddock NDVI aggregates for a farm + time window"
  def ndvi_summary(conn, params) do
    with :ok <- require_admin(conn),
         {:ok, farm_id} <- parse_farm_id_param(params["farm_id"]) do
      {from, to} = LivestokOsWeb.Admin.Analytics.parse_window(params)
      json(conn, %{data: LivestokOsWeb.Admin.Analytics.ndvi_paddock_summary(farm_id, from, to)})
    else
      {:error, :farm_id_required} ->
        conn |> put_status(:bad_request) |> json(%{error: "farm_id is required"})

      {:error, :invalid_farm_id} ->
        conn |> put_status(:bad_request) |> json(%{error: "Invalid farm_id"})
    end
  end

  defp parse_farm_id_param(nil), do: {:error, :farm_id_required}

  defp parse_farm_id_param(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, _} -> {:ok, n}
      :error -> {:error, :invalid_farm_id}
    end
  end

  defp parse_farm_id_param(id) when is_integer(id), do: {:ok, id}
  defp parse_farm_id_param(_), do: {:error, :invalid_farm_id}

  def ledger(conn, %{"farm_id" => farm_id}) do
    with :ok <- require_admin(conn) do
      farm_id = String.to_integer(farm_id)

      chain_status =
        case CarbonLedger.verify_chain(farm_id) do
          {:ok, :chain_valid} -> "valid"
          {:ok, :empty_chain} -> "empty"
          {:error, :chain_broken, _entry} -> "broken"
        end

      entries =
        from(e in CarbonLedgerEntry,
          where: e.farm_id == ^farm_id,
          order_by: [asc: e.inserted_at, asc: e.id]
        )
        |> Repo.all()
        |> Enum.map(&serialize_ledger_entry/1)

      json(conn, %{data: %{chain_status: chain_status, entries: entries}})
    end
  end

  defp device_stats_for_farm(farm_id) do
    devices = from(d in Device, where: d.farm_id == ^farm_id) |> Repo.all()
    online_cutoff = DateTime.utc_now() |> DateTime.add(-@online_threshold_hours * 3600, :second)

    online =
      Enum.count(devices, fn d ->
        d.last_seen_at && DateTime.compare(d.last_seen_at, online_cutoff) != :lt
      end)

    %{total: length(devices), online: online}
  end

  defp unresolved_alert_count(farm_id) do
    from(a in Alert, where: a.farm_id == ^farm_id and a.is_resolved == false)
    |> Repo.aggregate(:count)
  end

  defp serialize_admin_device(device) do
    battery = latest_battery_for_device(device.id)

    %{
      id: device.id,
      serial: device.serial,
      hardware_type: device.hardware_type,
      status: device.status,
      last_seen_at: device.last_seen_at,
      farm_id: device.farm_id,
      farm_name: device.farm && device.farm.name,
      battery_level: battery,
      paired: not is_nil(device.cow),
      cow: cow_summary(device.cow)
    }
  end

  defp latest_battery_for_device(device_id) do
    from(r in SensorReading,
      where: r.device_id == ^device_id and not is_nil(r.battery_level),
      order_by: [desc: r.timestamp],
      limit: 1,
      select: r.battery_level
    )
    |> Repo.one()
  end

  defp serialize_ledger_entry(entry) do
    %{
      id: entry.id,
      record_type: entry.record_type,
      record_id: entry.record_id,
      content_hash: entry.content_hash,
      previous_hash: entry.previous_hash,
      chain_hash: entry.chain_hash,
      inserted_at: entry.inserted_at
    }
  end

  defp cow_summary(nil), do: nil

  defp cow_summary(cow) do
    %{id: cow.id, tag_id: cow.tag_id, name: cow.name}
  end

  defp parse_limit(nil, default), do: default

  defp parse_limit(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {n, _} when n > 0 -> min(n, 500)
      _ -> default
    end
  end

  defp parse_limit(value, _default) when is_integer(value) and value > 0, do: min(value, 500)
  defp parse_limit(_value, default), do: default
end

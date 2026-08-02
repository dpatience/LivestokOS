defmodule LivestokOsWeb.DeviceController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Fleet
  alias LivestokOs.Telemetry
  alias LivestokOs.Telemetry.Device

  action_fallback LivestokOsWeb.FallbackController

  def index(conn, params) do
    # Farm scoping: non-admin users only ever see their own fleet.
    params =
      case conn.assigns[:current_farm_id] do
        nil -> params
        farm_id -> Map.put(params, "farm_id", farm_id)
      end

    devices = Telemetry.list_devices(params)
    render(conn, :index, devices: devices)
  end

  def create(conn, %{"device" => device_params}) do
    device_params =
      case conn.assigns[:current_farm_id] do
        nil -> device_params
        farm_id -> Map.put(device_params, "farm_id", farm_id)
      end

    with {:ok, %Device{} = device} <- Telemetry.create_device(device_params) do
      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/devices/#{device}")
      |> render(:show, device: device)
    end
  end

  def show(conn, %{"id" => id}) do
    device = Telemetry.get_device!(id)
    render(conn, :show, device: device)
  end

  def update(conn, %{"id" => id, "device" => device_params}) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{} = device} <- Telemetry.update_device(device, device_params) do
      render(conn, :show, device: device)
    end
  end

  def delete(conn, %{"id" => id}) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{}} <- Telemetry.delete_device(device) do
      send_resp(conn, :no_content, "")
    end
  end

  # ── Lifecycle (Phase 1: chip integration) ─────────────────────────────

  @doc "POST /api/devices/:id/bind — attach a chip to an animal"
  def bind(conn, %{"id" => id, "cow_id" => cow_id}) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{} = device} <- Fleet.bind_device(device, cow_id) do
      render(conn, :show, device: device)
    end
  end

  @doc "POST /api/devices/:id/unbind — detach a chip from its animal"
  def unbind(conn, %{"id" => id} = params) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{} = device} <- Fleet.unbind_device(device, params["reason"]) do
      render(conn, :show, device: device)
    end
  end

  @doc """
  POST /api/devices/:id/retire — soft-delete a chip (sold animal, dead
  hardware). The device stops ingesting but its history is preserved.
  """
  def retire(conn, %{"id" => id} = params) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{} = device} <- Fleet.retire_device(device, params["reason"]) do
      render(conn, :show, device: device)
    end
  end

  @doc "POST /api/devices/:id/reactivate — undo a retirement"
  def reactivate(conn, %{"id" => id}) do
    device = Telemetry.get_device!(id)

    with {:ok, %Device{} = device} <- Fleet.reactivate_device(device) do
      render(conn, :show, device: device)
    end
  end

  @doc "GET /api/devices/:id/events — lifecycle audit trail"
  def events(conn, %{"id" => id}) do
    device = Telemetry.get_device!(id)
    events = Fleet.list_device_events(device.id)
    render(conn, :events, events: events)
  end
end

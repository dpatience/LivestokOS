defmodule LivestokOsWeb.ScanController do
  @moduledoc """
  Chip scan ingest for RFID/NFC/QR readers.

  `POST /api/scans` — record a scan (PWA NFC tap, parlor race reader,
  walk-through gate). The tag is resolved against the farm's chip registry;
  unknown tags are recorded with `cow: null` so provisioning gaps surface.

  `GET /api/scans` — recent scans for the farm (`cow_id`, `page`, `page_size`
  filters).
  """
  use LivestokOsWeb, :controller

  alias LivestokOs.Scans

  action_fallback LivestokOsWeb.FallbackController

  def create(conn, %{"scan" => scan_params}) do
    farm_id = conn.assigns[:current_farm_id]

    with {:ok, scan} <- Scans.record_scan(farm_id, scan_params) do
      conn
      |> put_status(:created)
      |> render(:show, scan: scan)
    end
  end

  def create(conn, scan_params) when is_map(scan_params) do
    create(conn, %{"scan" => scan_params})
  end

  def index(conn, params) do
    farm_id = conn.assigns[:current_farm_id]
    scans = Scans.list_scans(farm_id, params)
    render(conn, :index, scans: scans)
  end
end

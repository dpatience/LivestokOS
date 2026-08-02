defmodule LivestokOs.Repo.Migrations.Phase1DeviceIntegration do
  @moduledoc """
  Phase 1 — chip & device integration layer.

  - Device lifecycle fields (codec, ISO 11784/11785 RFID tag, retirement)
  - `device_events` audit trail (provisioned/bound/unbound/retired/…)
  - `scan_events` for RFID/NFC/QR reader scans
  - Downlink delivery lifecycle on deterrent commands
  - Idempotent ingest: unique (device_id, timestamp) on sensor_readings
  """
  use Ecto.Migration

  def change do
    alter table(:devices) do
      add :codec, :string, null: false, default: "json"
      add :iso_tag, :string
      add :retired_at, :utc_datetime
      add :retirement_reason, :string
    end

    create unique_index(:devices, [:farm_id, :iso_tag],
             where: "iso_tag IS NOT NULL",
             name: :devices_farm_iso_tag_index
           )

    create table(:device_events) do
      add :device_id, references(:devices, on_delete: :delete_all), null: false
      add :farm_id, references(:farms, on_delete: :nilify_all)
      add :event, :string, null: false
      add :reason, :string
      add :metadata, :map, default: %{}
      add :occurred_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:device_events, [:device_id, :occurred_at])

    create table(:scan_events) do
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :tag_value, :string, null: false
      add :tag_type, :string, null: false, default: "nfc"
      add :cow_id, references(:cows, on_delete: :nilify_all)
      add :device_id, references(:devices, on_delete: :nilify_all)
      add :reader_id, :string
      add :purpose, :string
      add :scanned_at, :utc_datetime, null: false
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    create index(:scan_events, [:farm_id, :scanned_at])
    create index(:scan_events, [:cow_id])

    alter table(:deterrent_commands) do
      add :delivery_status, :string, null: false, default: "queued"
      add :sent_at, :utc_datetime
      add :expires_at, :utc_datetime
    end

    create index(:deterrent_commands, [:delivery_status])

    # Remove any historical duplicates before enforcing idempotency.
    execute(
      """
      DELETE FROM sensor_readings a USING sensor_readings b
      WHERE a.id > b.id
        AND a.device_id = b.device_id
        AND a.timestamp = b.timestamp
        AND a.device_id IS NOT NULL
      """,
      ""
    )

    create unique_index(:sensor_readings, [:device_id, :timestamp],
             where: "device_id IS NOT NULL",
             name: :sensor_readings_device_timestamp_index
           )
  end
end

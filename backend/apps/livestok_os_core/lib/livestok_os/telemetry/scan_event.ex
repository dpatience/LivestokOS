defmodule LivestokOs.Telemetry.ScanEvent do
  @moduledoc """
  A chip scan captured by a reader: handheld/PWA NFC tap, fixed RFID reader in
  a milking parlor race or walk-through gate, or a QR scan.

  `tag_value` is the raw identifier read from the chip; `tag_type` records the
  identifier scheme so the same animal can carry several chip technologies:

  - `nfc` — NFC UID from the PWA / handheld reader
  - `rfid_iso` — ISO 11784/11785 livestock RFID (15-digit country+id)
  - `dev_eui` — LoRaWAN device EUI (collar serial)
  - `qr` — printed QR code value
  - `ear_tag` — visual ear-tag number entered or scanned
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.{Cow, Farm}
  alias LivestokOs.Telemetry.Device

  @tag_types ~w(nfc rfid_iso dev_eui qr ear_tag)

  schema "scan_events" do
    field :tag_value, :string
    field :tag_type, :string, default: "nfc"
    field :reader_id, :string
    field :purpose, :string
    field :scanned_at, :utc_datetime
    field :metadata, :map, default: %{}

    belongs_to :farm, Farm
    belongs_to :cow, Cow
    belongs_to :device, Device

    timestamps(type: :utc_datetime)
  end

  def tag_types, do: @tag_types

  @doc false
  def changeset(scan_event, attrs) do
    scan_event
    |> cast(attrs, [
      :farm_id,
      :tag_value,
      :tag_type,
      :cow_id,
      :device_id,
      :reader_id,
      :purpose,
      :scanned_at,
      :metadata
    ])
    |> validate_required([:farm_id, :tag_value, :tag_type, :scanned_at])
    |> validate_inclusion(:tag_type, @tag_types)
    |> assoc_constraint(:farm)
  end
end

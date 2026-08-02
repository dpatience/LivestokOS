defmodule LivestokOs.Telemetry.Device do
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Telemetry.SensorReading

  schema "devices" do
    field :serial, :string
    field :hardware_type, :string
    field :firmware_version, :string
    field :status, :string, default: "online"
    field :last_seen_at, :utc_datetime
    field :metadata, :map, default: %{}

    # Payload codec used to decode this device's raw LoRaWAN frames.
    # One of: "json", "gps_collar_v1", "rumen_bolus_v1", "cayenne_lpp".
    field :codec, :string, default: "json"
    # ISO 11784/11785 livestock RFID identifier (when the animal also carries
    # a passive RFID chip readable by parlor/walk-through readers).
    field :iso_tag, :string
    field :retired_at, :utc_datetime
    field :retirement_reason, :string

    belongs_to :cow, Cow
    belongs_to :farm, Farm

    has_many :sensor_readings, SensorReading

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(device, attrs) do
    device
    |> cast(attrs, [
      :serial,
      :hardware_type,
      :firmware_version,
      :status,
      :last_seen_at,
      :metadata,
      :codec,
      :iso_tag,
      :retired_at,
      :retirement_reason,
      :cow_id,
      :farm_id
    ])
    |> validate_required([:serial, :hardware_type])
    |> unique_constraint(:serial)
    |> unique_constraint(:iso_tag, name: :devices_farm_iso_tag_index)
    |> assoc_constraint(:cow)
    |> assoc_constraint(:farm)
  end

  @doc "True when the device has been retired (sold animal, dead hardware…)."
  def retired?(%__MODULE__{status: "retired"}), do: true
  def retired?(%__MODULE__{}), do: false
end

defmodule LivestokOs.Infrastructure.DeterrentCommand do
  @moduledoc """
  Represents a firmware command issued to a smart collar when a cow leaves
  its assigned paddock.

  ## Delivery paths

  1. **LoRaWAN downlink (preferred)** — when a ChirpStack network server is
     configured, `LivestokOs.LoRaWAN.DownlinkDispatcher` pushes queued
     commands to the collar's downlink queue (`delivery_status`:
     `queued → sent → acknowledged/expired`).
  2. **Polling fallback** — collar firmware without downlink support polls:

         GET /api/farms/:farm_id/cows/:cow_id/pending_deterrent_commands

     and acknowledges receipt via:

         POST /api/farms/:farm_id/cows/:cow_id/deterrent_commands/:id/acknowledge
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.{Cow, Farm}
  alias LivestokOs.Infrastructure.Geofence

  @delivery_statuses ~w(queued sent acknowledged expired)

  schema "deterrent_commands" do
    field :command_type, :string
    field :issued_at, :utc_datetime
    field :acknowledged_at, :utc_datetime
    field :payload, :map, default: %{}
    field :delivery_status, :string, default: "queued"
    field :sent_at, :utc_datetime
    field :expires_at, :utc_datetime

    belongs_to :cow, Cow
    belongs_to :farm, Farm
    belongs_to :geofence, Geofence

    timestamps(type: :utc_datetime)
  end

  def delivery_statuses, do: @delivery_statuses

  @doc false
  def changeset(command, attrs) do
    command
    |> cast(attrs, [
      :cow_id,
      :farm_id,
      :geofence_id,
      :command_type,
      :issued_at,
      :acknowledged_at,
      :payload,
      :delivery_status,
      :sent_at,
      :expires_at
    ])
    |> validate_required([:cow_id, :farm_id, :command_type, :issued_at])
    |> validate_inclusion(:delivery_status, @delivery_statuses)
    |> assoc_constraint(:cow)
    |> assoc_constraint(:farm)
  end

  @doc "Returns true if this command has been acknowledged by the firmware."
  def acknowledged?(%__MODULE__{acknowledged_at: nil}), do: false
  def acknowledged?(%__MODULE__{}), do: true
end

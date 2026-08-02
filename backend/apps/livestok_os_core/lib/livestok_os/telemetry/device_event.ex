defmodule LivestokOs.Telemetry.DeviceEvent do
  @moduledoc """
  Audit trail entry for the device lifecycle: provisioned, bound to an animal,
  unbound, retired, reactivated, marked offline/online by fleet monitoring.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Telemetry.Device

  @events ~w(provisioned bound unbound retired reactivated offline online)

  schema "device_events" do
    field :event, :string
    field :reason, :string
    field :metadata, :map, default: %{}
    field :occurred_at, :utc_datetime

    belongs_to :device, Device
    belongs_to :farm, Farm

    timestamps(type: :utc_datetime)
  end

  def events, do: @events

  @doc false
  def changeset(device_event, attrs) do
    device_event
    |> cast(attrs, [:device_id, :farm_id, :event, :reason, :metadata, :occurred_at])
    |> validate_required([:device_id, :event, :occurred_at])
    |> validate_inclusion(:event, @events)
    |> assoc_constraint(:device)
  end
end

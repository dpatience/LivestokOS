defmodule LivestokOs.Agent.Tools.Serialize do
  @moduledoc """
  Turns domain structs into plain JSON-safe maps for LLM tool results and
  the agent_actions audit trail.
  """

  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Operations.Alert
  alias LivestokOs.Telemetry.Device

  def cow(%Cow{} = cow) do
    %{
      id: cow.id,
      tag_id: cow.tag_id,
      name: cow.name,
      breed: cow.breed,
      sex: cow.sex,
      birth_date: iso(cow.birth_date),
      status: cow.status,
      health_score: cow.health_score,
      current_state: cow.current_state
    }
  end

  def device(%Device{} = device) do
    %{
      id: device.id,
      serial: device.serial,
      hardware_type: device.hardware_type,
      status: device.status,
      codec: device.codec,
      iso_tag: device.iso_tag,
      cow_id: device.cow_id,
      last_seen_at: iso(device.last_seen_at),
      retired_at: iso(device.retired_at),
      retirement_reason: device.retirement_reason
    }
  end

  def alert(%Alert{} = alert) do
    %{
      id: alert.id,
      type: alert.type,
      message: alert.message,
      severity: alert.severity,
      severity_score: alert.severity_score,
      cow_id: alert.cow_id,
      is_resolved: alert.is_resolved,
      inserted_at: iso(alert.inserted_at)
    }
  end

  def fact(fact) do
    %{
      id: fact.id,
      content: fact.content,
      source: fact.source,
      recorded_at: iso(fact.inserted_at)
    }
  end

  def iso(nil), do: nil
  def iso(%Date{} = d), do: Date.to_iso8601(d)
  def iso(%DateTime{} = dt), do: DateTime.to_iso8601(dt)
  def iso(%NaiveDateTime{} = ndt), do: NaiveDateTime.to_iso8601(ndt)
  def iso(other), do: other
end

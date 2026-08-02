defmodule LivestokOs.Agent.Tools.Read do
  @moduledoc """
  Read-only tools: everything the agent can *look at*. These run without
  confirmation and give the LLM its situational awareness of the farm.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.{Diary, FarmClock, Inventory, Operations, Paddocks, Repo, Reproduction, Scans}
  alias LivestokOs.Agent.{Memory, ProductDocs, Resolve, Tool}
  alias LivestokOs.Agent.Tools.Serialize
  alias LivestokOs.DigitalTwin.CowProcess
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Telemetry.Device

  def tools do
    [
      %Tool{
        name: "get_farm_overview",
        description:
          "High-level snapshot of the farm: herd size, device fleet, unresolved alerts, and paddock/NDVI overview. Use this first when you need general context.",
        tier: :read,
        parameters: %{type: "object", properties: %{}, required: []},
        handler: &farm_overview/2
      },
      %Tool{
        name: "find_animal",
        description:
          "Resolve an animal by ear-tag number, name, chip/collar identifier, or database id. Returns the animal plus its bound devices, or a candidate list when the identifier is ambiguous.",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{
              type: "string",
              description: "Ear tag (e.g. '302'), name (e.g. 'Bella'), chip serial, or id"
            }
          },
          required: ["identifier"]
        },
        handler: &find_animal/2
      },
      %Tool{
        name: "get_animal_details",
        description:
          "Full detail for one animal: profile, live digital-twin state (behavior, position, battery), unresolved alerts, and bound devices.",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Ear tag, name, chip serial, or id"}
          },
          required: ["identifier"]
        },
        handler: &animal_details/2
      },
      %Tool{
        name: "list_animals",
        description:
          "List the herd, optionally filtered by status (active, sold, deceased, transferred).",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            status: %{type: "string", description: "Optional status filter"}
          },
          required: []
        },
        handler: &list_animals/2
      },
      %Tool{
        name: "list_devices",
        description:
          "List IoT devices (collars, boluses, ear tags, gateways) on the farm, optionally filtered by status (active, offline, retired).",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            status: %{type: "string", description: "Optional status filter"}
          },
          required: []
        },
        handler: &list_devices/2
      },
      %Tool{
        name: "list_alerts",
        description: "Unresolved alerts for the farm ordered by severity (most urgent first).",
        tier: :read,
        parameters: %{type: "object", properties: %{}, required: []},
        handler: &list_alerts/2
      },
      %Tool{
        name: "get_paddock_overview",
        description:
          "Paddocks with NDVI (pasture health), occupancy, and rest days — the data needed for rotation decisions.",
        tier: :read,
        parameters: %{type: "object", properties: %{}, required: []},
        handler: &paddock_overview/2
      },
      %Tool{
        name: "list_diary_entries",
        description:
          "Farmer field diary notes (handling, health, feed, reproduction, fence, general). Use for recent observations logged in the paddock.",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{
              type: "string",
              description: "Optional cow ear tag, name, or id to filter notes for one animal"
            },
            limit: %{type: "integer", description: "Max entries (default 20)"}
          },
          required: []
        },
        handler: &list_diary_entries/2
      },
      %Tool{
        name: "list_reproduction_status",
        description:
          "Active gestations and upcoming dry-off schedules for the farm's breeding program.",
        tier: :read,
        parameters: %{type: "object", properties: %{}, required: []},
        handler: &reproduction_status/2
      },
      %Tool{
        name: "list_recent_scans",
        description: "Recent RFID/NFC chip scan events (who scanned what, where, when).",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            limit: %{type: "integer", description: "Max events to return (default 20)"}
          },
          required: []
        },
        handler: &recent_scans/2
      },
      %Tool{
        name: "recall_farm_facts",
        description:
          "Search the farm's long-term memory for facts previously recorded about this farm (sold animals, equipment quirks, farmer preferences, past decisions).",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            query: %{type: "string", description: "What to look for; omit for most recent facts"}
          },
          required: []
        },
        handler: &recall_facts/2
      },
      %Tool{
        name: "search_product_help",
        description:
          "Search farmer-facing how-to documentation for using the LivestokOS app (pair devices, assign paddocks, alerts, herd, consult, Livestock AI). Use when the farmer asks how to do something in the app.",
        tier: :read,
        parameters: %{
          type: "object",
          properties: %{
            query: %{
              type: "string",
              description: "What the farmer wants to learn (e.g. 'how to pair a collar')"
            },
            limit: %{type: "integer", description: "Max topics to return (default 3)"}
          },
          required: ["query"]
        },
        handler: &search_product_help/2
      }
    ]
  end

  # ── handlers ──────────────────────────────────────────────────────────

  defp farm_overview(_args, %{farm_id: farm_id}) do
    farm = Inventory.get_farm!(farm_id)

    herd_count = Repo.aggregate(from(c in Cow, where: c.farm_id == ^farm_id), :count)

    device_counts =
      from(d in Device,
        where: d.farm_id == ^farm_id,
        group_by: d.status,
        select: {d.status, count(d.id)}
      )
      |> Repo.all()
      |> Map.new()

    alerts = Operations.list_by_priority(farm_id)

    paddocks =
      farm_id
      |> Paddocks.overview()
      |> Enum.map(&Map.take(&1, [:id, :name, :ndvi, :cow_count, :is_active, :last_rotation_at]))

    {:ok,
     %{
       farm: %{id: farm.id, name: farm.name, grazing_mode: farm.grazing_mode},
       herd_count: herd_count,
       devices_by_status: device_counts,
       unresolved_alert_count: length(alerts),
       top_alerts: alerts |> Enum.take(5) |> Enum.map(&Serialize.alert/1),
       paddocks: paddocks
     }}
  end

  defp find_animal(%{"identifier" => identifier}, %{farm_id: farm_id}) do
    case Resolve.animal(farm_id, identifier) do
      {:ok, cow} ->
        {:ok, %{animal: Serialize.cow(cow), devices: bound_devices(cow.id)}}

      {:ambiguous, candidates} ->
        {:ok,
         %{
           ambiguous: true,
           message: "Several animals match '#{identifier}' — ask the farmer which one they mean.",
           candidates: Enum.map(candidates, &Serialize.cow/1)
         }}

      {:error, :not_found} ->
        {:error, "No animal on this farm matches '#{identifier}'."}
    end
  end

  defp animal_details(%{"identifier" => identifier}, %{farm_id: farm_id} = scope) do
    with {:ok, %{animal: animal} = base} <- find_animal(%{"identifier" => identifier}, scope) do
      if base[:ambiguous] do
        {:ok, base}
      else
        alerts =
          animal.id
          |> Operations.list_alerts_for_cow()
          |> Enum.reject(& &1.is_resolved)
          |> Enum.map(&Serialize.alert/1)

        twin =
          case CowProcess.get_state(animal.id) do
            {:ok, state} ->
              %{
                behavior: state.current_behavior,
                latitude: state.latitude,
                longitude: state.longitude,
                battery_level: state.battery_level,
                health_score: state.health_score,
                last_reading_at: Serialize.iso(state.last_reading_at),
                grazing_minutes: state.grazing_minutes,
                rumination_minutes: state.rumination_minutes
              }

            {:error, :not_running} ->
              nil
          end

        {:ok, Map.merge(base, %{unresolved_alerts: alerts, live_state: twin, farm_id: farm_id})}
      end
    end
  end

  defp list_animals(args, %{farm_id: farm_id}) do
    query = from(c in Cow, where: c.farm_id == ^farm_id, order_by: [asc: c.name])

    query =
      case args["status"] do
        status when is_binary(status) and status != "" -> where(query, [c], c.status == ^status)
        _ -> query
      end

    animals = query |> Repo.all() |> Enum.map(&Serialize.cow/1)
    {:ok, %{count: length(animals), animals: animals}}
  end

  defp list_devices(args, %{farm_id: farm_id}) do
    query = from(d in Device, where: d.farm_id == ^farm_id, order_by: [asc: d.serial])

    query =
      case args["status"] do
        status when is_binary(status) and status != "" -> where(query, [d], d.status == ^status)
        _ -> query
      end

    devices = query |> Repo.all() |> Enum.map(&Serialize.device/1)
    {:ok, %{count: length(devices), devices: devices}}
  end

  defp list_alerts(_args, %{farm_id: farm_id}) do
    alerts = farm_id |> Operations.list_by_priority() |> Enum.map(&Serialize.alert/1)
    {:ok, %{count: length(alerts), alerts: alerts}}
  end

  defp paddock_overview(_args, %{farm_id: farm_id}) do
    paddocks =
      farm_id
      |> Paddocks.overview()
      # geometry is large GeoJSON — noise for the LLM, so drop it
      |> Enum.map(&Map.drop(&1, [:geometry]))

    {:ok, %{paddocks: paddocks}}
  end

  defp list_diary_entries(args, %{farm_id: farm_id}) do
    limit = args["limit"] || 20
    cow_id = resolve_cow_id(farm_id, args["identifier"])

    entries =
      farm_id
      |> Diary.list_entries(cow_id: cow_id, limit: limit)
      |> Enum.map(fn e ->
        %{
          id: e.id,
          cow_id: e.cow_id,
          cow_tag: e.cow && e.cow.tag_id,
          category: e.category,
          note: e.note,
          recorded_at: Serialize.iso(e.recorded_at)
        }
      end)

    {:ok, %{count: length(entries), entries: entries}}
  end

  defp resolve_cow_id(_farm_id, nil), do: nil
  defp resolve_cow_id(_farm_id, ""), do: nil

  defp resolve_cow_id(farm_id, identifier) do
    case Resolve.animal(farm_id, identifier) do
      {:ok, cow} -> cow.id
      _ -> nil
    end
  end

  defp reproduction_status(_args, %{farm_id: farm_id}) do
    farm = Inventory.get_farm!(farm_id)
    today = FarmClock.today(farm)
    clock = Map.take(FarmClock.context(farm), [:date, :time, :timezone, :iso])

    gestations =
      farm_id
      |> Reproduction.list_active_gestations()
      |> Enum.map(fn g ->
        days = Date.diff(g.expected_calving_date, today)

        %{
          id: g.id,
          cow_id: g.cow_id,
          cow_tag: g.cow && g.cow.tag_id,
          cow_name: g.cow && g.cow.name,
          expected_calving_date: Serialize.iso(g.expected_calving_date),
          status: to_string(g.status),
          days_until_calving: days,
          due_within_30_days: days >= 0 and days <= 30,
          overdue: days < 0
        }
      end)

    dry_offs =
      farm_id
      |> Reproduction.list_dry_off_schedules()
      |> Enum.map(fn d ->
        days = Date.diff(d.scheduled_dry_off_date, today)

        %{
          id: d.id,
          cow_id: d.cow_id,
          scheduled_dry_off_date: Serialize.iso(d.scheduled_dry_off_date),
          status: to_string(d.status),
          days_until_dry_off: days
        }
      end)

    due_soon = Enum.filter(gestations, & &1.due_within_30_days)

    {:ok,
     %{
       farm_clock: clock,
       active_gestations: gestations,
       due_within_30_days: due_soon,
       dry_off_schedules: dry_offs
     }}
  end

  defp recent_scans(args, %{farm_id: farm_id}) do
    limit = args["limit"] || 20

    scans =
      farm_id
      |> Scans.list_scans(%{"page_size" => limit})
      |> Enum.map(fn s ->
        %{
          id: s.id,
          tag_value: s.tag_value,
          tag_type: s.tag_type,
          cow_id: s.cow_id,
          device_id: s.device_id,
          scanned_at: Serialize.iso(s.scanned_at),
          reader_id: s.reader_id,
          purpose: s.purpose
        }
      end)

    {:ok, %{scans: scans}}
  end

  defp recall_facts(args, %{farm_id: farm_id}) do
    facts = farm_id |> Memory.recall(args["query"]) |> Enum.map(&Serialize.fact/1)
    {:ok, %{facts: facts}}
  end

  defp search_product_help(args, _scope) do
    query = args["query"] || ""
    limit = args["limit"] || 3
    results = ProductDocs.search(query, limit)
    {:ok, %{query: query, count: length(results), topics: results}}
  end

  defp bound_devices(cow_id) do
    from(d in Device, where: d.cow_id == ^cow_id)
    |> Repo.all()
    |> Enum.map(&Serialize.device/1)
  end
end

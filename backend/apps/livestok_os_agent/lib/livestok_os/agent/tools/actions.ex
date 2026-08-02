defmodule LivestokOs.Agent.Tools.Actions do
  @moduledoc """
  Action tools: state-changing capabilities of the Livestock AI worker.

  Design rules:
  - Every action is a thin wrapper over the same context functions the REST
    controllers call — the agent has no privileged code path.
  - Everything is farm-scoped through the caller's JWT scope.
  - "Deletes" are soft (status changes / retire with undo); the agent can
    never hard-delete farm history.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.{Diary, Inventory, Operations, Paddocks, Reproduction, Repo}
  alias LivestokOs.Agent.{Memory, Resolve, Tool}
  alias LivestokOs.Agent.Tools.Serialize
  alias LivestokOs.Fleet
  alias LivestokOs.Infrastructure.DeterrentCommands
  alias LivestokOs.Telemetry.Device

  def tools do
    [
      %Tool{
        name: "register_animal",
        description: "Register a new animal into the herd.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            tag_id: %{type: "string", description: "Ear-tag number, must be unique on the farm"},
            name: %{type: "string"},
            breed: %{type: "string"},
            sex: %{type: "string", enum: ["female", "male", "unknown"]},
            birth_date: %{type: "string", description: "ISO date, e.g. 2024-03-01"}
          },
          required: ["tag_id", "name"]
        },
        handler: &register_animal/2
      },
      %Tool{
        name: "update_animal",
        description: "Update an animal's profile (name, breed, sex, birth_date, status).",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Ear tag, name, chip serial, or id"},
            name: %{type: "string"},
            breed: %{type: "string"},
            sex: %{type: "string", enum: ["female", "male", "unknown"]},
            birth_date: %{type: "string"},
            status: %{type: "string"}
          },
          required: ["identifier"]
        },
        handler: &update_animal/2
      },
      %Tool{
        name: "mark_animal_departed",
        description:
          "Mark an animal as no longer on the farm (sold, deceased, or transferred). Unbinds its devices so they can be reused. Use this instead of deleting — history is preserved.",
        tier: :destructive,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Ear tag, name, chip serial, or id"},
            reason: %{type: "string", enum: ["sold", "deceased", "transferred"]},
            note: %{type: "string", description: "Optional context, e.g. buyer or cause"}
          },
          required: ["identifier", "reason"]
        },
        handler: &mark_animal_departed/2
      },
      %Tool{
        name: "bind_device",
        description: "Attach a device (collar, bolus, ear tag) to an animal.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            device_identifier: %{type: "string", description: "Device serial, ISO tag, or id"},
            animal_identifier: %{type: "string", description: "Ear tag, name, or id"}
          },
          required: ["device_identifier", "animal_identifier"]
        },
        handler: &bind_device/2
      },
      %Tool{
        name: "unbind_device",
        description: "Detach a device from its animal (device stays available for rebinding).",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            device_identifier: %{
              type: "string",
              description: "Device serial, ISO tag, id — or the animal it is bound to"
            },
            reason: %{type: "string"}
          },
          required: ["device_identifier"]
        },
        handler: &unbind_device/2
      },
      %Tool{
        name: "retire_device",
        description:
          "Retire a device from service (broken, lost, or the animal wearing it left the farm). Soft-delete: it can be reactivated later. Accepts the animal identifier too — 'the collar on cow 302' resolves automatically.",
        tier: :destructive,
        parameters: %{
          type: "object",
          properties: %{
            device_identifier: %{
              type: "string",
              description: "Device serial, ISO tag, id — or the animal wearing it"
            },
            reason: %{type: "string", description: "Why it is being retired"}
          },
          required: ["device_identifier", "reason"]
        },
        handler: &retire_device/2
      },
      %Tool{
        name: "reactivate_device",
        description: "Bring a retired device back into service.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            device_identifier: %{type: "string", description: "Device serial, ISO tag, or id"}
          },
          required: ["device_identifier"]
        },
        handler: &reactivate_device/2
      },
      %Tool{
        name: "create_alert",
        description: "Raise an alert for the farm team (optionally tied to one animal).",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            message: %{type: "string"},
            severity: %{type: "string", enum: ["info", "warning", "critical"]},
            animal_identifier: %{type: "string", description: "Optional animal this concerns"}
          },
          required: ["message", "severity"]
        },
        handler: &create_alert/2
      },
      %Tool{
        name: "resolve_alert",
        description: "Mark an alert as resolved.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{alert_id: %{type: "integer"}},
          required: ["alert_id"]
        },
        handler: &resolve_alert/2
      },
      %Tool{
        name: "rotate_herd",
        description:
          "Move the herd from one paddock to another (updates the virtual fence). Check get_paddock_overview first to pick the destination.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            from_paddock_id: %{type: "integer"},
            to_paddock_id: %{type: "integer"}
          },
          required: ["from_paddock_id", "to_paddock_id"]
        },
        handler: &rotate_herd/2
      },
      %Tool{
        name: "issue_deterrent_command",
        description:
          "Send a deterrent command (sound or vibration cue) to an animal's collar, e.g. to turn it back from a boundary.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            animal_identifier: %{type: "string"},
            command_type: %{type: "string", enum: ["sound", "vibration"]}
          },
          required: ["animal_identifier", "command_type"]
        },
        handler: &issue_deterrent/2
      },
      %Tool{
        name: "remember_farm_fact",
        description:
          "Record a durable fact in the farm's long-term memory (sold animals, equipment quirks, farmer preferences, decisions made). Use whenever you learn something worth keeping.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            content: %{type: "string", description: "The fact, phrased so it is useful later"}
          },
          required: ["content"]
        },
        handler: &remember_fact/2
      },
      %Tool{
        name: "log_diary_entry",
        description:
          "Log a field diary note (handling, health, feed, reproduction, fence, or general observation). Appears in Consult history and diary list.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            note: %{type: "string", description: "What happened — plain language"},
            category: %{
              type: "string",
              enum: ["handling", "health", "feed", "repro", "fence", "note"]
            },
            identifier: %{
              type: "string",
              description: "Optional cow ear tag, name, or id the note is about"
            }
          },
          required: ["note"]
        },
        handler: &log_diary_entry/2
      },
      %Tool{
        name: "log_breeding",
        description:
          "Record an AI or natural breeding/insemination event for a cow. Outcome starts pending until pregnancy is confirmed.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Cow ear tag, name, or id"},
            insemination_date: %{type: "string", description: "ISO date YYYY-MM-DD"},
            method: %{type: "string", enum: ["ai", "natural"]},
            sire_reference: %{type: "string", description: "Optional bull or semen batch id"}
          },
          required: ["identifier", "insemination_date"]
        },
        handler: &log_breeding/2
      },
      %Tool{
        name: "confirm_pregnancy",
        description:
          "Confirm a pending breeding as pregnant — creates gestation + dry-off schedule (283-day calving projection).",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            breeding_record_id: %{type: "integer", description: "Breeding record id"},
            identifier: %{
              type: "string",
              description: "Alternatively: cow tag/name — confirms most recent pending breeding"
            }
          },
          required: []
        },
        handler: &confirm_pregnancy/2
      },
      %Tool{
        name: "record_calving",
        description:
          "Record a calving event for a dam cow. Closes active gestation and raises a calving alert.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Dam cow ear tag, name, or id"},
            difficulty: %{type: "string", enum: ["easy", "assisted", "veterinary"]},
            birth_weight_kg: %{type: "number"},
            notes: %{type: "string"}
          },
          required: ["identifier"]
        },
        handler: &record_calving/2
      },
      %Tool{
        name: "log_milking",
        description: "Log a manual milking yield (liters) for a cow on a date.",
        tier: :write,
        parameters: %{
          type: "object",
          properties: %{
            identifier: %{type: "string", description: "Cow ear tag, name, or id"},
            milking_date: %{type: "string", description: "ISO date YYYY-MM-DD, default today"},
            yield_liters: %{type: "number", description: "Liters collected"}
          },
          required: ["identifier", "yield_liters"]
        },
        handler: &log_milking/2
      },
      %Tool{
        name: "forget_farm_fact",
        description:
          "Delete a fact from farm memory (use recall_farm_facts to find its id first).",
        tier: :destructive,
        parameters: %{
          type: "object",
          properties: %{fact_id: %{type: "integer"}},
          required: ["fact_id"]
        },
        handler: &forget_fact/2
      }
    ]
  end

  # ── handlers ──────────────────────────────────────────────────────────

  defp register_animal(args, %{farm_id: farm_id}) do
    attrs =
      args
      |> Map.take(["tag_id", "name", "breed", "sex", "birth_date"])
      |> Map.put("farm_id", farm_id)
      |> Map.put_new("breed", "unknown")
      |> Map.put_new("status", "active")

    case Inventory.create_cow(attrs) do
      {:ok, cow} -> {:ok, %{registered: Serialize.cow(cow)}}
      {:error, changeset} -> {:error, changeset_message(changeset)}
    end
  end

  defp update_animal(args, %{farm_id: farm_id}) do
    with {:ok, cow} <- resolve_animal(farm_id, args["identifier"]) do
      updates = Map.take(args, ["name", "breed", "sex", "birth_date", "status"])

      case Inventory.update_cow(cow, updates) do
        {:ok, updated} -> {:ok, %{updated: Serialize.cow(updated)}}
        {:error, changeset} -> {:error, changeset_message(changeset)}
      end
    end
  end

  defp mark_animal_departed(args, %{farm_id: farm_id} = scope) do
    reason = args["reason"]

    with {:ok, cow} <- resolve_animal(farm_id, args["identifier"]),
         {:ok, updated} <- Inventory.update_cow(cow, %{status: reason}) do
      unbound =
        from(d in Device, where: d.cow_id == ^cow.id and d.farm_id == ^farm_id)
        |> Repo.all()
        |> Enum.map(fn device ->
          {:ok, freed} = Fleet.unbind_device(device, "animal #{reason}")
          Serialize.device(freed)
        end)

      note = args["note"]

      Memory.remember(
        farm_id,
        "Animal #{cow.name || cow.tag_id} (tag #{cow.tag_id}) left the farm: #{reason}" <>
          if(note, do: " — #{note}", else: ""),
        source: "agent",
        user_id: scope[:user_id]
      )

      {:ok, %{departed: Serialize.cow(updated), reason: reason, unbound_devices: unbound}}
    end
  end

  defp bind_device(args, %{farm_id: farm_id}) do
    with {:ok, device} <- resolve_device(farm_id, args["device_identifier"]),
         {:ok, cow} <- resolve_animal(farm_id, args["animal_identifier"]) do
      case Fleet.bind_device(device, cow.id, "agent") do
        {:ok, bound} -> {:ok, %{bound: Serialize.device(bound), animal: Serialize.cow(cow)}}
        {:error, reason} -> {:error, humanize_error(reason)}
      end
    end
  end

  defp unbind_device(args, %{farm_id: farm_id}) do
    with {:ok, device} <- resolve_device(farm_id, args["device_identifier"]) do
      case Fleet.unbind_device(device, args["reason"] || "agent") do
        {:ok, freed} -> {:ok, %{unbound: Serialize.device(freed)}}
        {:error, reason} -> {:error, humanize_error(reason)}
      end
    end
  end

  defp retire_device(args, %{farm_id: farm_id}) do
    with {:ok, device} <- resolve_device(farm_id, args["device_identifier"]) do
      case Fleet.retire_device(device, args["reason"]) do
        {:ok, retired} ->
          {:ok,
           %{
             retired: Serialize.device(retired),
             note: "Soft-deleted: reactivate_device can restore it if this was a mistake."
           }}

        {:error, reason} ->
          {:error, humanize_error(reason)}
      end
    end
  end

  defp reactivate_device(args, %{farm_id: farm_id}) do
    with {:ok, device} <- resolve_device(farm_id, args["device_identifier"]) do
      case Fleet.reactivate_device(device) do
        {:ok, active} -> {:ok, %{reactivated: Serialize.device(active)}}
        {:error, reason} -> {:error, humanize_error(reason)}
      end
    end
  end

  defp create_alert(args, %{farm_id: farm_id}) do
    cow_id =
      case args["animal_identifier"] do
        nil ->
          nil

        identifier ->
          case resolve_animal(farm_id, identifier) do
            {:ok, cow} -> cow.id
            _ -> nil
          end
      end

    attrs = %{
      type: "agent_advisory",
      message: args["message"],
      severity: args["severity"],
      farm_id: farm_id,
      cow_id: cow_id
    }

    case Operations.create_alert(attrs) do
      {:ok, alert} -> {:ok, %{alert: Serialize.alert(alert)}}
      {:error, changeset} -> {:error, changeset_message(changeset)}
    end
  end

  defp resolve_alert(%{"alert_id" => alert_id}, %{farm_id: farm_id}) do
    alert = Operations.get_alert!(alert_id)

    if alert.farm_id == farm_id do
      case Operations.update_alert(alert, %{is_resolved: true}) do
        {:ok, resolved} -> {:ok, %{resolved: Serialize.alert(resolved)}}
        {:error, changeset} -> {:error, changeset_message(changeset)}
      end
    else
      {:error, "Alert #{alert_id} does not belong to this farm."}
    end
  rescue
    Ecto.NoResultsError -> {:error, "No alert with id #{alert_id}."}
  end

  defp rotate_herd(args, %{farm_id: farm_id}) do
    case Paddocks.rotate_herd(farm_id, args["from_paddock_id"], args["to_paddock_id"]) do
      {:ok, result} -> {:ok, %{rotation: result}}
      {:error, reason} -> {:error, humanize_error(reason)}
    end
  end

  defp issue_deterrent(args, %{farm_id: farm_id}) do
    with {:ok, cow} <- resolve_animal(farm_id, args["animal_identifier"]) do
      attrs = %{
        cow_id: cow.id,
        farm_id: farm_id,
        command_type: args["command_type"],
        reason: "agent_issued",
        issued_at: DateTime.utc_now()
      }

      case DeterrentCommands.create_command(attrs) do
        {:ok, command} ->
          {:ok,
           %{
             command: %{
               id: command.id,
               cow_id: command.cow_id,
               command_type: command.command_type,
               delivery_status: command.delivery_status
             }
           }}

        {:error, changeset} ->
          {:error, changeset_message(changeset)}
      end
    end
  end

  defp remember_fact(args, %{farm_id: farm_id} = scope) do
    case Memory.remember(farm_id, args["content"], source: "agent", user_id: scope[:user_id]) do
      {:ok, fact} -> {:ok, %{remembered: Serialize.fact(fact)}}
      {:error, changeset} -> {:error, changeset_message(changeset)}
    end
  end

  defp forget_fact(%{"fact_id" => fact_id}, %{farm_id: farm_id}) do
    case Memory.forget(farm_id, fact_id) do
      {:ok, fact} -> {:ok, %{forgotten: Serialize.fact(fact)}}
      {:error, :not_found} -> {:error, "No farm fact with id #{fact_id}."}
    end
  end

  defp log_diary_entry(args, %{farm_id: farm_id, user_id: user_id}) do
    with {:ok, cow_id} <- optional_cow_id(farm_id, args["identifier"]),
         {:ok, entry} <-
           Diary.create_entry(%{
             "farm_id" => farm_id,
             "user_id" => user_id,
             "cow_id" => cow_id,
             "category" => args["category"] || "note",
             "note" => args["note"],
             "recorded_at" => DateTime.utc_now()
           }) do
      {:ok,
       %{
         logged: %{
           id: entry.id,
           category: entry.category,
           cow_id: entry.cow_id,
           note: entry.note,
           recorded_at: Serialize.iso(entry.recorded_at)
         }
       }}
    else
      {:error, %Ecto.Changeset{} = changeset} -> {:error, changeset_message(changeset)}
      {:error, reason} when is_binary(reason) -> {:error, reason}
    end
  end

  defp optional_cow_id(_farm_id, nil), do: {:ok, nil}
  defp optional_cow_id(_farm_id, ""), do: {:ok, nil}

  defp optional_cow_id(farm_id, identifier) do
    case resolve_animal(farm_id, identifier) do
      {:ok, cow} -> {:ok, cow.id}
      {:error, reason} -> {:error, reason}
    end
  end

  defp log_breeding(args, %{farm_id: farm_id}) do
    with {:ok, cow_id} <- optional_cow_id(farm_id, args["identifier"]),
         {:ok, record} <-
           Reproduction.create_breeding_record(%{
             "cow_id" => cow_id,
             "farm_id" => farm_id,
             "insemination_date" => args["insemination_date"],
             "method" => args["method"] || "ai",
             "sire_reference" => args["sire_reference"]
           }) do
      {:ok,
       %{
         breeding_record: %{
           id: record.id,
           cow_id: record.cow_id,
           insemination_date: Date.to_iso8601(record.insemination_date),
           method: to_string(record.method),
           outcome: to_string(record.outcome)
         }
       }}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, changeset_message(cs)}
      {:error, reason} when is_binary(reason) -> {:error, reason}
    end
  end

  defp confirm_pregnancy(args, %{farm_id: farm_id}) do
    with {:ok, record} <- resolve_breeding_record(farm_id, args) do
      case Reproduction.confirm_pregnancy(record) do
        {:ok, gestation} ->
          {:ok,
           %{
             gestation: %{
               id: gestation.id,
               cow_id: gestation.cow_id,
               expected_calving_date: Date.to_iso8601(gestation.expected_calving_date),
               status: to_string(gestation.status)
             }
           }}

        {:error, reason} ->
          {:error, humanize_error(reason)}
      end
    end
  end

  defp resolve_breeding_record(farm_id, %{"breeding_record_id" => id}) when is_integer(id) do
    {:ok, Reproduction.get_breeding_record!(id, farm_id)}
  rescue
    Ecto.NoResultsError -> {:error, "No breeding record #{id} on this farm."}
  end

  defp resolve_breeding_record(farm_id, %{"breeding_record_id" => id}) when is_binary(id) do
    resolve_breeding_record(farm_id, %{"breeding_record_id" => String.to_integer(id)})
  end

  defp resolve_breeding_record(farm_id, %{"identifier" => identifier}) when is_binary(identifier) do
    with {:ok, cow} <- resolve_animal(farm_id, identifier) do
      case Reproduction.list_breeding_records_for_cow(cow.id, farm_id)
           |> Enum.find(&(&1.outcome == :pending)) do
        nil -> {:error, "No pending breeding record for #{identifier}."}
        record -> {:ok, record}
      end
    end
  end

  defp resolve_breeding_record(_farm_id, _args) do
    {:error, "Provide breeding_record_id or cow identifier."}
  end

  defp record_calving(args, %{farm_id: farm_id}) do
    with {:ok, cow} <- resolve_animal(farm_id, args["identifier"]),
         {:ok, event} <-
           Reproduction.record_calving_event(%{
             "cow_id" => cow.id,
             "farm_id" => farm_id,
             "occurred_at" => DateTime.utc_now(),
             "difficulty" => args["difficulty"] || "easy",
             "birth_weight_kg" => args["birth_weight_kg"],
             "notes" => args["notes"]
           }) do
      {:ok,
       %{
         calving: %{
           id: event.id,
           cow_id: event.cow_id,
           difficulty: to_string(event.difficulty),
           occurred_at: Serialize.iso(event.occurred_at)
         }
       }}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, changeset_message(cs)}
      {:error, reason} when is_binary(reason) -> {:error, reason}
      {:error, reason} -> {:error, humanize_error(reason)}
    end
  end

  defp log_milking(args, %{farm_id: farm_id}) do
    date =
      case args["milking_date"] do
        d when is_binary(d) -> Date.from_iso8601!(d)
        _ -> Date.utc_today()
      end

    with {:ok, cow} <- resolve_animal(farm_id, args["identifier"]),
         {:ok, record} <-
           Reproduction.create_lactation_record(%{
             "cow_id" => cow.id,
             "farm_id" => farm_id,
             "milking_date" => date,
             "yield_liters" => args["yield_liters"],
             "source" => "manual"
           }) do
      {:ok,
       %{
         lactation: %{
           id: record.id,
           cow_id: record.cow_id,
           milking_date: Date.to_iso8601(record.milking_date),
           yield_liters: record.yield_liters
         }
       }}
    else
      {:error, %Ecto.Changeset{} = cs} -> {:error, changeset_message(cs)}
      {:error, reason} when is_binary(reason) -> {:error, reason}
    end
  end

  # ── shared resolution helpers ─────────────────────────────────────────

  defp resolve_animal(farm_id, identifier) do
    case Resolve.animal(farm_id, identifier) do
      {:ok, cow} ->
        {:ok, cow}

      {:ambiguous, candidates} ->
        names = Enum.map_join(candidates, ", ", &"#{&1.name} (tag #{&1.tag_id}, id #{&1.id})")

        {:error,
         "Ambiguous animal '#{identifier}': matches #{names}. Ask which one, then retry with the tag or id."}

      {:error, :not_found} ->
        {:error, "No animal on this farm matches '#{identifier}'."}
    end
  end

  defp resolve_device(farm_id, identifier) do
    case Resolve.device(farm_id, identifier) do
      {:ok, device} ->
        {:ok, device}

      {:ambiguous, candidates} ->
        serials =
          Enum.map_join(candidates, ", ", &"#{&1.serial} (#{&1.hardware_type}, id #{&1.id})")

        {:error,
         "Ambiguous device '#{identifier}': matches #{serials}. Ask which one, then retry with the serial or id."}

      {:error, :not_found} ->
        {:error, "No device on this farm matches '#{identifier}'."}
    end
  end

  defp changeset_message(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map_join("; ", fn {field, msgs} -> "#{field}: #{Enum.join(msgs, ", ")}" end)
  end

  defp humanize_error(reason) when is_binary(reason), do: reason
  defp humanize_error(%Ecto.Changeset{} = changeset), do: changeset_message(changeset)
  defp humanize_error(reason), do: inspect(reason)
end

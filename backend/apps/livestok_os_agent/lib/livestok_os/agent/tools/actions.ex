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

  alias LivestokOs.{Inventory, Operations, Paddocks, Repo}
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

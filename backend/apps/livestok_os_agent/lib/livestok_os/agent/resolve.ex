defmodule LivestokOs.Agent.Resolve do
  @moduledoc """
  Entity resolution for the agent: turns loose human identifiers ("302",
  "Bella", "the collar on cow 302", a dev EUI) into concrete farm-scoped
  records before any action runs.

  Ambiguity is surfaced, never guessed: when several animals match, the
  candidates are returned so the agent can ask the farmer which one they
  meant.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.{Fleet, Repo}
  alias LivestokOs.Inventory.Cow
  alias LivestokOs.Telemetry.Device

  @doc """
  Resolves an animal by DB id, ear-tag number, chip identifier, or name
  (case-insensitive, partial).

  Returns `{:ok, cow}`, `{:ambiguous, [cow]}`, or `{:error, :not_found}`.
  """
  def animal(farm_id, identifier) when is_integer(identifier) do
    case Repo.get_by(Cow, id: identifier, farm_id: farm_id) do
      nil -> {:error, :not_found}
      cow -> {:ok, cow}
    end
  end

  def animal(farm_id, identifier) when is_binary(identifier) do
    identifier = String.trim(identifier)

    cond do
      cow = Repo.get_by(Cow, farm_id: farm_id, tag_id: identifier) ->
        {:ok, cow}

      match?({:ok, %{cow: %Cow{}}}, Fleet.resolve_identity(farm_id, identifier)) ->
        {:ok, %{cow: cow}} = Fleet.resolve_identity(farm_id, identifier)
        {:ok, cow}

      true ->
        by_name(farm_id, identifier)
    end
  end

  def animal(_farm_id, _identifier), do: {:error, :not_found}

  @doc """
  Resolves a device by DB id, serial (dev EUI / NFC UID), or ISO RFID tag.
  When the identifier resolves to an *animal* instead, returns that animal's
  single bound device — this is how "the necklace of cow 302" resolves.

  Returns `{:ok, device}`, `{:ambiguous, [device]}`, or `{:error, :not_found}`.
  """
  def device(farm_id, identifier) when is_integer(identifier) do
    case Repo.get_by(Device, id: identifier, farm_id: farm_id) do
      nil -> {:error, :not_found}
      device -> {:ok, device}
    end
  end

  def device(farm_id, identifier) when is_binary(identifier) do
    identifier = String.trim(identifier)

    direct =
      from(d in Device,
        where:
          d.farm_id == ^farm_id and
            (d.serial == ^identifier or d.iso_tag == ^identifier)
      )
      |> Repo.all()

    case direct do
      [device] ->
        {:ok, device}

      [_ | _] = many ->
        {:ambiguous, many}

      [] ->
        device_via_animal(farm_id, identifier)
    end
  end

  def device(_farm_id, _identifier), do: {:error, :not_found}

  # ── internals ─────────────────────────────────────────────────────────

  defp by_name(farm_id, identifier) do
    matches =
      from(c in Cow,
        where: c.farm_id == ^farm_id and ilike(c.name, ^"%#{identifier}%"),
        limit: 6
      )
      |> Repo.all()

    case matches do
      [] -> {:error, :not_found}
      [cow] -> {:ok, cow}
      many -> {:ambiguous, many}
    end
  end

  defp device_via_animal(farm_id, identifier) do
    with {:ok, cow} <- animal(farm_id, identifier) do
      devices =
        from(d in Device, where: d.cow_id == ^cow.id and d.status != "retired")
        |> Repo.all()

      case devices do
        [] -> {:error, :not_found}
        [device] -> {:ok, device}
        many -> {:ambiguous, many}
      end
    else
      # Ambiguous animals ⇒ ambiguous devices; propagate not_found as-is.
      {:ambiguous, _cows} -> {:error, :not_found}
      error -> error
    end
  end
end

defmodule LivestokOs.Infrastructure.DeterrentCommands do
  @moduledoc """
  Context for managing virtual-fence deterrent commands.

  Commands are issued when a cow leaves its assigned paddock boundary.
  Because the LoRaWAN setup is uplink-only (no downlink capability), commands
  are not pushed to collars; instead, firmware polls:

      GET /api/farms/:farm_id/cows/:cow_id/pending_deterrent_commands

  and acknowledges receipt via:

      POST /api/farms/:farm_id/cows/:cow_id/deterrent_commands/:id/acknowledge

  All queries are scoped to `farm_id` for multi-tenant safety.
  """

  import Ecto.Query, warn: false
  alias LivestokOs.Repo
  alias LivestokOs.Infrastructure.DeterrentCommand

  @doc """
  Creates a deterrent command for a cow that has left its paddock.
  """
  def create_command(attrs) do
    %DeterrentCommand{}
    |> DeterrentCommand.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Lists unacknowledged deterrent commands for a cow, scoped to farm_id.
  Returns commands ordered oldest-first so firmware processes them in order.
  """
  def list_pending(cow_id, farm_id) do
    from(c in DeterrentCommand,
      where:
        c.cow_id == ^cow_id and
          c.farm_id == ^farm_id and
          is_nil(c.acknowledged_at),
      order_by: [asc: c.issued_at]
    )
    |> Repo.all()
  end

  @doc """
  Gets a single command, scoped to farm_id.
  Returns `{:ok, command}` or `{:error, :not_found}`.
  """
  def get_command(id, farm_id) do
    case Repo.get_by(DeterrentCommand, id: id, farm_id: farm_id) do
      nil -> {:error, :not_found}
      cmd -> {:ok, cmd}
    end
  end

  @doc """
  Marks a command as acknowledged by the firmware.
  Returns `{:ok, command}` or `{:error, :not_found}`.
  """
  def acknowledge(id, farm_id) do
    with {:ok, command} <- get_command(id, farm_id) do
      command
      |> DeterrentCommand.changeset(%{
        acknowledged_at: DateTime.utc_now(),
        delivery_status: "acknowledged"
      })
      |> Repo.update()
    end
  end

  @doc """
  Lists commands still waiting for LoRaWAN downlink delivery, oldest first.
  Used by the downlink dispatcher; the polling API remains available for
  hardware without downlink support.
  """
  def list_queued_for_downlink(limit \\ 50) do
    from(c in DeterrentCommand,
      where: c.delivery_status == "queued" and is_nil(c.acknowledged_at),
      order_by: [asc: c.issued_at],
      limit: ^limit,
      preload: [cow: :devices]
    )
    |> Repo.all()
  end

  @doc "Marks a command as pushed to the network server's downlink queue."
  def mark_sent(%DeterrentCommand{} = command) do
    command
    |> DeterrentCommand.changeset(%{delivery_status: "sent", sent_at: DateTime.utc_now()})
    |> Repo.update()
  end

  @doc """
  Expires unacknowledged commands whose `expires_at` (or a default TTL from
  `issued_at`) has passed, so stale deterrents are never delivered to a collar
  hours after the animal already returned.
  """
  def expire_stale(default_ttl_hours \\ 6) do
    now = DateTime.utc_now()
    ttl_cutoff = DateTime.add(now, -default_ttl_hours * 3600, :second)

    from(c in DeterrentCommand,
      where:
        c.delivery_status in ["queued", "sent"] and
          is_nil(c.acknowledged_at) and
          ((not is_nil(c.expires_at) and c.expires_at < ^now) or
             (is_nil(c.expires_at) and c.issued_at < ^ttl_cutoff))
    )
    |> Repo.update_all(set: [delivery_status: "expired"])
  end
end

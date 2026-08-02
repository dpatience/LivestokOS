defmodule LivestokOs.LoRaWAN.DownlinkDispatcher do
  @moduledoc """
  Periodically drains queued deterrent commands to the ChirpStack downlink
  queue (`delivery_status: queued → sent`) and expires stale commands.

  Only started when ChirpStack downlink is configured. Collar firmware
  without downlink support keeps using the polling API — commands it fetches
  are acknowledged through the same lifecycle.

  Runs in the ingest app (not ops) so geofence enforcement never depends on
  network-server availability; a ChirpStack outage merely leaves commands in
  `queued` where polling firmware can still fetch them.
  """
  use GenServer

  alias LivestokOs.Infrastructure.DeterrentCommands
  alias LivestokOs.LoRaWAN.Downlink

  require Logger

  @default_interval :timer.seconds(15)

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(opts) do
    interval = Keyword.get(opts, :interval, @default_interval)
    schedule(interval)
    {:ok, %{interval: interval}}
  end

  @impl true
  def handle_info(:dispatch, state) do
    dispatch_pending()
    schedule(state.interval)
    {:noreply, state}
  end

  @doc "Pushes all queued commands with a bound LoRa device. Returns count sent."
  def dispatch_pending do
    {expired, _} = DeterrentCommands.expire_stale()

    if expired > 0 do
      Logger.info("DownlinkDispatcher: expired #{expired} stale deterrent commands")
    end

    DeterrentCommands.list_queued_for_downlink()
    |> Enum.reduce(0, fn command, sent ->
      case downlink_device(command) do
        nil ->
          # No downlink-capable chip — leave queued for the polling API.
          sent

        device ->
          case Downlink.push_command(device.serial, command.command_type, command.payload) do
            {:ok, _queue_id} ->
              {:ok, _} = DeterrentCommands.mark_sent(command)
              sent + 1

            {:error, _reason} ->
              # Stay queued; retried next tick, still pollable meanwhile.
              sent
          end
      end
    end)
  end

  defp downlink_device(%{cow: %{devices: devices}}) when is_list(devices) do
    Enum.find(devices, fn d ->
      d.hardware_type == "lora_collar" and d.status not in ["retired", "offline"]
    end)
  end

  defp downlink_device(_), do: nil

  defp schedule(interval), do: Process.send_after(self(), :dispatch, interval)
end

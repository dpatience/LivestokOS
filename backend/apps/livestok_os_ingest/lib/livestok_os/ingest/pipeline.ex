defmodule LivestokOs.Ingest.Pipeline do
  @moduledoc """
  Broadway pipeline for LoRaWAN telemetry ingestion.

  Messages are pushed into `LivestokOs.Ingest.Producer` by the Gateway module,
  then pulled by this pipeline on demand. Processors are partitioned by `cow_id`
  so that per-cow ordering is preserved even under concurrent processing.

  Each message carries pre-validated reading attributes. The pipeline:
  1. Persists the sensor reading via `LivestokOs.Telemetry`
  2. Runs the canonical post-ingest hooks (zone tracking, geofence
     enforcement, daily analysis, digital-twin push) — the same hooks the
     HTTP telemetry path runs, so both ingest paths behave identically
  """
  use Broadway

  alias LivestokOs.Ingest.Producer
  alias LivestokOs.Telemetry

  require Logger

  def start_link(opts) do
    producer_name = Keyword.get(opts, :producer_name, Producer)

    Broadway.start_link(__MODULE__,
      name: Keyword.get(opts, :name, __MODULE__),
      producer: [
        module: {Producer, [name: producer_name]},
        transformer: {__MODULE__, :transform, []},
        concurrency: 1
      ],
      processors: [
        default: [
          concurrency: System.schedulers_online(),
          partition_by: fn %Broadway.Message{data: data} ->
            cow_id = data[:cow_id] || data["cow_id"]
            if cow_id, do: :erlang.phash2(cow_id), else: :erlang.phash2(data)
          end
        ]
      ]
    )
  end

  @doc false
  def transform(event, _opts) do
    %Broadway.Message{
      data: event,
      acknowledger: {__MODULE__, :ack_ref, :ok}
    }
  end

  def ack(:ack_ref, _successful, _failed), do: :ok

  @impl true
  def handle_message(_processor, %Broadway.Message{data: data} = message, _context) do
    case process_reading(data) do
      :ok ->
        message

      {:error, reason} ->
        Logger.warning("Ingest pipeline failed to process reading: #{inspect(reason)}")
        Broadway.Message.failed(message, reason)
    end
  end

  defp process_reading(%{reading_attrs: attrs, cow_id: cow_id}) do
    farm_id = attrs["farm_id"] || attrs[:farm_id]

    case Telemetry.create_sensor_reading(attrs) do
      {:ok, reading} ->
        Telemetry.run_post_ingest_hooks(reading)

        :telemetry.execute(
          [:livestok_os, :ingest, :reading_processed],
          %{count: 1},
          %{farm_id: farm_id, cow_id: cow_id}
        )

        Logger.metadata(farm_id: farm_id, cow_id: cow_id)

        :ok

      {:error, %Ecto.Changeset{} = changeset} ->
        if duplicate_reading?(changeset) do
          # Idempotent ingest: gateways may re-deliver frames (store-and-forward
          # retries). Duplicates are acked without side effects.
          Logger.debug("Ingest pipeline skipped duplicate reading for cow #{inspect(cow_id)}")
          :ok
        else
          {:error, {:insert_failed, changeset}}
        end
    end
  end

  defp process_reading(data) do
    Logger.warning(
      "Ingest pipeline received unrecognised message format: #{inspect(Map.keys(data))}"
    )

    {:error, :invalid_message_format}
  end

  defp duplicate_reading?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {_field, {_msg, opts}} ->
        opts[:constraint] == :unique and
          to_string(opts[:constraint_name] || "") == "sensor_readings_device_timestamp_index"
    end)
  end
end

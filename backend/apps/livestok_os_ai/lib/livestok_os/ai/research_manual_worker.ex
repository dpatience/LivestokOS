defmodule LivestokOs.AI.ResearchManualWorker do
  @moduledoc """
  Oban worker for admin-initiated research on a custom topic/prompt.
  """
  use Oban.Worker,
    queue: :research,
    max_attempts: 2

  alias LivestokOs.AI.ResearchAuthor

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    topic = Map.get(args, "topic")
    farm_id = parse_farm_id(Map.get(args, "farm_id"))

    case ResearchAuthor.run_manual(topic, farm_id: farm_id) do
      {:ok, article} ->
        Logger.info("[ResearchManual] Paper stored: #{article.title}")
        :ok

      {:error, :duplicate} ->
        Logger.info("[ResearchManual] Duplicate skipped for topic: #{topic}")
        :ok

      {:error, reason} ->
        Logger.warning("[ResearchManual] Failed for #{inspect(topic)}: #{describe_error(reason)}")
        {:error, reason}
    end
  end

  defp describe_error(:llm_not_configured),
    do: "LLM not configured — set LLM_API_KEY and LLM_API_BASE_URL in backend/.env"

  defp describe_error(:llm_unavailable),
    do: "LLM timed out or unreachable — research papers need up to 2 minutes; check LLM status on Settings"

  defp describe_error({:llm_unavailable, detail}), do: "LLM error: #{inspect(detail)}"

  defp describe_error({:api_error, status, body}),
    do: "LLM API #{status}: #{inspect(body)}"

  defp describe_error(reason), do: inspect(reason)

  defp parse_farm_id(nil), do: nil
  defp parse_farm_id(id) when is_integer(id), do: id

  defp parse_farm_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, _} -> n
      :error -> nil
    end
  end
end

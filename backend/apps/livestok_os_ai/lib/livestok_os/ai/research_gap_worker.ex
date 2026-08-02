defmodule LivestokOs.AI.ResearchGapWorker do
  @moduledoc """
  Scans logged knowledge gaps and enqueues research when a topic recurs.

  Runs after consult/agent activity accumulates — not on a fixed OpenAlex schedule alone.
  """
  use Oban.Worker,
    queue: :research,
    max_attempts: 2

  alias LivestokOs.AI.{ResearchAuthor, ResearchGaps}

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    topic_key = Map.get(args, "topic_key")

    topics =
      if is_binary(topic_key) and topic_key != "" do
        case topics_needing_research(min_count: gap_threshold()) |> Enum.find(&(&1.topic_key == topic_key)) do
          nil -> []
          topic -> [topic]
        end
      else
        topics_needing_research(min_count: gap_threshold())
      end

    Enum.each(topics, fn topic ->
      case ResearchAuthor.run_gap_driven(topic) do
        {:ok, article} ->
          ResearchGaps.resolve_topic(topic.topic_key, article.id)
          Logger.info("[ResearchGapWorker] Paper for gap topic \"#{topic.topic_key}\" → ##{article.id}")

        {:error, :duplicate} ->
          ResearchGaps.resolve_topic(topic.topic_key, nil)

        {:error, reason} ->
          Logger.warning(
            "[ResearchGapWorker] Failed topic \"#{topic.topic_key}\": #{inspect(reason)}"
          )
      end
    end)

    :ok
  end

  defp topics_needing_research(opts) do
    ResearchGaps.topics_needing_research(opts)
  end

  defp gap_threshold do
    Application.get_env(:livestok_os_ai, :research_gap_threshold, 3)
  end
end

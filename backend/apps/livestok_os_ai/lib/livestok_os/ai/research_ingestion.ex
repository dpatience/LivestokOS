defmodule LivestokOs.AI.ResearchIngestion do
  @moduledoc """
  Admin-facing helpers for the research corpus ingestion pipeline.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.Repo
  alias LivestokOs.AI.{
    ResearchCorpus,
    ResearchGapWorker,
    ResearchGaps,
    ResearchIngestionWorker,
    ResearchManualWorker
  }

  @automatic_worker "LivestokOs.AI.ResearchIngestionWorker"
  @manual_worker "LivestokOs.AI.ResearchManualWorker"
  @gap_worker "LivestokOs.AI.ResearchGapWorker"

  @doc "Enqueues automatic research ingestion (OpenAlex topics) via Oban."
  def trigger_automatic do
    %{}
    |> ResearchIngestionWorker.new()
    |> Oban.insert()
  end

  @doc "Enqueues gap-driven research scan (recurring unanswered questions)."
  def trigger_gap_scan do
    %{}
    |> ResearchGapWorker.new()
    |> Oban.insert()
  end

  @doc "Alias for backward compatibility."
  def trigger_run, do: trigger_automatic()

  @doc "Enqueues a manual research run for an admin-supplied topic/prompt."
  def trigger_manual(topic, opts \\ []) when is_binary(topic) do
    topic = String.trim(topic)

    if String.length(topic) < 5 do
      {:error, :topic_too_short}
    else
      args = %{topic: topic}

      args =
        case Keyword.get(opts, :farm_id) do
          nil -> args
          farm_id -> Map.put(args, :farm_id, farm_id)
        end

      args
      |> ResearchManualWorker.new()
      |> Oban.insert()
    end
  end

  @doc """
  Pipeline status: corpus counts, configured automatic topics, gap queue, last jobs.
  """
  def status do
    by_mode = ResearchCorpus.count_by_mode()

    %{
      article_count: ResearchCorpus.article_count(),
      by_mode: %{
        automatic: Map.get(by_mode, "automatic", 0),
        manual: Map.get(by_mode, "manual", 0)
      },
      automatic_topics: automatic_topics(),
      pending_gaps: ResearchGaps.topics_needing_research(min_count: gap_threshold()),
      recent_gaps: ResearchGaps.recent_gaps(15),
      gap_threshold: gap_threshold(),
      automatic_job: serialize_last_job(@automatic_worker),
      manual_job: serialize_last_job(@manual_worker),
      gap_job: serialize_last_job(@gap_worker)
    }
  end

  @doc "Backward-compatible wrapper."
  def last_run_status do
    s = status()

    %{
      job: s.automatic_job,
      article_count: s.article_count
    }
  end

  defp automatic_topics do
    Application.get_env(
      :livestok_os_ai,
      :research_topics,
      LivestokOs.AI.Research.OpenAlexFetcher.default_topics()
    )
  end

  defp gap_threshold do
    Application.get_env(:livestok_os_ai, :research_gap_threshold, 3)
  end

  defp serialize_last_job(worker) do
    job =
      from(j in Oban.Job,
        where: j.worker == ^worker,
        order_by: [desc: j.id],
        limit: 1
      )
      |> Repo.one()

    serialize_job(job)
  end

  defp serialize_job(nil) do
    %{state: "never_run", inserted_at: nil, completed_at: nil, attempted_at: nil, errors: [], args: %{}}
  end

  defp serialize_job(job) do
    %{
      id: job.id,
      state: job.state,
      inserted_at: job.inserted_at,
      completed_at: job.completed_at,
      attempted_at: job.attempted_at,
      errors: job.errors || [],
      args: job.args || %{}
    }
  end
end

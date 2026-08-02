defmodule LivestokOs.AI.ResearchIngestionWorker do
  @moduledoc """
  Oban worker that periodically ingests veterinary research from OpenAlex.

  Each fetched source is turned into an AI-authored paper via `ResearchAuthor`.
  """
  use Oban.Worker,
    queue: :research,
    max_attempts: 3

  alias LivestokOs.AI.{ResearchAuthor, ResearchCorpus}

  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    fetcher =
      Application.get_env(
        :livestok_os_ai,
        :research_fetcher,
        LivestokOs.AI.Research.OpenAlexFetcher
      )

    case fetcher.fetch_articles() do
      {:ok, articles} ->
        ingest_all(articles)

      {:error, reason} ->
        Logger.warning("[ResearchIngestion] Fetch failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp ingest_all(articles) do
    articles
    |> Enum.reject(&ResearchCorpus.article_exists?(&1.url, &1.title))
    |> Enum.each(fn source ->
      case ResearchAuthor.ingest_automatic_source(source) do
        {:ok, _} ->
          Logger.info("[ResearchIngestion] Paper stored: #{source.title}")

        {:error, :duplicate} ->
          :ok

        {:error, reason} ->
          Logger.warning("[ResearchIngestion] Skipping \"#{source.title}\": #{inspect(reason)}")
      end
    end)

    :ok
  end

  @doc "No-op fetcher used by the test environment (no network)."
  def fetch_articles do
    {:ok, []}
  end
end

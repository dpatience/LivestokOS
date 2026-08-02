defmodule LivestokOs.AI.ResearchCorpus do
  @moduledoc """
  Context for searching and ingesting veterinary research articles.

  Metadata and embeddings live in PostgreSQL. Full paper bodies are markdown
  files on disk via `ResearchPaperStore` (read-only text, never executed).
  """

  import Ecto.Query, warn: false
  alias LivestokOs.Repo
  alias LivestokOs.AI.{ResearchArticle, ResearchPaperStore}

  @doc """
  Keyword search on title and abstract (no embedding API).
  """
  def search_by_keywords(query, limit \\ 5) do
    terms = keyword_terms(query)

    if terms == [] do
      []
    else
      dynamic =
        terms
        |> Enum.map(fn term ->
          pat = "%#{term}%"

          dynamic(
            [a],
            ilike(a.title, ^pat) or ilike(a.abstract_summary, ^pat)
          )
        end)
        |> Enum.reduce(fn clause, acc -> dynamic(^acc or ^clause) end)

      from(a in ResearchArticle,
        where: ^dynamic,
        order_by: [desc: a.published_date],
        limit: ^limit,
        select: %{
          id: a.id,
          title: a.title,
          authors: a.authors,
          source: a.source,
          url: a.url,
          published_date: a.published_date,
          abstract_summary: a.abstract_summary,
          paper_path: a.paper_path
        }
      )
      |> Repo.all()
      |> Enum.map(&enrich_for_retrieval/1)
    end
  end

  @doc """
  Searches research articles by cosine similarity to `embedding`.
  Returns the closest `limit` articles with citation metadata.
  """
  def search(embedding, limit \\ 5) do
    vector = Pgvector.new(embedding)

    from(a in ResearchArticle,
      where: not is_nil(a.embedding),
      order_by: fragment("embedding <=> ?::vector", ^vector),
      limit: ^limit,
      select: %{
        id: a.id,
        title: a.title,
        authors: a.authors,
        source: a.source,
        url: a.url,
        published_date: a.published_date,
        abstract_summary: a.abstract_summary,
        paper_path: a.paper_path
      }
    )
    |> Repo.all()
    |> Enum.map(&enrich_for_retrieval/1)
  end

  @doc """
  Validates and stores a research article with its embedding.

  Accepts `:paper_body` or `:paper_markdown` — written to disk, not stored in Postgres.
  `:farm_data_snapshot` is written to a JSON sidecar when present.
  """
  def ingest_article(attrs) do
    paper_body = Map.get(attrs, :paper_body) || Map.get(attrs, :paper_markdown)
    farm_snapshot = Map.get(attrs, :farm_data_snapshot)

    db_attrs =
      attrs
      |> Map.drop([:paper_body, :paper_markdown, :farm_data_snapshot])
      |> Map.put(:paper_body, nil)
      |> Map.put(:farm_data_snapshot, nil)

    Repo.transaction(fn ->
      with {:ok, article} <- insert_article(db_attrs),
           {:ok, article} <- persist_paper_files(article, paper_body, farm_snapshot, attrs) do
        article
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  True when an article with this URL (or exact title) is already in the
  corpus — used to skip re-summarising on repeated ingestion runs.
  """
  def article_exists?(url, title) do
    query =
      cond do
        is_binary(url) and url != "" ->
          from(a in ResearchArticle, where: a.url == ^url)

        is_binary(title) and title != "" ->
          from(a in ResearchArticle, where: a.title == ^title)

        true ->
          nil
      end

    if query, do: Repo.exists?(query), else: false
  end

  @doc """
  Lists ingested research articles with citation metadata (newest first).
  Does not load full paper bodies — use `get_article!/1` for that.
  """
  def list_articles(opts \\ []) do
    limit = Keyword.get(opts, :limit, 500)

    from(a in ResearchArticle,
      order_by: [desc: a.inserted_at],
      limit: ^limit,
      select: %{
        id: a.id,
        title: a.title,
        authors: a.authors,
        source: a.source,
        url: a.url,
        published_date: a.published_date,
        abstract_summary: a.abstract_summary,
        paper_path: a.paper_path,
        farm_data_path: a.farm_data_path,
        ingestion_mode: a.ingestion_mode,
        topic: a.topic,
        sources: a.sources,
        farm_id: a.farm_id,
        trigger_reason: a.trigger_reason,
        inserted_at: a.inserted_at
      }
    )
    |> Repo.all()
    |> Enum.map(&public_list_map/1)
  end

  @doc "Count of articles currently stored in the research corpus."
  def article_count do
    Repo.aggregate(ResearchArticle, :count)
  end

  @doc "Counts grouped by ingestion_mode."
  def count_by_mode do
    from(a in ResearchArticle,
      group_by: a.ingestion_mode,
      select: {a.ingestion_mode, count(a.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc "Fetch one article with full paper body loaded from disk (or legacy DB column)."
  def get_article!(id) do
    ResearchArticle
    |> Repo.get!(id)
    |> article_to_public_map(load_body: true)
  end

  @doc "Short excerpt from on-disk paper for AI consult retrieval."
  def paper_excerpt(%{paper_path: path}) when is_binary(path) do
    case ResearchPaperStore.read_excerpt(path) do
      {:ok, text} -> text
      _ -> nil
    end
  end

  def paper_excerpt(%{id: id}) do
    case Repo.get(ResearchArticle, id) do
      %{paper_path: path} when is_binary(path) -> paper_excerpt(%{paper_path: path})
      %{paper_body: body} when is_binary(body) -> String.slice(body, 0, 2400)
      _ -> nil
    end
  end

  def paper_excerpt(_), do: nil

  defp insert_article(attrs) do
    %ResearchArticle{}
    |> ResearchArticle.changeset(attrs)
    |> Repo.insert()
  end

  defp persist_paper_files(article, paper_body, farm_snapshot, _attrs) do
    paper_path =
      if is_binary(paper_body) and paper_body != "" do
        meta =
          %{
            authors: article.authors,
            topic: article.topic,
            ingestion_mode: article.ingestion_mode,
            trigger_reason: article.trigger_reason,
            source: article.source
          }

        ResearchPaperStore.write_paper!(article.id, article.title, paper_body, meta)
      end

    farm_data_path =
      if is_map(farm_snapshot) and farm_snapshot != %{} do
        ResearchPaperStore.write_farm_context!(article.id, farm_snapshot)
      end

    article
    |> ResearchArticle.changeset(%{
      paper_path: paper_path,
      farm_data_path: farm_data_path,
      paper_body: nil,
      farm_data_snapshot: nil
    })
    |> Repo.update()
  end

  defp enrich_for_retrieval(article) do
    excerpt = paper_excerpt(article)

    article
    |> Map.put(:paper_excerpt, excerpt)
    |> Map.update(:abstract_summary, excerpt, fn summary ->
      if is_binary(excerpt) and excerpt != "" and byte_size(summary || "") < 120 do
        excerpt
      else
        summary
      end
    end)
  end

  defp public_list_map(row) do
    row
    |> Map.put(:has_paper, is_binary(row.paper_path))
    |> Map.put(:has_farm_data, is_binary(row.farm_data_path))
  end

  defp article_to_public_map(%ResearchArticle{} = article, opts) do
    load_body? = Keyword.get(opts, :load_body, false)

    paper_body =
      if load_body? do
        load_paper_body(article)
      end

    farm_data_snapshot =
      if load_body? do
        load_farm_snapshot(article)
      end

    article
    |> Map.from_struct()
    |> Map.drop([:__meta__, :embedding, :farm])
    |> Map.put(:paper_body, paper_body)
    |> Map.put(:farm_data_snapshot, farm_data_snapshot)
    |> Map.put(:has_paper, is_binary(article.paper_path) or is_binary(article.paper_body))
    |> Map.put(:has_farm_data, is_binary(article.farm_data_path) or is_map(article.farm_data_snapshot))
  end

  defp load_paper_body(%{paper_path: path}) when is_binary(path) do
    case ResearchPaperStore.read_paper(path) do
      {:ok, body} -> body
      _ -> nil
    end
  end

  defp load_paper_body(%{paper_body: body}) when is_binary(body), do: body
  defp load_paper_body(_), do: nil

  defp load_farm_snapshot(%{farm_data_path: path}) when is_binary(path) do
    ResearchPaperStore.read_farm_context(path)
  end

  defp load_farm_snapshot(%{farm_data_snapshot: snap}) when is_map(snap), do: snap
  defp load_farm_snapshot(_), do: nil

  defp keyword_terms(query) do
    stop =
      MapSet.new(
        ~w(the a an is are was were what how when why this that for and or but with from about)
      )

    query
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, " ")
    |> String.split(~r/\s+/, trim: true)
    |> Enum.reject(&(String.length(&1) < 3 or MapSet.member?(stop, &1)))
    |> Enum.take(5)
  end
end

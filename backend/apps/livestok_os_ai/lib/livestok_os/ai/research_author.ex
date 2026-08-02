defmodule LivestokOs.AI.ResearchAuthor do
  @moduledoc """
  Composes AI research papers from trusted OpenAlex sources **and** farm database
  snapshots (herd, alerts, NDVI, cases, diary, agent activity).

  Automatic gap-driven runs fire when similar questions recur without enough
  farm-specific records to answer them.
  """

  alias LivestokOs.AI.{LLMConfig, ResearchCorpus, ResearchFarmContext}
  alias LivestokOs.AI.Research.OpenAlexFetcher

  require Logger

  @min_topic_len 5
  @research_llm_timeout 120_000

  @doc """
  Manual run: search OpenAlex for `topic`, merge farm DB context, synthesize one paper.
  """
  def run_manual(topic, opts \\ []) when is_binary(topic) do
    topic = String.trim(topic)
    farm_id = Keyword.get(opts, :farm_id)

    cond do
      String.length(topic) < @min_topic_len ->
        {:error, :topic_too_short}

      not LLMConfig.chat_configured?() ->
        {:error, :llm_not_configured}

      true ->
        farm_context = farm_context_for(farm_id)

        with {:ok, sources} <- OpenAlexFetcher.fetch_by_query(topic, per_page: 8),
             false <- sources == [],
             {:ok, composed} <- compose_paper(topic, sources, "manual", farm_context),
             {:ok, article} <-
               store_composed(composed, topic, sources, "manual", %{
                 farm_id: farm_id,
                 farm_context: farm_context,
                 trigger_reason: "manual"
               }) do
          {:ok, article}
        else
          true -> {:error, :no_sources}
          {:error, _} = err -> err
        end
    end
  end

  @doc """
  Gap-driven automatic run when recurring questions lack farm database answers.
  """
  def run_gap_driven(%{topic_key: topic_key} = gap_info) do
    topic = humanize_topic(topic_key)
    farm_ids = Map.get(gap_info, :farm_ids, [])

    farm_context = %{
      trigger: "knowledge_gap",
      topic_key: topic_key,
      gap_count: gap_info.count,
      sample_questions: gap_info.sample_questions,
      farms: Enum.map(farm_ids, &ResearchFarmContext.farm_snapshot/1)
    }

    primary_farm_id = List.first(farm_ids)

    with {:ok, sources} <- OpenAlexFetcher.fetch_by_query(topic, per_page: 8),
         false <- sources == [],
         {:ok, composed} <- compose_paper(topic, sources, "automatic", farm_context),
         {:ok, article} <-
           store_composed(composed, topic, sources, "automatic", %{
             farm_id: primary_farm_id,
             farm_context: farm_context,
             trigger_reason: "automatic_gap"
           }) do
      {:ok, article}
    else
      true -> {:error, :no_sources}
      {:error, _} = err -> err
    end
  end

  @doc """
  Scheduled automatic run: write an AI paper from a trusted source record plus
  platform-wide farm database rollup.
  """
  def ingest_automatic_source(source) when is_map(source) do
    topic = source.title || "livestock health"
    sources = [normalize_source(source)]
    farm_context = ResearchFarmContext.platform_snapshot()

    with {:ok, composed} <- compose_paper(topic, sources, "automatic", farm_context),
         {:ok, article} <-
           store_composed(composed, topic, sources, "automatic", %{
             farm_context: farm_context,
             trigger_reason: "automatic_scheduled"
           }) do
      {:ok, article}
    end
  end

  defp compose_paper(topic, sources, mode, farm_context) do
    external =
      sources
      |> Enum.map(fn s ->
        %{
          type: "external",
          title: s.title,
          authors: s.authors,
          source: s.source,
          url: s.url,
          published_date: s.published_date,
          abstract: Map.get(s, :abstract) || Map.get(s, :abstract_summary)
        }
      end)

    all_sources = external ++ [%{type: "farm_database", snapshot: farm_context}]

    prompt = [
      %{
        role: "system",
        content: """
        You are the LivestokOS Veterinary Research Author — an admin-only synthesis assistant.
        Write evidence-based research briefs for livestock operators using:
        1) Trusted external sources (OpenAlex metadata), AND
        2) Anonymized operational data from LivestokOS farm databases (herd counts, alerts,
           paddock NDVI, confirmed cases, diary notes, agent activity).

        Ground practical recommendations in BOTH literature and the farm data snapshot when present.
        If farm data shows patterns (e.g. open alerts, NDVI stress, recurring case themes), discuss them.
        Do not invent studies, statistics, or URLs. Cite external sources inline as [1], [2], etc.
        Cite farm database sections as [Farm data: herd], [Farm data: alerts], etc.
        Return valid JSON only (no markdown fences) with keys:
        - title (string)
        - summary (2-3 sentences for search/RAG)
        - paper_markdown (800-1200 word markdown brief: background, farm data context,
          findings from literature, practical implications for similar farms, limitations, references list)
        - authors (string, e.g. "LivestokOS Research AI")
        """
      },
      %{
        role: "user",
        content: """
        Mode: #{mode}
        Topic: #{topic}

        Sources (external + farm database snapshot):
        #{Jason.encode!(all_sources)}

        Synthesize a practical research paper for Nyxarith platform admins and farm veterinarians.
        """
      }
    ]

    case llm_client().chat_completion(prompt,
           max_tokens: 2800,
           model: LLMConfig.thinking_model(),
           timeout: @research_llm_timeout
         ) do
      {:ok, text} when is_binary(text) ->
        parse_composed(text, topic)

      {:ok, _} ->
        {:error, :empty_llm_response}

      {:error, reason} ->
        Logger.warning("[ResearchAuthor] LLM compose failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  defp parse_composed(text, fallback_topic) do
    json =
      text
      |> String.trim()
      |> strip_code_fence()
      |> Jason.decode()

    case json do
      {:ok, map} when is_map(map) ->
        {:ok,
         %{
           title: pick_string(map, "title", fallback_topic),
           summary: pick_string(map, "summary", String.slice(fallback_topic, 0, 280)),
           paper_markdown: pick_string(map, "paper_markdown", text),
           authors: pick_string(map, "authors", "LivestokOS Research AI")
         }}

      _ ->
        {:ok,
         %{
           title: fallback_topic,
           summary: String.slice(text, 0, 280),
           paper_markdown: text,
           authors: "LivestokOS Research AI"
         }}
    end
  end

  defp store_composed(composed, topic, sources, mode, meta) do
    primary = List.first(sources) || %{}

    if ResearchCorpus.article_exists?(primary[:url], composed.title) do
      {:error, :duplicate}
    else
      summary = composed.summary

      farm_sources =
        case meta[:farm_context] do
          nil -> []
          snap -> [%{type: "farm_database", label: "LivestokOS farm records", snapshot: snap}]
        end

      merged_sources =
        Enum.map(sources, &Map.take(&1, [:title, :authors, :source, :url, :published_date])) ++
          farm_sources

      with {:ok, embedding} <- embed(summary),
           {:ok, article} <-
             ResearchCorpus.ingest_article(%{
               title: composed.title,
               authors: composed.authors,
               source: source_label(sources, meta),
               url: primary[:url],
               published_date: primary[:published_date] || Date.utc_today(),
               abstract_summary: summary,
               paper_markdown: composed.paper_markdown,
               ingestion_mode: mode,
               topic: topic,
               sources: merged_sources,
               farm_id: meta[:farm_id],
               farm_data_snapshot: meta[:farm_context],
               trigger_reason: meta[:trigger_reason] || "automatic_scheduled",
               embedding: embedding
             }) do
        write_digest(article, composed, mode, meta)
        {:ok, article_to_map(article)}
      end
    end
  end

  defp write_digest(article, composed, mode, meta) do
    priv_dir = :code.priv_dir(:livestok_os_ai)
    research_dir = Path.join(priv_dir, "ai_research")
    File.mkdir_p!(research_dir)

    {year, month, _} = Date.utc_today() |> Date.to_erl()
    filename = "Research_Digest_#{year}_#{String.pad_leading("#{month}", 2, "0")}.md"
    path = Path.join(research_dir, filename)

    header =
      unless File.exists?(path) do
        "# Research Digest — #{year}/#{String.pad_leading("#{month}", 2, "0")}\n\n" <>
          "> Index of AI-authored briefs. Full papers are markdown files under ai_research/papers/.\n\n"
      end

    trigger = meta[:trigger_reason] || mode
    paper_ref = if article.paper_path, do: " · file: #{article.paper_path}", else: ""

    entry = """
    ## #{article.title}
    *#{mode} · #{trigger} · #{article.topic || "—"} · #{article.authors || "LivestokOS Research AI"}#{paper_ref}*

    #{composed.summary}

    ---

    """

    content = List.wrap(header) |> Enum.join("") |> Kernel.<>(entry)
    File.write!(path, content, [:append])
    Logger.info("[ResearchAuthor] Digest entry → #{path}")
  end

  defp article_to_map(article) do
    article
    |> Map.from_struct()
    |> Map.drop([:__meta__, :embedding, :farm, :paper_body, :farm_data_snapshot])
  end

  defp farm_context_for(nil), do: ResearchFarmContext.platform_snapshot()
  defp farm_context_for(farm_id), do: ResearchFarmContext.farm_snapshot(farm_id)

  defp humanize_topic(topic_key) do
    topic_key
    |> String.replace("_", " ")
    |> String.split(" ", trim: true)
    |> Enum.map(&String.capitalize/1)
    |> Enum.join(" ")
  end

  defp normalize_source(source) do
    %{
      title: source.title,
      authors: source.authors,
      source: source.source || "OpenAlex",
      url: source.url,
      published_date: source.published_date,
      abstract: source.abstract
    }
  end

  defp source_label(sources, meta) do
    base =
      sources
      |> Enum.map(& &1[:source])
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> case do
        [] -> "OpenAlex"
        [one] -> one
        list -> Enum.join(list, " · ")
      end

    if meta[:farm_context], do: base <> " + LivestokOS farm data", else: base
  end

  defp embed(text) do
    case llm_client().embed(text) do
      {:ok, vec} -> {:ok, vec}
      {:error, _} -> {:ok, nil}
    end
  end

  defp strip_code_fence(text) do
    text
    |> String.replace(~r/^```(?:json)?\s*/m, "")
    |> String.replace(~r/```\s*$/m, "")
    |> String.trim()
  end

  defp pick_string(map, key, default) do
    case Map.get(map, key) do
      s when is_binary(s) and s != "" -> String.trim(s)
      _ -> default
    end
  end

  defp llm_client do
    Application.get_env(:livestok_os_ai, :llm_client, LivestokOs.AI.LLMClient)
  end
end

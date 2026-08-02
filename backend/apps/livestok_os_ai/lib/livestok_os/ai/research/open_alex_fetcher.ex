defmodule LivestokOs.AI.Research.OpenAlexFetcher do
  @moduledoc """
  Fetches recent livestock-health research from OpenAlex
  (https://docs.openalex.org) — free, no API key, CC0 metadata.

  For each configured topic we query `GET /works` filtered to works published
  in the last #{30} days that carry an abstract. OpenAlex stores abstracts as
  an inverted index (word → positions) for legal reasons; `reconstruct_abstract/1`
  rebuilds the plain text before the summarisation step.

  ## Configuration

      config :livestok_os_ai,
        research_topics: ["bovine mastitis", ...],
        openalex_mailto: "ops@example.com"   # joins the "polite pool" (faster)
  """

  require Logger

  @base_url "https://api.openalex.org"
  @per_topic 5
  @lookback_days 30

  @default_topics [
    "bovine mastitis treatment",
    "cattle lameness detection",
    "dairy cattle methane reduction",
    "cattle disease outbreak management",
    "rotational grazing pasture health"
  ]

  @doc "Fetches recent articles across all configured topics, deduplicated by DOI/id."
  def fetch_articles do
    results =
      topics()
      |> Enum.flat_map(&fetch_topic/1)
      |> Enum.uniq_by(& &1.url)

    {:ok, results}
  end

  @doc "Search OpenAlex for a single admin-supplied topic or prompt."
  def fetch_by_query(query, opts \\ []) when is_binary(query) do
    per_page = Keyword.get(opts, :per_page, 8)
    lookback = Keyword.get(opts, :lookback_days, 365)

    results =
      query
      |> fetch_topic(per_page: per_page, lookback_days: lookback)
      |> Enum.uniq_by(& &1.url)

    {:ok, results}
  end

  defp fetch_topic(topic, opts \\ []) do
    per_page = Keyword.get(opts, :per_page, @per_topic)
    lookback_days = Keyword.get(opts, :lookback_days, @lookback_days)
    from_date = Date.utc_today() |> Date.add(-lookback_days) |> Date.to_iso8601()

    params =
      [
        search: topic,
        filter: "from_publication_date:#{from_date},has_abstract:true",
        sort: "publication_date:desc",
        per_page: per_page
      ] ++ mailto_param()

    case Req.get("#{@base_url}/works", params: params, receive_timeout: 20_000, retry: false) do
      {:ok, %Req.Response{status: 200, body: %{"results" => works}}} when is_list(works) ->
        Enum.flat_map(works, &to_article/1)

      {:ok, %Req.Response{status: status}} ->
        Logger.warning("[OpenAlex] '#{topic}' returned status #{status}")
        []

      {:error, reason} ->
        Logger.warning("[OpenAlex] '#{topic}' request failed: #{inspect(reason)}")
        []
    end
  end

  defp to_article(work) do
    abstract = reconstruct_abstract(work["abstract_inverted_index"])

    if abstract == nil or work["display_name"] in [nil, ""] do
      []
    else
      [
        %{
          title: work["display_name"],
          authors: author_names(work),
          source: source_name(work),
          url: work["doi"] || work["id"],
          published_date: parse_date(work["publication_date"]),
          abstract: abstract
        }
      ]
    end
  end

  @doc """
  Rebuilds abstract text from OpenAlex's inverted index
  (`%{"word" => [positions]}`). Returns `nil` when absent or empty.
  """
  def reconstruct_abstract(index) when is_map(index) and map_size(index) > 0 do
    index
    |> Enum.flat_map(fn {word, positions} -> Enum.map(positions, &{&1, word}) end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map_join(" ", &elem(&1, 1))
  end

  def reconstruct_abstract(_), do: nil

  defp author_names(work) do
    work
    |> Map.get("authorships", [])
    |> Enum.map(&get_in(&1, ["author", "display_name"]))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      names -> names |> Enum.take(6) |> Enum.join(", ")
    end
  end

  defp source_name(work) do
    get_in(work, ["primary_location", "source", "display_name"]) || "OpenAlex"
  end

  defp parse_date(nil), do: nil

  defp parse_date(date_string) do
    case Date.from_iso8601(date_string) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp topics do
    Application.get_env(:livestok_os_ai, :research_topics, @default_topics)
  end

  @doc "Default automatic ingestion topics (livestock / pasture health)."
  def default_topics, do: @default_topics

  defp mailto_param do
    case Application.get_env(:livestok_os_ai, :openalex_mailto) do
      nil -> []
      mailto -> [mailto: mailto]
    end
  end
end

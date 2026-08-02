defmodule LivestokOs.AI.ResearchGaps do
  @moduledoc """
  Tracks questions the AI could not answer with farm database records.

  When the same topic recurs across farms, automatic research is triggered.
  """

  import Ecto.Query

  alias LivestokOs.Repo
  alias LivestokOs.AI.ResearchGap

  @default_min_count 3
  @default_window_days 14

  @doc "Log a knowledge gap from consult or agent when farm data was insufficient."
  def log_gap(farm_id, question, opts \\ []) when is_binary(question) do
    topic_key = normalize_topic(question)

    if topic_key == "" do
      :ok
    else
      case %ResearchGap{}
           |> ResearchGap.changeset(%{
             farm_id: farm_id,
             cow_id: Keyword.get(opts, :cow_id),
             question: String.slice(question, 0, 2000),
             topic_key: topic_key,
             source: Keyword.get(opts, :source, "consult")
           })
           |> Repo.insert() do
        {:ok, _gap} ->
          maybe_enqueue_gap_research(topic_key)
          :ok

        {:error, _} ->
          :ok
      end
    end
  end

  defp maybe_enqueue_gap_research(topic_key) do
    threshold = Application.get_env(:livestok_os_ai, :research_gap_threshold, 3)
    days = Application.get_env(:livestok_os_ai, :research_gap_window_days, 14)
    cutoff = DateTime.add(DateTime.utc_now(), -days * 86400, :second)

    count =
      Repo.one(
        from(g in ResearchGap,
          where: g.topic_key == ^topic_key and g.resolved == false and g.inserted_at >= ^cutoff,
          select: count(g.id)
        )
      ) || 0

    if count >= threshold do
      alias LivestokOs.AI.ResearchGapWorker
      %{topic_key: topic_key} |> ResearchGapWorker.new() |> Oban.insert()
    end

    :ok
  end

  @doc """
  Topics that recur often enough to warrant automatic research.
  Returns `[%{topic_key, count, farm_ids, sample_questions}]`.
  """
  def topics_needing_research(opts \\ []) do
    min_count = Keyword.get(opts, :min_count, @default_min_count)
    days = Keyword.get(opts, :days, @default_window_days)
    cutoff = DateTime.add(DateTime.utc_now(), -days * 86400, :second)

    from(g in ResearchGap,
      where: g.resolved == false and g.inserted_at >= ^cutoff,
      group_by: g.topic_key,
      having: count(g.id) >= ^min_count,
      select: {g.topic_key, count(g.id)}
    )
    |> Repo.all()
    |> Enum.map(fn {topic_key, count} ->
      rows =
        from(g in ResearchGap,
          where: g.topic_key == ^topic_key and g.resolved == false and g.inserted_at >= ^cutoff,
          order_by: [desc: g.inserted_at],
          limit: 10
        )
        |> Repo.all()

      %{
        topic_key: topic_key,
        count: count,
        farm_ids: rows |> Enum.map(& &1.farm_id) |> Enum.uniq(),
        sample_questions: rows |> Enum.map(& &1.question) |> Enum.uniq() |> Enum.take(5)
      }
    end)
    |> Enum.sort_by(& &1.count, :desc)
  end

  @doc "Mark gaps for a topic as resolved after a research paper is written."
  def resolve_topic(topic_key, article_id) do
    from(g in ResearchGap,
      where: g.topic_key == ^topic_key and g.resolved == false
    )
    |> Repo.update_all(set: [resolved: true, research_article_id: article_id, updated_at: DateTime.utc_now(:second)])
  end

  @doc "Consult hook — log when reply flagged insufficient farm data or LLM answered without farm records."
  def maybe_log_from_consult(farm_id, cow_id, question, reply, opts \\ []) do
    if gap_worthy?(question, reply, opts) do
      log_gap(farm_id, question, cow_id: cow_id, source: "consult")
    end

    :ok
  end

  @doc "Recent logged gaps (including below auto-research threshold)."
  def recent_gaps(limit \\ 15) do
    from(g in ResearchGap,
      where: g.resolved == false,
      order_by: [desc: g.inserted_at],
      limit: ^limit,
      select: %{
        id: g.id,
        farm_id: g.farm_id,
        topic_key: g.topic_key,
        question: g.question,
        source: g.source,
        inserted_at: g.inserted_at
      }
    )
    |> Repo.all()
  end

  defp gap_worthy?(question, reply, opts) do
    Map.get(reply, :insufficient_data) ||
      (substantive_question?(question) && lacks_farm_data?(reply, opts))
  end

  defp lacks_farm_data?(reply, opts) do
    case_events = Keyword.get(opts, :case_history_events, 0)
    classified = Keyword.get(opts, :classified, [])

    has_own =
      Enum.any?(classified, fn
        %{source_type: :cow_own_data} -> true
        _ -> false
      end)

    attributions = Map.get(reply, :attributions, [])

    has_attributed_own =
      Enum.any?(attributions, fn
        %{source_type: "cow_own_data", count: c} when is_integer(c) and c > 0 -> true
        _ -> false
      end)

    case_events == 0 and not has_own and not has_attributed_own
  end

  @doc "Agent hook — log when no tools ran on a substantive question."
  def maybe_log_from_agent(farm_id, question, actions) when is_list(actions) do
    if actions == [] and substantive_question?(question) do
      log_gap(farm_id, question, source: "agent")
    end

    :ok
  end

  defp substantive_question?(q) do
    q = String.trim(q)
    String.length(q) >= 12 and
      (String.contains?(q, "?") or
         String.match?(String.downcase(q), ~r/^(what|how|why|when|should|can|is|are|do|does)\b/))
  end

  defp normalize_topic(question) do
    stop =
      MapSet.new(
        ~w(the a an is are was were what how when why this that for and or but with from about our my farm cow)
      )

    question
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, " ")
    |> String.split(~r/\s+/, trim: true)
    |> Enum.reject(&(String.length(&1) < 3 or MapSet.member?(stop, &1)))
    |> Enum.take(6)
    |> Enum.join(" ")
  end
end

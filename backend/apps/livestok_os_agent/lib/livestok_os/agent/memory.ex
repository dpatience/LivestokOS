defmodule LivestokOs.Agent.Memory do
  @moduledoc """
  Durable per-farm memory for the Livestock AI.

  The agent records operational facts it learns ("the west trough leaks",
  "cow 302 was sold on 2026-07-20", "farmer prefers rotations on Mondays")
  and recalls them in later conversations — this is what makes the AI
  *farm-specific* rather than a generic assistant.

  Recall is semantic (pgvector cosine) when an embedding model is configured,
  with a keyword ILIKE fallback so memory still works offline.
  """

  import Ecto.Query, warn: false
  import Pgvector.Ecto.Query

  alias LivestokOs.Repo
  alias LivestokOs.Agent.Memory.FarmFact
  alias LivestokOs.AI.LLMConfig

  @recall_limit 8

  @doc "Stores a fact for the farm, embedding it when possible."
  def remember(farm_id, content, opts \\ []) do
    embedding =
      case maybe_embed(content) do
        {:ok, vector} -> vector
        _ -> nil
      end

    %FarmFact{}
    |> FarmFact.changeset(%{
      farm_id: farm_id,
      content: content,
      source: Keyword.get(opts, :source, "agent"),
      created_by_user_id: Keyword.get(opts, :user_id),
      metadata: Keyword.get(opts, :metadata, %{}),
      embedding: embedding
    })
    |> Repo.insert()
  end

  @doc """
  Recalls facts relevant to `query` (vector search when embeddings are
  available, keyword fallback otherwise). With `query: nil` returns the most
  recent facts.
  """
  def recall(farm_id, query \\ nil, limit \\ @recall_limit)

  def recall(farm_id, nil, limit) do
    from(f in FarmFact,
      where: f.farm_id == ^farm_id,
      order_by: [desc: f.inserted_at],
      limit: ^limit
    )
    |> Repo.all()
  end

  def recall(farm_id, query, limit) when is_binary(query) do
    case maybe_embed(query) do
      {:ok, embedding} -> vector_recall(farm_id, embedding, query, limit)
      _ -> keyword_recall(farm_id, query, limit)
    end
  end

  @doc "Deletes a fact (agent corrections / farmer cleanup)."
  def forget(farm_id, fact_id) do
    case Repo.get_by(FarmFact, id: fact_id, farm_id: farm_id) do
      nil -> {:error, :not_found}
      fact -> Repo.delete(fact)
    end
  end

  def list_facts(farm_id, opts \\ %{}) do
    import LivestokOs.Pagination

    from(f in FarmFact, where: f.farm_id == ^farm_id, order_by: [desc: f.inserted_at])
    |> paginate(opts)
    |> Repo.all()
  end

  # ── internals ─────────────────────────────────────────────────────────

  defp vector_recall(farm_id, embedding, query, limit) do
    vector_hits =
      from(f in FarmFact,
        where: f.farm_id == ^farm_id and not is_nil(f.embedding),
        order_by: cosine_distance(f.embedding, ^embedding),
        limit: ^limit
      )
      |> Repo.all()

    # Facts stored without embeddings (offline periods) still need a chance.
    (vector_hits ++ keyword_recall(farm_id, query, limit))
    |> Enum.uniq_by(& &1.id)
    |> Enum.take(limit)
  end

  defp keyword_recall(farm_id, query, limit) do
    terms =
      query
      |> String.downcase()
      |> String.split(~r/[^\w]+/u, trim: true)
      |> Enum.filter(&(String.length(&1) > 2))
      |> Enum.take(6)

    if terms == [] do
      recall(farm_id, nil, limit)
    else
      conditions =
        Enum.reduce(terms, false, fn term, acc ->
          dynamic([f], ^acc or ilike(f.content, ^"%#{term}%"))
        end)

      from(f in FarmFact,
        where: f.farm_id == ^farm_id,
        where: ^conditions,
        order_by: [desc: f.inserted_at],
        limit: ^limit
      )
      |> Repo.all()
    end
  end

  defp maybe_embed(text) do
    if LLMConfig.embeddings_available?() do
      llm_client().embed(text)
    else
      {:error, :not_configured}
    end
  end

  defp llm_client do
    Application.get_env(:livestok_os_ai, :llm_client, LivestokOs.AI.LLMClient)
  end
end

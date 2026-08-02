defmodule LivestokOs.AI.ResearchPaperStore do
  @moduledoc """
  Stores research paper bodies and farm context snapshots as files on disk.

  PostgreSQL holds metadata + embeddings only. Full markdown papers live under
  `priv/ai_research/papers/` (or `:research_papers_dir` config). Files are plain
  text for reading — never evaluated as code.
  """

  require Logger

  @default_excerpt 2400

  @doc "Root directory for paper markdown and JSON sidecars."
  def papers_root do
    Application.get_env(
      :livestok_os_ai,
      :research_papers_dir,
      Path.join(:code.priv_dir(:livestok_os_ai), "ai_research/papers")
    )
  end

  @doc """
  Writes a markdown paper file. Returns a path relative to `papers_root/0`.
  """
  def write_paper!(article_id, title, markdown, meta \\ %{}) when is_binary(markdown) do
    rel = relative_paper_path(article_id, title)
    abs = Path.join(papers_root(), rel)
    File.mkdir_p!(Path.dirname(abs))

    frontmatter =
      meta
      |> Map.merge(%{
        id: article_id,
        title: title,
        format: "markdown",
        stored_at: DateTime.utc_now(:second) |> DateTime.to_iso8601()
      })
      |> Jason.encode!()

    content =
      "---\n" <>
        frontmatter <>
        "\n---\n\n" <>
        String.trim(markdown) <>
        "\n"

    File.write!(abs, content)
    Logger.info("[ResearchPaperStore] Paper file → #{abs}")
    rel
  end

  @doc "Writes farm database snapshot as JSON sidecar. Returns relative path."
  def write_farm_context!(article_id, snapshot) when is_map(snapshot) do
    rel = relative_farm_path(article_id)
    abs = Path.join(papers_root(), rel)
    File.mkdir_p!(Path.dirname(abs))
    File.write!(abs, Jason.encode!(snapshot, pretty: true))
    Logger.info("[ResearchPaperStore] Farm context file → #{abs}")
    rel
  end

  @doc "Reads full markdown body (without YAML frontmatter)."
  def read_paper(nil), do: {:error, :no_path}

  def read_paper(relative_path) when is_binary(relative_path) do
    abs = resolve_path(relative_path)

    case File.read(abs) do
      {:ok, raw} -> {:ok, strip_frontmatter(raw)}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Bounded excerpt for AI retrieval prompts."
  def read_excerpt(relative_path, max_chars \\ @default_excerpt) do
    case read_paper(relative_path) do
      {:ok, body} -> {:ok, String.slice(body, 0, max_chars)}
      error -> error
    end
  end

  @doc "Reads farm context JSON sidecar."
  def read_farm_context(nil), do: nil

  def read_farm_context(relative_path) when is_binary(relative_path) do
    abs = resolve_path(relative_path)

    with {:ok, raw} <- File.read(abs),
         {:ok, map} <- Jason.decode(raw) do
      map
    else
      _ -> nil
    end
  end

  defp resolve_path(relative_path) do
    root = Path.expand(papers_root())
    abs = Path.expand(Path.join(root, relative_path))

    unless String.starts_with?(abs, root <> "/") or abs == root do
      raise ArgumentError, "invalid research paper path"
    end

    abs
  end

  defp relative_paper_path(id, title) do
    today = Date.utc_today()
    month = String.pad_leading("#{today.month}", 2, "0")
    "#{today.year}/#{month}/#{id}-#{slugify(title)}.md"
  end

  defp relative_farm_path(id) do
    today = Date.utc_today()
    month = String.pad_leading("#{today.month}", 2, "0")
    "#{today.year}/#{month}/#{id}-farm-context.json"
  end

  defp slugify(title) when is_binary(title) do
    slug =
      title
      |> String.downcase()
      |> String.replace(~r/[^\p{L}\p{N}]+/u, "-")
      |> String.trim("-")

    if slug == "", do: "paper", else: String.slice(slug, 0, 60)
  end

  defp slugify(_), do: "paper"

  defp strip_frontmatter(content) do
    content
    |> String.trim_leading()
    |> case do
      "---" <> rest ->
        case String.split(rest, "---", parts: 2) do
          [_yaml, body] -> String.trim(body)
          _ -> content
        end

      other ->
        other
    end
  end
end

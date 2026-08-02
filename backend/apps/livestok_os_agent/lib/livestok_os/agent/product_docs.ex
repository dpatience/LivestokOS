defmodule LivestokOs.Agent.ProductDocs do
  @moduledoc """
  Farmer-facing product documentation loaded from `priv/prompts/`.

  Used by `LivestokOs.Agent.Prompt` (always-on baseline + topic injection) and
  the `search_product_help` agent tool (on-demand lookup).
  """

  @how_to_dir "prompts/how_to"

  @topic_keywords %{
    "pair_devices.md" => ~w(
      pair pairing device collar necktag ear tag bolus gateway serial nfc qr
      scan register bind assign unbind retire iot chip deveui dev eui
    ),
    "device_types.md" => ~w(
      device type types hardware gps collar necktag ear tag bolus gateway
      codec lora collar rumen bolus gps difference compare
    ),
    "how_devices_work.md" => ~w(
      chip signal uplink lorawan lora gateway deveui serial identity
      auto provision auto-provision telemetry ingest bind unbound
      backend register how does device work expect
    ),
    "system_overview.md" => ~w(
      livestokos overview what is system app features navigation
      farm mode grazing zero-grazing how does work
    ),
    "getting_started.md" => ~w(
      start setup register login new farm first steps onboarding
      getting started begin
    ),
    "grazing_coach.md" => ~w(
      grazing coach rotation ndvi pasture move suggestion rest days
      biomass graze
    ),
    "reproduction.md" => ~w(
      reproduction gestation calving dry-off dry off breeding dairy
      pregnant pregnancy insemination ai milking lactation heat estrus
    ),
    "assign_cows_to_paddocks.md" => ~w(
      assign assignment paddock pasture move herd rotation grazing block
      draw boundary map assign animals
    ),
    "paddocks.md" => ~w(
      paddock paddocks ndvi map draw fence geofence rotate rotation graze
      resting recovering boundary hectares
    ),
    "satellite_ndvi.md" => ~w(
      satellite ndvi sentinel biomass pasture health imagery stale refresh
      sentinel hub copernicus vegetation index
    ),
    "livestock_ai.md" => ~w(
      ai livestock agent chat assistant ask help co-pilot worker tools
    ),
    "consult.md" => ~w(
      consult vet veterinary health diagnosis briefing animal cow symptom
      clinical record
    ),
    "alerts.md" => ~w(
      alert alerts resolve dismiss notification warning critical heat calving
      geofence device offline
    ),
    "herd_management.md" => ~w(
      herd animal cow register add tag name breed departed sold diary
      reproduction calving lactation
    ),
    "diary.md" => ~w(
      diary field note notes log logging observation handling health feed
      fence repro sync offline outbox journal record
    )
  }

  @doc "Short overview always included in the agent system prompt."
  def baseline do
    read_priv("prompts/baseline_product_knowledge.txt")
  end

  @doc "Returns up to `limit` how-to sections whose keywords match the user message."
  def relevant_topics(user_message, limit \\ 2) when is_binary(user_message) do
    terms = tokenize(user_message)

    @topic_keywords
    |> Enum.map(fn {file, keywords} ->
      score = Enum.count(keywords, &keyword_match?(&1, terms, user_message))
      {score, file}
    end)
    |> Enum.filter(fn {score, _} -> score > 0 end)
    |> Enum.sort_by(fn {score, _} -> score end, :desc)
    |> Enum.take(limit)
    |> Enum.map(fn {_, file} -> {file, read_priv(Path.join(@how_to_dir, file))} end)
    |> Enum.reject(fn {_, body} -> body == "" end)
  end

  @doc "Keyword search across all how-to docs for the `search_product_help` tool."
  def search(query, limit \\ 3) when is_binary(query) do
    terms = tokenize(query)

    how_to_files()
    |> Enum.map(fn file ->
      body = read_priv(Path.join(@how_to_dir, file))
      title = file |> Path.rootname() |> String.replace("_", " ")
      score = score_text(body, terms) + score_text(title, terms) * 2
      {score, title, body, file}
    end)
    |> Enum.filter(fn {score, _, _, _} -> score > 0 end)
    |> Enum.sort_by(fn {score, _, _, _} -> score end, :desc)
    |> Enum.take(limit)
    |> Enum.map(fn {_, title, body, file} ->
      %{topic: title, file: file, excerpt: excerpt(body, 1200)}
    end)
  end

  @doc false
  def how_to_files do
    case how_to_dir() do
      nil -> Map.keys(@topic_keywords)
      dir ->
        dir
        |> File.ls!()
        |> Enum.filter(&String.ends_with?(&1, ".md"))
        |> Enum.sort()
    end
  end

  defp how_to_dir do
    case priv_dir() do
      nil -> nil
      priv -> Path.join(priv, @how_to_dir)
    end
  end

  defp read_priv(relative) do
    case priv_dir() do
      nil -> ""
      priv ->
        path = Path.join(priv, relative)

        case File.read(path) do
          {:ok, content} -> String.trim(content)
          {:error, _} -> ""
        end
    end
  end

  defp priv_dir do
    case :code.priv_dir(:livestok_os_agent) do
      priv when is_list(priv) or is_binary(priv) -> to_string(priv)
      {:error, _} -> nil
    end
  end

  defp tokenize(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, " ")
    |> String.split(~r/\s+/, trim: true)
    |> Enum.reject(&(String.length(&1) < 3))
  end

  defp keyword_match?(keyword, terms, message) do
    keyword in terms or String.contains?(String.downcase(message), keyword)
  end

  defp score_text(text, terms) do
    down = String.downcase(text)
    Enum.count(terms, &String.contains?(down, &1))
  end

  defp excerpt(text, max) do
    if String.length(text) <= max, do: text, else: String.slice(text, 0, max) <> "…"
  end
end

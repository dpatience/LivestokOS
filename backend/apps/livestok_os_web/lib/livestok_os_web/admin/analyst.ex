defmodule LivestokOsWeb.Admin.Analyst do
  @moduledoc """
  Platform admin analyst — LLM summaries of farm AI usage or device health.

  Operates on pre-aggregated snapshots from `Admin.Analytics` so we never
  ship hundreds of audit rows to the model or the browser.
  """

  alias LivestokOs.AI.LLMConfig
  alias LivestokOsWeb.Admin.Analytics

  @valid_domains ~w(ai_usage devices ndvi)

  def analyze(params) do
    with {:ok, farm_id} <- parse_farm_id(params["farm_id"]),
         {:ok, domain} <- parse_domain(params["domain"]) do
      {from, to} = Analytics.parse_window(params)
      question = blank_to_nil(params["question"])

      context =
        case domain do
          "ai_usage" -> Analytics.ai_usage_summary(farm_id, from, to)
          "devices" -> Analytics.device_fleet_summary(farm_id)
          "ndvi" -> Analytics.ndvi_paddock_summary(farm_id, from, to)
        end

      case generate_analysis(domain, context, question) do
        {:ok, result} ->
          {:ok,
           %{
             analysis: result.analysis,
             llm_used: result.llm_used,
             llm_model: result.llm_model,
             llm_error: result.llm_error,
             domain: domain,
             farm_id: farm_id,
             window: Map.get(context, :window),
             snapshot: context
           }}

        error ->
          error
      end
    end
  end

  defp generate_analysis(domain, context, question) do
    prompt = build_prompt(domain, context, question)
    model = LLMConfig.thinking_model()

    if LLMConfig.chat_configured?() do
      case llm_client().chat_completion(prompt, max_tokens: 1800, model: model) do
        {:ok, text} when is_binary(text) and text != "" ->
          {:ok, %{analysis: String.trim(text), llm_used: true, llm_model: model, llm_error: nil}}

        {:ok, _} ->
          {:ok,
           %{
             analysis: fallback_analysis(context, domain),
             llm_used: false,
             llm_model: model,
             llm_error: "empty_response"
           }}

        {:error, reason} ->
          {:ok,
           %{
             analysis:
               fallback_analysis(context, domain) <>
                 "\n\n_(LLM error (#{model}): #{format_llm_error(reason)} — rule-based summary shown.)_",
             llm_used: false,
             llm_model: model,
             llm_error: format_llm_error(reason)
           }}
      end
    else
      {:ok,
       %{
         analysis:
           fallback_analysis(context, domain) <>
             "\n\n_(#{LLMConfig.consult_setup_hint()})_",
         llm_used: false,
         llm_model: nil,
         llm_error: "not_configured"
       }}
    end
  end

  defp format_llm_error({:api_error, status, body}) when is_map(body) do
    msg = get_in(body, ["error", "message"]) || inspect(body)
    "HTTP #{status}: #{msg}"
  end

  defp format_llm_error({:api_error, status, body}), do: "HTTP #{status}: #{inspect(body)}"
  defp format_llm_error(:llm_not_configured), do: "LLM not configured"
  defp format_llm_error(:llm_unavailable), do: "LLM unreachable (timeout)"
  defp format_llm_error(reason), do: inspect(reason)

  defp build_prompt(domain, context, question) do
    farm_name = get_in(context, [:farm, :name]) || "Farm ##{context[:farm_id]}"

    task =
      case question do
        nil ->
          "Summarize patterns, risks, and concrete remediation steps for a platform admin."

        q ->
          "Answer the admin's question using only the snapshot.\n\nAdmin question: #{q}"
      end

    domain_note =
      case domain do
        "ai_usage" ->
          "Focus on Livestock AI agent tool usage, failures, and vet-confirmed case memory in the time window."

        "devices" ->
          "Focus on IoT collar/gateway health: offline units, low battery, unpaired devices, and fleet reliability."

        "ndvi" ->
          "Focus on paddock NDVI biomass, satellite coverage gaps, rest/recovery, and grazing rotation readiness."
      end

    [
      %{
        role: :system,
        content: """
        You are the LivestokOS Platform Analyst — an admin-only assistant for Nyxarith operators.
        You never expose secrets or invent data. Use only the JSON snapshot provided.
        Write in clear markdown: short headings, bullet actions, severity labels where helpful.
        #{domain_note}
        """
      },
      %{
        role: :user,
        content: """
        Farm: #{farm_name}
        Domain: #{domain}

        Snapshot JSON:
        #{Jason.encode!(context)}

        #{task}
        """
      }
    ]
  end

  defp fallback_analysis(%{agent_actions: actions, confirmed_cases: cases} = ctx, "ai_usage") do
    window = format_window(ctx[:window])

    """
    ## AI usage summary (#{window})

    - **Agent tool calls:** #{actions.total} across #{actions.conversations} conversations
    - **Failures:** #{Map.get(actions.by_status, "error", 0)}
    - **Write/destructive tiers:** #{Map.get(actions.by_tier, "write", 0)} write · #{Map.get(actions.by_tier, "destructive", 0)} destructive
    - **Confirmed vet cases in window:** #{cases.total}

    ### Top tools
    #{format_top_tools(actions.top_tools)}

    ### Suggested follow-ups
    - Review failed tool runs in Audit & Security if failures > 0
    - Spot-check farms with high destructive-tier usage
    - Confirm new case memory entries match clinical expectations
    """
  end

  defp fallback_analysis(%{counts: counts, problems: problems}, "devices") do
    """
    ## Device fleet summary

    - **Total devices:** #{counts.total} (#{counts.online} online · #{counts.offline} offline)
    - **Low battery (<30%):** #{counts.low_battery}
    - **Unpaired:** #{counts.unpaired}
    - **Gateways:** #{counts.gateways} (#{counts.gateways_offline} need attention)

    ### Problem devices (#{length(problems)} shown, max 20)
    #{format_problems(problems)}

    ### Suggested follow-ups
    - Replace or recharge collars with low battery
    - Pair unassigned devices or retire unused stock
    - Verify gateway connectivity for offline farms
    """
  end

  defp fallback_analysis(%{counts: counts, problems: problems, window: window}, "ndvi") do
    period = format_window(window)
    by_health = counts.by_health

    """
    ## Paddock NDVI summary (#{period})

    - **Paddocks:** #{counts.paddocks_total} (#{counts.with_current_ndvi} with current NDVI)
    - **Readings in window:** #{counts.readings_in_window}
    - **Stale current readings:** #{counts.stale_current}
    - **Farm average NDVI:** #{counts.farm_avg_ndvi || "—"}
    - **Health mix:** #{by_health.healthy} healthy · #{by_health.moderate} moderate · #{by_health.sparse} sparse · #{by_health.bare} bare

    ### Flagged paddocks (#{length(problems)} shown, max 20)
    #{format_paddock_problems(problems)}

    ### Suggested follow-ups
    - Refresh satellite NDVI for paddocks with stale or missing readings
    - Prioritize rotation into paddocks with healthy biomass (NDVI ≥ 0.6)
    - Hold grazing on sparse/bare blocks until recovery
    """
  end

  defp format_paddock_problems([]), do: "_No flagged paddocks._"

  defp format_paddock_problems(problems) do
    problems
    |> Enum.map(fn p ->
      score =
        case p.current_ndvi do
          %{score: s} -> Float.round(s, 2)
          _ -> "—"
        end

      "- **#{p.name}** (NDVI #{score}, #{p.cow_count} head) — #{Enum.join(p.flags, ", ")}"
    end)
    |> Enum.join("\n")
  end

  defp format_window(nil), do: "selected window"

  defp format_window(%{from: from, to: to}) do
    "#{Calendar.strftime(from, "%Y-%m-%d %H:%M")} → #{Calendar.strftime(to, "%Y-%m-%d %H:%M")} UTC"
  end

  defp format_top_tools([]), do: "_No tool activity in this window._"

  defp format_top_tools(tools) do
    tools
    |> Enum.map(fn %{tool: t, count: c} -> "- #{t}: #{c}" end)
    |> Enum.join("\n")
  end

  defp format_problems([]), do: "_No flagged devices._"

  defp format_problems(problems) do
    problems
    |> Enum.map(fn p ->
      "- **#{p.serial}** (#{Enum.join(p.reasons, ", ")})#{battery_suffix(p.battery_level)}"
    end)
    |> Enum.join("\n")
  end

  defp battery_suffix(nil), do: ""
  defp battery_suffix(bat), do: " · #{round(bat)}% battery"

  defp parse_farm_id(nil), do: {:error, :farm_id_required}

  defp parse_farm_id(id) when is_integer(id), do: {:ok, id}

  defp parse_farm_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, _} -> {:ok, n}
      :error -> {:error, :invalid_farm_id}
    end
  end

  defp parse_domain(domain) when domain in @valid_domains, do: {:ok, domain}

  defp parse_domain(domain) when is_binary(domain) do
    if domain in @valid_domains, do: {:ok, domain}, else: {:error, :invalid_domain}
  end

  defp parse_domain(_), do: {:error, :invalid_domain}

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(s) when is_binary(s), do: String.trim(s)

  defp llm_client do
    Application.get_env(:livestok_os_ai, :llm_client, LivestokOs.AI.LLMClient)
  end
end

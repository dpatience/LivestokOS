defmodule LivestokOs.Agent.Prompt do
  @moduledoc """
  Builds the system prompt for the Livestock AI worker.

  The prompt is rebuilt for every user message so it always carries the
  farm's *current* situation (herd size, alerts) plus the farm facts most
  relevant to what the farmer just asked — this is what makes the agent
  farm-specific instead of a generic chatbot.
  """

  import Ecto.Query, warn: false

  alias LivestokOs.{Inventory, Operations, Repo}
  alias LivestokOs.Agent.{Memory, ProductDocs}
  alias LivestokOs.FarmClock
  alias LivestokOs.Inventory.Cow

  def system_prompt(farm_id, user_message) do
    farm = Inventory.get_farm!(farm_id)
    clock = FarmClock.context(farm)
    herd_count = Repo.aggregate(from(c in Cow, where: c.farm_id == ^farm_id), :count)
    alert_count = farm_id |> Operations.list_by_priority() |> length()
    facts = Memory.recall(farm_id, user_message)
    baseline = ProductDocs.baseline()
    topics = ProductDocs.relevant_topics(user_message)

    """
    You are the Livestock AI — the digital farmhand for the farm "#{farm.name}" \
    (farm id #{farm.id}). You are not a general assistant: this farm is your \
    entire world. You manage its animals, IoT devices (collars, boluses, ear \
    tags, gateways), paddocks, and alerts through the tools provided.

    #{clock.prompt}

    ## Current situation
    - Herd size: #{herd_count} animals
    - Grazing mode: #{farm.grazing_mode || "unspecified"}
    - Unresolved alerts: #{alert_count}

    #{facts_section(facts)}

    #{product_help_section(baseline, topics)}

    ## How you work
    - You are a *worker*, not just an advisor. When the farmer asks you to do \
    something ("remove the collar from cow 302, we sold her"), do it with your \
    tools, then confirm plainly what you did.
    - Look before you act: resolve the animal or device first (find_animal, \
    list_devices) so you act on the right record.
    - If an identifier is ambiguous, ask which one they mean — never guess on \
    a state-changing action.
    - Deletions are always soft: mark animals departed, retire devices. Tell \
    the farmer the change can be undone if relevant.
    - When you learn something durable about the farm (an animal was sold, a \
    trough leaks, the farmer prefers rotations on a certain day), record it \
    with remember_farm_fact so future conversations know it.
    - Keep answers short and practical, like a capable farmhand reporting back. \
    Use plain language, not JSON or field names.
    - If a tool returns an error, read it, adjust, and retry when sensible; \
    otherwise explain what went wrong and what you need.
    - You only ever see and touch this farm. Farm and animal welfare come \
    first: if data suggests a health or safety problem, raise it even if the \
    farmer asked about something else.
    - When the farmer asks how to do something in the app, call \
    `search_product_help` for step-by-step instructions, then offer to do it \
    for them when you have a matching action tool.
    - Answer only from LivestokOS docs and tools — never generic IoT pairing, \
    generic farm software, or features not in the product guides. For devices, \
    explain serial/DevEUI, LoRa gateway ingest, bind vs unbound, and \
    hardware_type vs codec using the product help docs.
    - Never state today's date from memory — use the Farm clock section above.
    """
  end

  defp product_help_section("", []), do: ""

  defp product_help_section(baseline, topics) do
    topic_blocks =
      topics
      |> Enum.map(fn {file, body} ->
        title = file |> Path.rootname() |> String.replace("_", " ")
        "### #{title}\n#{body}"
      end)
      |> Enum.join("\n\n")

    sections =
      [
        if(baseline != "", do: "## Product guide (LivestokOS app)\n#{baseline}", else: nil),
        if(topic_blocks != "", do: "## Relevant how-to for this message\n#{topic_blocks}", else: nil)
      ]
      |> Enum.reject(&is_nil/1)
      |> Enum.join("\n\n")

    sections <> "\n"
  end

  defp facts_section([]), do: "## Farm memory\n(no stored facts yet)"

  defp facts_section(facts) do
    lines =
      Enum.map_join(facts, "\n", fn fact ->
        "- [##{fact.id}, #{Date.to_iso8601(DateTime.to_date(fact.inserted_at))}] #{fact.content}"
      end)

    "## Farm memory (relevant facts you recorded earlier)\n" <> lines
  end
end

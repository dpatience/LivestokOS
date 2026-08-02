defmodule LivestokOs.Agent.Tool do
  @moduledoc """
  One capability of the Livestock AI worker.

  ## Safety tiers

  - `:read` — pure lookups; executed silently.
  - `:write` — reversible state changes (create/update/bind/rotate/alert);
    executed and audited.
  - `:destructive` — removals from active operation (retire device, mark
    animal departed). Always implemented as soft-deletes with an undo path,
    never hard `DELETE`s; audited.

  The handler receives `(arguments_map, scope)` where `scope` is
  `%{farm_id: id, user_id: id, role: role}` derived from the authenticated
  user's JWT — the agent has exactly the same reach as the person driving it.
  """

  @enforce_keys [:name, :description, :tier, :parameters, :handler]
  defstruct [:name, :description, :tier, :parameters, :handler]

  @type t :: %__MODULE__{
          name: String.t(),
          description: String.t(),
          tier: :read | :write | :destructive,
          parameters: map(),
          handler: (map(), map() -> {:ok, term()} | {:error, term()})
        }

  @doc "LLM-facing spec (OpenAI/Anthropic-neutral)."
  def spec(%__MODULE__{} = tool) do
    %{name: tool.name, description: tool.description, parameters: tool.parameters}
  end
end

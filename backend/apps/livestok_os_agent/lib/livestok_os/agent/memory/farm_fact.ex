defmodule LivestokOs.Agent.Memory.FarmFact do
  @moduledoc "A durable fact in the farm's long-term memory."
  use Ecto.Schema
  import Ecto.Changeset

  schema "farm_facts" do
    field :farm_id, :id
    field :content, :string
    field :source, :string, default: "agent"
    field :created_by_user_id, :id
    field :metadata, :map, default: %{}
    field :embedding, Pgvector.Ecto.Vector

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(fact, attrs) do
    fact
    |> cast(attrs, [:farm_id, :content, :source, :created_by_user_id, :metadata, :embedding])
    |> validate_required([:farm_id, :content, :source])
    |> validate_inclusion(:source, ~w(agent user system))
  end
end

defmodule LivestokOs.AI.ResearchGap do
  @moduledoc "Logged AI question that could not be answered with farm-specific database records."
  use Ecto.Schema
  import Ecto.Changeset

  schema "research_gaps" do
    field :question, :string
    field :topic_key, :string
    field :source, :string, default: "consult"
    field :resolved, :boolean, default: false

    belongs_to :farm, LivestokOs.Inventory.Farm
    belongs_to :cow, LivestokOs.Inventory.Cow
    belongs_to :research_article, LivestokOs.AI.ResearchArticle

    timestamps(type: :utc_datetime)
  end

  def changeset(gap, attrs) do
    gap
    |> cast(attrs, [:farm_id, :cow_id, :question, :topic_key, :source, :resolved, :research_article_id])
    |> validate_required([:farm_id, :question, :topic_key, :source])
  end
end

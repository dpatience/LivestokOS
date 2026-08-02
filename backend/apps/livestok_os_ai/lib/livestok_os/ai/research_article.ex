defmodule LivestokOs.AI.ResearchArticle do
  @moduledoc """
  Schema for ingested veterinary research articles.

  `abstract_summary` contains a short generated summary (NOT full verbatim
  article text) to respect copyright and keep prompt sizes manageable.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "research_articles" do
    field :title, :string
    field :authors, :string
    field :source, :string
    field :url, :string
    field :published_date, :date
    field :abstract_summary, :string
    field :paper_body, :string
    field :paper_path, :string
    field :farm_data_path, :string
    field :ingestion_mode, :string, default: "automatic"
    field :topic, :string
    field :sources, {:array, :map}, default: []
    field :farm_data_snapshot, :map
    field :trigger_reason, :string, default: "automatic_scheduled"
    field :embedding, Pgvector.Ecto.Vector

    belongs_to :farm, LivestokOs.Inventory.Farm

    timestamps(type: :utc_datetime)
  end

  @modes ~w(automatic manual)
  @trigger_reasons ~w(automatic_scheduled automatic_gap manual)

  @doc false
  def changeset(article, attrs) do
    article
    |> cast(attrs, [
      :title,
      :authors,
      :source,
      :url,
      :published_date,
      :abstract_summary,
      :paper_body,
      :paper_path,
      :farm_data_path,
      :ingestion_mode,
      :topic,
      :sources,
      :farm_id,
      :farm_data_snapshot,
      :trigger_reason,
      :embedding
    ])
    |> validate_required([:title])
    |> validate_inclusion(:ingestion_mode, @modes)
    |> validate_inclusion(:trigger_reason, @trigger_reasons)
  end
end

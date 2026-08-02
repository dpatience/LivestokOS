defmodule LivestokOs.Repo.Migrations.AddResearchArticleMetadata do
  use Ecto.Migration

  def change do
    alter table(:research_articles) do
      add :ingestion_mode, :string, null: false, default: "automatic"
      add :topic, :string
      add :paper_body, :text
      add :sources, :jsonb, null: false, default: "[]"
    end

    create index(:research_articles, [:ingestion_mode])
  end
end

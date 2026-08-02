defmodule LivestokOs.Repo.Migrations.ResearchGapsAndFarmContext do
  use Ecto.Migration

  def change do
    create table(:research_gaps) do
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :cow_id, references(:cows, on_delete: :nilify_all)
      add :question, :text, null: false
      add :topic_key, :string, null: false
      add :source, :string, null: false, default: "consult"
      add :resolved, :boolean, null: false, default: false
      add :research_article_id, references(:research_articles, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:research_gaps, [:topic_key, :resolved])
    create index(:research_gaps, [:farm_id, :inserted_at])

    alter table(:research_articles) do
      add :farm_id, references(:farms, on_delete: :nilify_all)
      add :farm_data_snapshot, :jsonb
      add :trigger_reason, :string, null: false, default: "automatic_scheduled"
    end

    create index(:research_articles, [:farm_id])
    create index(:research_articles, [:trigger_reason])
  end
end

defmodule LivestokOs.Repo.Migrations.ResearchPaperFiles do
  use Ecto.Migration

  def change do
    alter table(:research_articles) do
      add :paper_path, :string
      add :farm_data_path, :string
    end

    create index(:research_articles, [:paper_path])
  end
end

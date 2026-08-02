defmodule LivestokOs.Repo.Migrations.CreateAgentTables do
  @moduledoc """
  Phase 2 — Livestock AI agent.

  - `agent_actions`: audit trail of every tool the agent executed (who asked,
    which farm, which tool, arguments, result, safety tier).
  - `farm_facts`: durable per-farm memory the agent writes and retrieves
    (pgvector embedding for semantic recall; keyword fallback without it).
  """
  use Ecto.Migration

  def up do
    create table(:agent_actions) do
      add :conversation_id, :string, null: false
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :nilify_all)
      add :tool_name, :string, null: false
      add :tier, :string, null: false, default: "read"
      add :arguments, :map, default: %{}
      add :result, :map, default: %{}
      add :status, :string, null: false, default: "ok"

      timestamps(type: :utc_datetime)
    end

    create index(:agent_actions, [:farm_id, :inserted_at])
    create index(:agent_actions, [:conversation_id])

    create table(:farm_facts) do
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :content, :text, null: false
      add :source, :string, null: false, default: "agent"
      add :created_by_user_id, references(:users, on_delete: :nilify_all)
      add :metadata, :map, default: %{}

      timestamps(type: :utc_datetime)
    end

    execute "ALTER TABLE farm_facts ADD COLUMN embedding vector(1536)"

    create index(:farm_facts, [:farm_id])

    execute """
    CREATE INDEX farm_facts_embedding_idx
    ON farm_facts USING hnsw (embedding vector_cosine_ops)
    """
  end

  def down do
    drop table(:farm_facts)
    drop table(:agent_actions)
  end
end

defmodule LivestokOs.Repo.Migrations.CreateDiaryEntries do
  use Ecto.Migration

  def change do
    create table(:diary_entries) do
      add :category, :string, null: false
      add :note, :text, null: false
      add :recorded_at, :utc_datetime, null: false
      add :client_id, :string
      add :cow_id, references(:cows, on_delete: :nilify_all)
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:diary_entries, [:farm_id])
    create index(:diary_entries, [:cow_id])
    create index(:diary_entries, [:farm_id, :recorded_at])

    create unique_index(:diary_entries, [:farm_id, :client_id],
             where: "client_id IS NOT NULL",
             name: :diary_entries_farm_client_id_index
           )
  end
end

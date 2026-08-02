defmodule LivestokOs.Repo.Migrations.AddAssignedPaddockToCows do
  use Ecto.Migration

  def change do
    alter table(:cows) do
      add :assigned_paddock_id, references(:geofences, on_delete: :nilify_all)
    end

    create index(:cows, [:assigned_paddock_id])
  end
end

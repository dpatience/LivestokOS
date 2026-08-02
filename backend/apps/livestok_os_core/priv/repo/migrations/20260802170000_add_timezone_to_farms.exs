defmodule LivestokOs.Repo.Migrations.AddTimezoneToFarms do
  use Ecto.Migration

  def change do
    alter table(:farms) do
      add :timezone, :string, null: false, default: "UTC"
    end
  end
end

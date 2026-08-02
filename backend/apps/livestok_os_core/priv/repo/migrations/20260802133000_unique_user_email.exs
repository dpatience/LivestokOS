defmodule LivestokOs.Repo.Migrations.UniqueUserEmail do
  use Ecto.Migration

  def up do
    # Keep the newest account when the same email was registered more than once.
    execute """
    DELETE FROM users
    WHERE id NOT IN (
      SELECT MAX(id)
      FROM users
      GROUP BY lower(email)
    )
    """

    create unique_index(:users, ["lower(email)"], name: :users_email_lower_index)
  end

  def down do
    drop_if_exists index(:users, ["lower(email)"], name: :users_email_lower_index)
  end
end

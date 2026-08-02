defmodule LivestokOs.Repo.Migrations.CreateBillingAndSupport do
  use Ecto.Migration

  def change do
    create table(:billing_plans) do
      add :key, :string, null: false
      add :name, :string, null: false
      add :description, :text
      add :price_cents, :integer, null: false
      add :interval, :string, null: false, default: "month"
      add :currency, :string, null: false, default: "usd"
      add :max_cows, :integer
      add :max_devices, :integer
      add :active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:billing_plans, [:key])

    create table(:billing_accounts) do
      add :farm_id, references(:farms, on_delete: :delete_all), null: false
      add :plan_key, :string, null: false
      add :status, :string, null: false, default: "trialing"
      add :billing_email, :string
      add :currency, :string, null: false, default: "usd"
      add :mrr_cents, :integer, null: false, default: 0
      add :open_invoice_count, :integer, null: false, default: 0
      add :current_period_end, :utc_datetime
      add :trial_end, :utc_datetime
      add :stripe_customer_id, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:billing_accounts, [:farm_id])
    create index(:billing_accounts, [:status])
    create index(:billing_accounts, [:plan_key])
    create index(:billing_accounts, [:mrr_cents])

    create table(:billing_invoices) do
      add :billing_account_id, references(:billing_accounts, on_delete: :delete_all), null: false
      add :number, :string, null: false
      add :status, :string, null: false, default: "open"
      add :amount_due_cents, :integer, null: false, default: 0
      add :amount_paid_cents, :integer, null: false, default: 0
      add :currency, :string, null: false, default: "usd"
      add :period_start, :utc_datetime
      add :period_end, :utc_datetime
      add :paid_at, :utc_datetime
      add :hosted_url, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:billing_invoices, [:number])
    create index(:billing_invoices, [:billing_account_id, :inserted_at])

    create table(:support_tickets) do
      add :public_number, :string, null: false
      add :farm_id, references(:farms, on_delete: :nilify_all)
      add :created_by_user_id, references(:users, on_delete: :nilify_all)
      add :assigned_to_user_id, references(:users, on_delete: :nilify_all)
      add :subject, :string, null: false
      add :status, :string, null: false, default: "open"
      add :priority, :string, null: false, default: "normal"
      add :category, :string, null: false, default: "general"
      add :message_count, :integer, null: false, default: 0
      add :last_message_at, :utc_datetime
      add :first_response_at, :utc_datetime
      add :resolved_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:support_tickets, [:public_number])
    create index(:support_tickets, [:status, :last_message_at])
    create index(:support_tickets, [:farm_id])
    create index(:support_tickets, [:assigned_to_user_id, :status])
    create index(:support_tickets, [:priority])

    create table(:support_messages) do
      add :ticket_id, references(:support_tickets, on_delete: :delete_all), null: false
      add :author_user_id, references(:users, on_delete: :nilify_all)
      add :body, :text, null: false
      add :is_internal, :boolean, null: false, default: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:support_messages, [:ticket_id, :inserted_at])
  end
end

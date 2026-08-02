defmodule LivestokOs.Billing.Account do
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Billing.Invoice
  alias LivestokOs.Inventory.Farm

  @statuses ~w(trialing active past_due canceled)

  schema "billing_accounts" do
    field :plan_key, :string
    field :status, :string, default: "trialing"
    field :billing_email, :string
    field :currency, :string, default: "usd"
    field :mrr_cents, :integer, default: 0
    field :open_invoice_count, :integer, default: 0
    field :current_period_end, :utc_datetime
    field :trial_end, :utc_datetime
    field :stripe_customer_id, :string

    belongs_to :farm, Farm
    has_many :invoices, Invoice, foreign_key: :billing_account_id

    timestamps(type: :utc_datetime)
  end

  def changeset(account, attrs) do
    account
    |> cast(attrs, [
      :farm_id,
      :plan_key,
      :status,
      :billing_email,
      :currency,
      :mrr_cents,
      :open_invoice_count,
      :current_period_end,
      :trial_end,
      :stripe_customer_id
    ])
    |> validate_required([:farm_id, :plan_key, :status])
    |> validate_inclusion(:status, @statuses)
    |> unique_constraint(:farm_id)
  end
end

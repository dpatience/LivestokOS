defmodule LivestokOs.Billing.Invoice do
  use Ecto.Schema
  import Ecto.Changeset

  alias LivestokOs.Billing.Account

  @statuses ~w(draft open paid void uncollectible)

  schema "billing_invoices" do
    field :number, :string
    field :status, :string, default: "open"
    field :amount_due_cents, :integer, default: 0
    field :amount_paid_cents, :integer, default: 0
    field :currency, :string, default: "usd"
    field :period_start, :utc_datetime
    field :period_end, :utc_datetime
    field :paid_at, :utc_datetime
    field :hosted_url, :string

    belongs_to :billing_account, Account

    timestamps(type: :utc_datetime)
  end

  def changeset(invoice, attrs) do
    invoice
    |> cast(attrs, [
      :billing_account_id,
      :number,
      :status,
      :amount_due_cents,
      :amount_paid_cents,
      :currency,
      :period_start,
      :period_end,
      :paid_at,
      :hosted_url
    ])
    |> validate_required([:billing_account_id, :number, :status])
    |> validate_inclusion(:status, @statuses)
    |> unique_constraint(:number)
  end
end

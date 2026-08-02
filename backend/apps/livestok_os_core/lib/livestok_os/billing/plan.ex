defmodule LivestokOs.Billing.Plan do
  use Ecto.Schema
  import Ecto.Changeset

  schema "billing_plans" do
    field :key, :string
    field :name, :string
    field :description, :string
    field :price_cents, :integer
    field :interval, :string, default: "month"
    field :currency, :string, default: "usd"
    field :max_cows, :integer
    field :max_devices, :integer
    field :active, :boolean, default: true

    timestamps(type: :utc_datetime)
  end

  def changeset(plan, attrs) do
    plan
    |> cast(attrs, [:key, :name, :description, :price_cents, :interval, :currency, :max_cows, :max_devices, :active])
    |> validate_required([:key, :name, :price_cents])
    |> unique_constraint(:key)
  end
end

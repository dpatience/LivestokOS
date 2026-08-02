defmodule LivestokOs.Billing do
  @moduledoc """
  Platform billing — plans, farm accounts, invoices.
  Denormalized MRR and open-invoice counts keep admin list views cheap.
  """

  import Ecto.Query

  alias LivestokOs.AdminCache
  alias LivestokOs.Billing.{Account, Invoice, Plan}
  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Repo

  @default_plans [
    %{
      key: "starter",
      name: "Starter",
      description: "Small herds up to 50 cows, core telemetry and alerts.",
      price_cents: 4900,
      max_cows: 50,
      max_devices: 60
    },
    %{
      key: "growth",
      name: "Growth",
      description: "Mid-size farms with AI consult, NDVI, and device fleet.",
      price_cents: 14_900,
      max_cows: 250,
      max_devices: 300
    },
    %{
      key: "enterprise",
      name: "Enterprise",
      description: "Unlimited scale, priority support, custom integrations.",
      price_cents: 49_900,
      max_cows: nil,
      max_devices: nil
    }
  ]

  def ensure_default_plans! do
    Enum.each(@default_plans, fn attrs ->
      case Repo.get_by(Plan, key: attrs.key) do
        %Plan{} ->
          :ok

        nil ->
          %Plan{} |> Plan.changeset(attrs) |> Repo.insert!()
      end
    end)
  end

  def summary do
    AdminCache.fetch(:billing_summary, fn ->
      by_status =
        from(a in Account, group_by: a.status, select: {a.status, count(a.id)})
        |> Repo.all()
        |> Map.new()

      by_plan =
        from(a in Account,
          where: a.status in ["active", "trialing", "past_due"],
          group_by: a.plan_key,
          select: {a.plan_key, count(a.id), sum(a.mrr_cents)}
        )
        |> Repo.all()
        |> Enum.map(fn {plan_key, count, mrr} ->
          %{plan_key: plan_key, count: count, mrr_cents: mrr || 0}
        end)

      mrr_cents =
        Repo.one(from(a in Account, where: a.status in ["active", "trialing"], select: sum(a.mrr_cents))) ||
          0

      open_invoices =
        Repo.one(from(i in Invoice, where: i.status == "open", select: count(i.id))) || 0

      farms_without_billing =
        Repo.one(
          from(f in Farm,
            left_join: a in Account,
            on: a.farm_id == f.id,
            where: is_nil(a.id),
            select: count(f.id)
          )
        ) || 0

      %{
        mrr_cents: mrr_cents,
        arr_cents: mrr_cents * 12,
        active_tenants: Map.get(by_status, "active", 0),
        trialing: Map.get(by_status, "trialing", 0),
        past_due: Map.get(by_status, "past_due", 0),
        canceled: Map.get(by_status, "canceled", 0),
        open_invoices: open_invoices,
        farms_without_billing: farms_without_billing,
        by_plan: by_plan
      }
    end)
  end

  def list_accounts(opts \\ []) do
    limit = min(max(opts[:limit] || 50, 1), 200)
    cursor = opts[:cursor]
    status = opts[:status]
    plan = opts[:plan]

    base =
      from(a in Account,
        join: f in Farm,
        on: f.id == a.farm_id,
        order_by: [desc: a.updated_at, desc: a.id]
      )

    base =
      if status && status != "" do
        from([a, f] in base, where: a.status == ^status)
      else
        base
      end

    base =
      if plan && plan != "" do
        from([a, f] in base, where: a.plan_key == ^plan)
      else
        base
      end

    base =
      if cursor do
        from([a, f] in base, where: a.id < ^cursor)
      else
        base
      end

    query =
      from([a, f] in base,
        limit: ^limit,
        select: %{
          id: a.id,
          farm_id: a.farm_id,
          farm_name: f.name,
          plan_key: a.plan_key,
          status: a.status,
          billing_email: a.billing_email,
          currency: a.currency,
          mrr_cents: a.mrr_cents,
          open_invoice_count: a.open_invoice_count,
          current_period_end: a.current_period_end,
          trial_end: a.trial_end,
          updated_at: a.updated_at
        }
      )

    rows = Repo.all(query)
    next_cursor = if length(rows) == limit, do: List.last(rows).id, else: nil
    {rows, next_cursor}
  end

  def get_account!(farm_id) do
    account =
      from(a in Account,
        join: f in Farm,
        on: f.id == a.farm_id,
        where: a.farm_id == ^farm_id,
        select: %{
          id: a.id,
          farm_id: a.farm_id,
          farm_name: f.name,
          plan_key: a.plan_key,
          status: a.status,
          billing_email: a.billing_email,
          currency: a.currency,
          mrr_cents: a.mrr_cents,
          open_invoice_count: a.open_invoice_count,
          current_period_end: a.current_period_end,
          trial_end: a.trial_end,
          stripe_customer_id: a.stripe_customer_id,
          updated_at: a.updated_at,
          inserted_at: a.inserted_at
        }
      )
      |> Repo.one!()

    plan = Repo.get_by(Plan, key: account.plan_key)
    Map.put(account, :plan, plan && serialize_plan(plan))
  end

  def list_invoices(farm_id, opts \\ []) do
    limit = min(max(opts[:limit] || 24, 1), 100)
    cursor = opts[:cursor]

    account = Repo.get_by!(Account, farm_id: farm_id)

    query =
      from(i in Invoice,
        where: i.billing_account_id == ^account.id,
        order_by: [desc: i.inserted_at, desc: i.id],
        limit: ^limit
      )

    query =
      if cursor do
        from(i in query, where: i.id < ^cursor)
      else
        query
      end

    rows =
      query
      |> Repo.all()
      |> Enum.map(&serialize_invoice/1)

    next_cursor = if length(rows) == limit, do: List.last(rows).id, else: nil
    {rows, next_cursor}
  end

  def upsert_account_for_farm!(farm_id, attrs \\ %{}) do
    plan_key = Map.get(attrs, :plan_key, "starter")
    plan = Repo.get_by!(Plan, key: plan_key)
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    attrs =
      Map.merge(
        %{
          farm_id: farm_id,
          plan_key: plan_key,
          status: "trialing",
          mrr_cents: plan.price_cents,
          trial_end: DateTime.add(now, 14, :day),
          current_period_end: DateTime.add(now, 30, :day)
        },
        attrs
      )

    case Repo.get_by(Account, farm_id: farm_id) do
      %Account{} = account ->
        account |> Account.changeset(attrs) |> Repo.update!()

      nil ->
        %Account{} |> Account.changeset(attrs) |> Repo.insert!()
    end
    |> tap(fn _ -> AdminCache.bust_billing() end)
  end

  def update_account!(%Account{} = account, attrs) do
    account
    |> Account.changeset(attrs)
    |> Repo.update!()
    |> tap(fn _ -> AdminCache.bust_billing() end)
  end

  def create_invoice!(account_id, attrs) do
    result =
      %Invoice{}
      |> Invoice.changeset(Map.put(attrs, :billing_account_id, account_id))
      |> Repo.insert!()

    refresh_open_invoice_count!(account_id)
    AdminCache.bust_billing()
    result
  end

  def refresh_open_invoice_count!(account_id) do
    count =
      Repo.one(
        from(i in Invoice,
          where: i.billing_account_id == ^account_id and i.status == "open",
          select: count(i.id)
        )
      ) || 0

    account = Repo.get!(Account, account_id)

    account
    |> Account.changeset(%{open_invoice_count: count})
    |> Repo.update!()
  end

  defp serialize_plan(plan) do
    %{
      key: plan.key,
      name: plan.name,
      price_cents: plan.price_cents,
      interval: plan.interval,
      currency: plan.currency
    }
  end

  defp serialize_invoice(invoice) do
    %{
      id: invoice.id,
      number: invoice.number,
      status: invoice.status,
      amount_due_cents: invoice.amount_due_cents,
      amount_paid_cents: invoice.amount_paid_cents,
      currency: invoice.currency,
      period_start: invoice.period_start,
      period_end: invoice.period_end,
      paid_at: invoice.paid_at,
      hosted_url: invoice.hosted_url,
      inserted_at: invoice.inserted_at
    }
  end
end

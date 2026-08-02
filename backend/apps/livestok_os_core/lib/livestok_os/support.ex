defmodule LivestokOs.Support do
  @moduledoc """
  Platform support desk — tickets and messages with denormalized inbox fields.
  """

  import Ecto.Query

  alias LivestokOs.AdminCache
  alias LivestokOs.Inventory.Farm
  alias LivestokOs.Repo
  alias LivestokOs.Support.{Message, Ticket}
  alias LivestokOs.User

  def summary do
    AdminCache.fetch(:support_summary, fn ->
      open = count_by_status("open")
      pending = count_by_status("pending")
      resolved = count_by_status("resolved")
      closed = count_by_status("closed")

      unassigned =
        Repo.one(
          from(t in Ticket,
            where: t.status in ["open", "pending"] and is_nil(t.assigned_to_user_id),
            select: count(t.id)
          )
        ) || 0

      urgent_open =
        Repo.one(
          from(t in Ticket,
            where: t.status in ["open", "pending"] and t.priority == "urgent",
            select: count(t.id)
          )
        ) || 0

      avg_first_response_hours = avg_first_response_hours()

      %{
        open: open,
        pending: pending,
        resolved: resolved,
        closed: closed,
        unassigned: unassigned,
        urgent_open: urgent_open,
        avg_first_response_hours: avg_first_response_hours
      }
    end)
  end

  def list_tickets(opts \\ []) do
    limit = min(max(opts[:limit] || 50, 1), 200)
    cursor = opts[:cursor]
    status = opts[:status]
    priority = opts[:priority]
    farm_id = opts[:farm_id]
    assigned_to = opts[:assigned_to]

    query =
      from(t in Ticket,
        left_join: f in Farm,
        on: f.id == t.farm_id,
        left_join: u in User,
        on: u.id == t.assigned_to_user_id,
        order_by: [desc: t.last_message_at, desc: t.id],
        limit: ^limit,
        select: %{
          id: t.id,
          public_number: t.public_number,
          subject: t.subject,
          status: t.status,
          priority: t.priority,
          category: t.category,
          farm_id: t.farm_id,
          farm_name: f.name,
          assigned_to_user_id: t.assigned_to_user_id,
          assigned_to_name: u.name,
          message_count: t.message_count,
          last_message_at: t.last_message_at,
          inserted_at: t.inserted_at
        }
      )

    query = filter_ticket_query(query, status, priority, farm_id, assigned_to)

    query =
      if cursor do
        from([t, _f, _u] in query, where: t.id < ^cursor)
      else
        query
      end

    rows = Repo.all(query)
    next_cursor = if length(rows) == limit, do: List.last(rows).id, else: nil
    {rows, next_cursor}
  end

  def get_ticket!(id) do
    ticket =
      from(t in Ticket,
        left_join: f in Farm,
        on: f.id == t.farm_id,
        left_join: cu in User,
        on: cu.id == t.created_by_user_id,
        left_join: au in User,
        on: au.id == t.assigned_to_user_id,
        where: t.id == ^id,
        select: %{
          id: t.id,
          public_number: t.public_number,
          subject: t.subject,
          status: t.status,
          priority: t.priority,
          category: t.category,
          farm_id: t.farm_id,
          farm_name: f.name,
          created_by_user_id: t.created_by_user_id,
          created_by_name: cu.name,
          created_by_email: cu.email,
          assigned_to_user_id: t.assigned_to_user_id,
          assigned_to_name: au.name,
          message_count: t.message_count,
          last_message_at: t.last_message_at,
          first_response_at: t.first_response_at,
          resolved_at: t.resolved_at,
          inserted_at: t.inserted_at,
          updated_at: t.updated_at
        }
      )
      |> Repo.one!()

    {messages, _} = list_messages(id, limit: 100)
    Map.put(ticket, :messages, messages)
  end

  def list_messages(ticket_id, opts \\ []) do
    limit = min(max(opts[:limit] || 50, 1), 200)
    before_id = opts[:before_id]

    query =
      from(m in Message,
        left_join: u in User,
        on: u.id == m.author_user_id,
        where: m.ticket_id == ^ticket_id,
        order_by: [desc: m.id],
        limit: ^limit,
        select: %{
          id: m.id,
          body: m.body,
          is_internal: m.is_internal,
          author_user_id: m.author_user_id,
          author_name: u.name,
          author_email: u.email,
          inserted_at: m.inserted_at
        }
      )

    query =
      if before_id do
        from(m in query, where: m.id < ^before_id)
      else
        query
      end

    rows = Repo.all(query) |> Enum.reverse()
    next_before = if length(rows) == limit, do: List.first(rows).id, else: nil
    {rows, next_before}
  end

  def create_ticket!(attrs, initial_message_body) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    public_number = next_public_number()
    author_user_id = Map.get(attrs, :author_user_id) || Map.get(attrs, "author_user_id")

    ticket_attrs =
      attrs
      |> Map.drop([:author_user_id, "author_user_id"])
      |> Map.merge(%{
        public_number: public_number,
        message_count: 1,
        last_message_at: now
      })

    {:ok, ticket} =
      Repo.transaction(fn ->
        ticket =
          %Ticket{}
          |> Ticket.changeset(ticket_attrs)
          |> Repo.insert!()

        %Message{}
        |> Message.changeset(%{
          ticket_id: ticket.id,
          author_user_id: author_user_id,
          body: initial_message_body,
          is_internal: false
        })
        |> Repo.insert!()

        ticket
      end)

    AdminCache.bust_support()
    ticket
  end

  def add_message!(ticket_or_id, author_user_id, body, is_internal \\ false) do
    ticket = if is_integer(ticket_or_id), do: Repo.get!(Ticket, ticket_or_id), else: ticket_or_id
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    message =
      %Message{}
      |> Message.changeset(%{
        ticket_id: ticket.id,
        author_user_id: author_user_id,
        body: body,
        is_internal: is_internal
      })
      |> Repo.insert!()

    first_response_at =
      if is_nil(ticket.first_response_at) and not is_internal and author_user_id do
        now
      else
        ticket.first_response_at
      end

    ticket
    |> Ticket.changeset(%{
      message_count: ticket.message_count + 1,
      last_message_at: now,
      first_response_at: first_response_at,
      status: if(ticket.status == "closed", do: "open", else: ticket.status)
    })
    |> Repo.update!()

    AdminCache.bust_support()
    message
  end

  def update_ticket!(ticket_id, attrs) do
    ticket = Repo.get!(Ticket, ticket_id)
    attrs = maybe_set_resolved_at(ticket, attrs)

    ticket
    |> Ticket.changeset(attrs)
    |> Repo.update!()
    |> tap(fn _ -> AdminCache.bust_support() end)
  end

  defp maybe_set_resolved_at(ticket, %{"status" => status} = attrs) when status in ["resolved", "closed"] do
    if ticket.resolved_at, do: attrs, else: Map.put(attrs, :resolved_at, DateTime.utc_now(:second))
  end

  defp maybe_set_resolved_at(_ticket, attrs), do: attrs

  defp filter_ticket_query(query, status, priority, farm_id, assigned_to) do
    query
    |> maybe_where_status(status)
    |> maybe_where_priority(priority)
    |> maybe_where_farm(farm_id)
    |> maybe_where_assigned(assigned_to)
  end

  defp maybe_where_status(query, status) when status in [nil, ""], do: query
  defp maybe_where_status(query, status), do: from([t, _f, _u] in query, where: t.status == ^status)

  defp maybe_where_priority(query, priority) when priority in [nil, ""], do: query

  defp maybe_where_priority(query, priority),
    do: from([t, _f, _u] in query, where: t.priority == ^priority)

  defp maybe_where_farm(query, farm_id) when farm_id in [nil, ""], do: query

  defp maybe_where_farm(query, farm_id),
    do: from([t, _f, _u] in query, where: t.farm_id == ^farm_id)

  defp maybe_where_assigned(query, "unassigned"), do: from([t, _f, _u] in query, where: is_nil(t.assigned_to_user_id))

  defp maybe_where_assigned(query, assigned_to) when assigned_to in [nil, ""], do: query

  defp maybe_where_assigned(query, assigned_to),
    do: from([t, _f, _u] in query, where: t.assigned_to_user_id == ^assigned_to)

  defp count_by_status(status) do
    Repo.one(from(t in Ticket, where: t.status == ^status, select: count(t.id))) || 0
  end

  defp avg_first_response_hours do
    case Repo.one(
           from(t in Ticket,
             where: not is_nil(t.first_response_at),
             select:
               avg(
                 fragment(
                   "EXTRACT(EPOCH FROM (? - ?)) / 3600.0",
                   t.first_response_at,
                   t.inserted_at
                 )
               )
           )
         ) do
      nil -> nil
      hours when is_number(hours) -> Float.round(hours, 1)
      %Decimal{} = d -> d |> Decimal.to_float() |> Float.round(1)
    end
  end

  defp next_public_number do
    max_num =
      Repo.one(
        from(t in Ticket,
          select: max(fragment("CAST(SUBSTRING(? FROM 5) AS INTEGER)", t.public_number))
        )
      ) || 1000

    "TKT-#{max_num + 1}"
  end
end

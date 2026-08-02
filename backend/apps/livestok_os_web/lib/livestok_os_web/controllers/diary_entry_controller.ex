defmodule LivestokOsWeb.DiaryEntryController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Diary
  alias LivestokOs.Operations.DiaryEntry

  action_fallback LivestokOsWeb.FallbackController

  def index(conn, params) do
    farm_id = conn.assigns[:current_farm_id]
    cow_id = parse_int(params["cow_id"])

    entries = Diary.list_entries(farm_id, cow_id: cow_id, limit: parse_int(params["limit"]) || 100)
    render(conn, :index, diary_entries: entries)
  end

  def create(conn, %{"diary_entry" => entry_params}) do
    farm_id = conn.assigns[:current_farm_id]
    user = Guardian.Plug.current_resource(conn)

    entry_params =
      entry_params
      |> Map.put("farm_id", farm_id)
      |> Map.put("user_id", user.id)

    with {:ok, %DiaryEntry{} = entry} <- Diary.create_entry(entry_params) do
      conn
      |> put_status(:created)
      |> render(:show, diary_entry: entry)
    end
  end

  def sync(conn, %{"entries" => entries}) when is_list(entries) do
    farm_id = conn.assigns[:current_farm_id]
    user = Guardian.Plug.current_resource(conn)

    results = Diary.sync_entries(farm_id, user.id, entries)

    synced =
      Enum.flat_map(results, fn
        {:ok, entry} -> [entry]
        _ -> []
      end)

    render(conn, :index, diary_entries: synced)
  end

  def sync(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: "Expected { \"entries\": [ ... ] }"})
  end

  defp parse_int(nil), do: nil
  defp parse_int(id) when is_integer(id), do: id

  defp parse_int(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, _} -> n
      :error -> nil
    end
  end
end

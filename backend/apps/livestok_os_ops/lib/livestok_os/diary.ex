defmodule LivestokOs.Diary do
  @moduledoc """
  Field diary entries — farmer observations logged from the paddock (online or offline sync).
  """

  import Ecto.Query, warn: false
  alias LivestokOs.Repo
  alias LivestokOs.Operations.DiaryEntry

  def list_entries(farm_id, opts \\ %{}) do
    limit = opts[:limit] || 100

    DiaryEntry
    |> where([d], d.farm_id == ^farm_id)
    |> maybe_filter_cow(opts[:cow_id])
    |> order_by([d], desc: d.recorded_at, desc: d.id)
    |> limit(^limit)
    |> Repo.all()
    |> Repo.preload(:cow)
  end

  def get_entry!(id), do: Repo.get!(DiaryEntry, id) |> Repo.preload(:cow)

  def get_by_client_id(farm_id, client_id) when is_binary(client_id) do
    Repo.get_by(DiaryEntry, farm_id: farm_id, client_id: client_id)
  end

  def create_entry(attrs) do
    attrs = normalize_attrs(attrs)

    %DiaryEntry{}
    |> DiaryEntry.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Idempotent sync from the farm PWA outbox. Skips entries whose `client_id`
  already exists for this farm.
  """
  def sync_entries(farm_id, user_id, entries) when is_list(entries) do
    Enum.map(entries, fn raw ->
      attrs =
        raw
        |> Map.put("farm_id", farm_id)
        |> Map.put("user_id", user_id)
        |> normalize_attrs()

      case attrs["client_id"] && get_by_client_id(farm_id, attrs["client_id"]) do
        %DiaryEntry{} = existing ->
          {:ok, existing}

        _ ->
          create_entry(attrs)
      end
    end)
  end

  defp maybe_filter_cow(query, nil), do: query

  defp maybe_filter_cow(query, cow_id) do
    where(query, [d], d.cow_id == ^cow_id)
  end

  defp normalize_attrs(attrs) when is_map(attrs) do
    attrs
    |> stringify_keys()
    |> Map.update("category", "note", &DiaryEntry.normalize_category/1)
    |> Map.update("recorded_at", DateTime.utc_now(), &parse_time/1)
  end

  defp stringify_keys(%{} = map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {k, v}
    end)
  end

  defp parse_time(%DateTime{} = dt), do: DateTime.truncate(dt, :second)

  defp parse_time(iso) when is_binary(iso) do
    case DateTime.from_iso8601(iso) do
      {:ok, dt, _} -> DateTime.truncate(dt, :second)
      _ -> DateTime.utc_now() |> DateTime.truncate(:second)
    end
  end

  defp parse_time(_), do: DateTime.utc_now() |> DateTime.truncate(:second)
end

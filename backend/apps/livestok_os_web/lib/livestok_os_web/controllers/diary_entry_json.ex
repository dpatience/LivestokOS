defmodule LivestokOsWeb.DiaryEntryJSON do
  alias LivestokOs.Operations.DiaryEntry

  def index(%{diary_entries: entries}) do
    %{data: for(e <- entries, do: data(e))}
  end

  def show(%{diary_entry: entry}) do
    %{data: data(entry)}
  end

  defp data(%DiaryEntry{} = e) do
    %{
      id: e.id,
      farm_id: e.farm_id,
      cow_id: e.cow_id,
      cow_tag: cow_tag(e),
      category: e.category,
      category_label: DiaryEntry.display_category(e.category),
      note: e.note,
      recorded_at: e.recorded_at,
      client_id: e.client_id,
      user_id: e.user_id,
      inserted_at: e.inserted_at
    }
  end

  defp cow_tag(%DiaryEntry{cow: %{tag_id: tag}}) when is_binary(tag), do: tag
  defp cow_tag(_), do: nil
end

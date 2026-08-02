defmodule LivestokOs.DiaryTest do
  use ExUnit.Case, async: false

  alias LivestokOs.{Diary, Inventory, Repo}
  alias LivestokOs.Operations.DiaryEntry

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    {:ok, farm} = Inventory.create_farm(%{name: "Diary Farm", location: "Field"})
    {:ok, cow} =
      Inventory.create_cow(%{
        tag_id: "77",
        name: "Dotty",
        breed: "Friesian",
        birth_date: ~D[2021-01-01],
        status: "active",
        farm_id: farm.id
      })

    %{farm: farm, cow: cow}
  end

  test "create_entry stores note with category", %{farm: farm, cow: cow} do
    assert {:ok, %DiaryEntry{} = entry} =
             Diary.create_entry(%{
               "farm_id" => farm.id,
               "cow_id" => cow.id,
               "category" => "health",
               "note" => "Limping on left hind",
               "recorded_at" => DateTime.utc_now()
             })

    assert entry.note =~ "Limping"
    assert entry.category == "health"
  end

  test "sync_entries is idempotent by client_id", %{farm: farm} do
    client_id = "d-test-1"

    payload = [
      %{
        "client_id" => client_id,
        "category" => "note",
        "note" => "Fence fixed",
        "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }
    ]

    [first] = Diary.sync_entries(farm.id, nil, payload)
    assert {:ok, _} = first
    [second] = Diary.sync_entries(farm.id, nil, payload)
    assert {:ok, entry2} = second
    assert {:ok, entry1} = first
    assert entry1.id == entry2.id
  end

  test "list_entries filters by cow", %{farm: farm, cow: cow} do
    {:ok, _} =
      Diary.create_entry(%{
        "farm_id" => farm.id,
        "cow_id" => cow.id,
        "category" => "feed",
        "note" => "Mineral block",
        "recorded_at" => DateTime.utc_now()
      })

    {:ok, _} =
      Diary.create_entry(%{
        "farm_id" => farm.id,
        "category" => "fence",
        "note" => "Gate latch",
        "recorded_at" => DateTime.utc_now()
      })

    assert length(Diary.list_entries(farm.id, cow_id: cow.id)) == 1
    assert length(Diary.list_entries(farm.id)) == 2
  end
end

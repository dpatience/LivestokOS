defmodule LivestokOsWeb.PaddockControllerTest do
  use LivestokOsWeb.ConnCase

  alias LivestokOs.Infrastructure
  alias LivestokOs.Inventory
  alias LivestokOs.Inventory.Cow

  @geofence_attrs %{
    "name" => "Test Paddock",
    "enforcement_scope" => "keep_in",
    "is_active" => true,
    "geometry" => %{
      "type" => "polygon",
      "coordinates" => [
        [30.0, -1.95],
        [30.01, -1.95],
        [30.01, -1.94],
        [30.0, -1.94],
        [30.0, -1.95]
      ]
    }
  }

  setup %{conn: conn} do
    conn = conn |> put_req_header("accept", "application/json") |> authenticate()
    user = LivestokOs.Accounts.get_user_by_email("test@livestok.os")
    farm_id = user.farm_id

    {:ok, paddock} =
      Infrastructure.create_geofence(Map.put(@geofence_attrs, "farm_id", farm_id))

    {:ok, cow} =
      Inventory.create_cow(%{
        tag_id: "T-#{System.unique_integer()}",
        name: "Bessie",
        breed: "Friesian",
        birth_date: ~D[2024-01-01],
        status: "active",
        farm_id: farm_id
      })

    {:ok, conn: conn, farm_id: farm_id, paddock: paddock, cow: cow}
  end

  test "overview includes ndvi after refresh", %{conn: conn, paddock: paddock} do
    refresh_conn = post(conn, ~p"/api/paddocks/refresh_ndvi")
    body = json_response(refresh_conn, 200)["data"]
    assert body["fetched"] >= 1

    overview = get(conn, ~p"/api/paddocks/overview") |> json_response(200)
    match = Enum.find(overview["data"], &(&1["id"] == paddock.id))
    assert match["ndvi"]["score"] != nil
    assert is_binary(match["ndvi"]["health"])
  end

  test "refresh_ndvi returns per-paddock results", %{conn: conn, paddock: paddock} do
    conn = post(conn, ~p"/api/paddocks/refresh_ndvi")
    results = json_response(conn, 200)["data"]["results"]
    match = Enum.find(results, &(&1["paddock_id"] == paddock.id))
    assert match["status"] == "ok"
    assert is_number(match["ndvi_score"])
  end

  test "creates geofence paddock", %{conn: conn} do
    conn =
      post(conn, ~p"/api/geofences", %{
        geofence: Map.put(@geofence_attrs, "name", "New Block")
      })

    assert %{"id" => _} = json_response(conn, 201)["data"]
  end

  test "updates geofence name", %{conn: conn, paddock: paddock} do
    conn = put(conn, ~p"/api/geofences/#{paddock.id}", geofence: %{"name" => "Renamed Block"})
    assert json_response(conn, 200)["data"]["name"] == "Renamed Block"
  end

  test "assigns cows to paddock", %{conn: conn, paddock: paddock, cow: %Cow{id: cow_id}} do
    conn =
      post(conn, ~p"/api/paddocks/#{paddock.id}/assign", %{
        assignment: %{cow_ids: [cow_id]}
      })

    assert json_response(conn, 200)["data"]["cow_ids"] == [cow_id]

    overview_conn = get(conn, ~p"/api/paddocks/overview")
    paddocks = json_response(overview_conn, 200)["data"]
    match = Enum.find(paddocks, &(&1["id"] == paddock.id))
    assert match["cow_count"] == 1
    assert match["cow_ids"] == [cow_id]
  end

  test "assign moves cow from one paddock to another", %{
    conn: conn,
    paddock: paddock_a,
    cow: %Cow{id: cow_id},
    farm_id: farm_id
  } do
    {:ok, paddock_b} =
      Infrastructure.create_geofence(
        Map.merge(@geofence_attrs, %{
          "farm_id" => farm_id,
          "name" => "Block B"
        })
      )

    post(conn, ~p"/api/paddocks/#{paddock_a.id}/assign", assignment: %{cow_ids: [cow_id]})

    overview_a = get(conn, ~p"/api/paddocks/overview") |> json_response(200)
    match_a = Enum.find(overview_a["data"], &(&1["id"] == paddock_a.id))
    assert match_a["cow_count"] == 1

    post(conn, ~p"/api/paddocks/#{paddock_b.id}/assign", assignment: %{cow_ids: [cow_id]})

    overview = get(conn, ~p"/api/paddocks/overview") |> json_response(200)
    a = Enum.find(overview["data"], &(&1["id"] == paddock_a.id))
    b = Enum.find(overview["data"], &(&1["id"] == paddock_b.id))
    assert a["cow_count"] == 0
    assert b["cow_count"] == 1
    assert b["cow_ids"] == [cow_id]
  end

  test "rotate works after manual assignment", %{
    conn: conn,
    paddock: from_paddock,
    cow: %Cow{id: cow_id},
    farm_id: farm_id
  } do
    {:ok, to_paddock} =
      Infrastructure.create_geofence(
        Map.merge(@geofence_attrs, %{
          "farm_id" => farm_id,
          "name" => "Target Paddock"
        })
      )

    post(conn, ~p"/api/paddocks/#{from_paddock.id}/assign", assignment: %{cow_ids: [cow_id]})

    conn =
      post(conn, ~p"/api/paddocks/#{from_paddock.id}/rotate", %{
        rotation: %{target_paddock_id: to_paddock.id}
      })

    assert json_response(conn, 201)["data"]["cows_rotated"] == 1
  end
end

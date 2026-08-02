defmodule LivestokOsWeb.AdminControllerTest do
  use LivestokOsWeb.ConnCase

  import LivestokOs.InventoryFixtures

  setup %{conn: conn} do
    {:ok, conn: conn |> put_req_header("accept", "application/json") |> authenticate_admin()}
  end

  describe "GET /api/admin/farms" do
    test "returns farms with aggregate stats for super_admin", %{conn: conn} do
      farm = farm_fixture()

      conn = get(conn, ~p"/api/admin/farms")
      assert %{"data" => farms} = json_response(conn, 200)
      assert Enum.any?(farms, fn f -> f["id"] == farm.id end)

      row = Enum.find(farms, &(&1["id"] == farm.id))
      assert row["name"] == farm.name
      assert is_integer(row["cows_total"])
      assert is_integer(row["users_total"])
      assert is_integer(row["devices_total"])
      assert is_integer(row["unresolved_alerts"])
    end

    test "forbidden for farm_owner", %{conn: conn} do
      conn =
        conn
        |> recycle()
        |> put_req_header("accept", "application/json")
        |> authenticate()

      conn = get(conn, ~p"/api/admin/farms")
      assert json_response(conn, 403)["error"] =~ "admin"
    end
  end

  describe "GET /api/admin/farms/:farm_id" do
    test "returns a single farm", %{conn: conn} do
      farm = farm_fixture()

      conn = get(conn, ~p"/api/admin/farms/#{farm.id}")
      assert %{"data" => row} = json_response(conn, 200)
      assert row["id"] == farm.id
      assert row["timezone"] == "UTC"
    end
  end
end

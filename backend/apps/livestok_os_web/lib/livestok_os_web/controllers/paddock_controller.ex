defmodule LivestokOsWeb.PaddockController do
  use LivestokOsWeb, :controller

  alias LivestokOs.Paddocks
  alias LivestokOs.Satellite.NdviReadings

  action_fallback LivestokOsWeb.FallbackController

  @doc "GET /api/paddocks/overview — paddocks with NDVI health and cow counts"
  def overview(conn, _params) do
    farm_id = conn.assigns[:current_farm_id]

    if is_nil(farm_id) do
      conn |> put_status(:bad_request) |> json(%{error: "farm_id required"})
    else
      json(conn, %{data: Paddocks.overview(farm_id)})
    end
  end

  @doc "POST /api/paddocks/refresh_ndvi — fetch satellite NDVI for all farm paddocks now"
  def refresh_ndvi(conn, _params) do
    farm_id = conn.assigns[:current_farm_id]

    if is_nil(farm_id) do
      conn |> put_status(:bad_request) |> json(%{error: "farm_id required"})
    else
      case NdviReadings.refresh_farm_ndvi(farm_id) do
        {:ok, results} ->
          ok = Enum.count(results, &(&1.status == "ok"))

          json(conn, %{
            data: %{
              fetched: ok,
              total: length(results),
              results: results
            }
          })

        {:error, :feature_disabled} ->
          conn
          |> put_status(:unprocessable_entity)
          |> json(%{error: "Satellite NDVI is not enabled for this farm mode"})
      end
    end
  end

  @doc "POST /api/paddocks/:id/rotate — manual herd rotation to another paddock"
  def rotate(conn, %{"id" => from_id, "rotation" => %{"target_paddock_id" => to_id}}) do
    farm_id = conn.assigns[:current_farm_id]
    from_id = parse_id(from_id)
    to_id = parse_id(to_id)

    case Paddocks.rotate_herd(farm_id, from_id, to_id) do
      {:ok, result} ->
        conn |> put_status(:created) |> json(%{data: result})

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "Paddock not found"})

      {:error, :same_paddock} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "Source and target paddock must differ"})

      {:error, :no_cows_in_paddock} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "No cows assigned or with GPS inside the source paddock"})
    end
  end

  @doc "POST /api/paddocks/:id/assign — manually assign cows to a paddock"
  def assign(conn, %{"id" => paddock_id, "assignment" => %{"cow_ids" => cow_ids}})
      when is_list(cow_ids) do
    farm_id = conn.assigns[:current_farm_id]

    case Paddocks.assign_cows(farm_id, parse_id(paddock_id), cow_ids) do
      {:ok, result} ->
        conn |> put_status(:ok) |> json(%{data: result})

      {:error, :not_found} ->
        conn |> put_status(:not_found) |> json(%{error: "Paddock not found"})

      {:error, :invalid_cows} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{error: "One or more cows were not found on this farm"})
    end
  end

  def assign(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{error: "Expected assignment.cow_ids as a list of cow ids"})
  end

  defp parse_id(id) when is_integer(id), do: id
  defp parse_id(id) when is_binary(id), do: String.to_integer(id)
end

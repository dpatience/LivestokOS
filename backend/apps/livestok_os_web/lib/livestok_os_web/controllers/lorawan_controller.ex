defmodule LivestokOsWeb.LorawanController do
  use LivestokOsWeb, :controller

  alias LivestokOs.{Gateways, LoRaWAN.Gateway}

  action_fallback LivestokOsWeb.FallbackController

  @doc """
  POST /api/lorawan/ingest — receive LoRaWAN gateway payloads.

  The gateway must authenticate with its per-gateway token, supplied either
  as `Authorization: Bearer <token>` or the `x-gateway-token` header. The EUI
  in the token's gateway must match the payload's `gateway_eui`.
  """
  def ingest(conn, payload) do
    token = extract_token(conn)

    with {:ok, gateway} <- Gateways.authenticate(payload["gateway_eui"], token),
         {:ok, result} <-
           Gateway.ingest_payload(Map.put(payload, "gateway_eui", gateway.gateway_eui)) do
      conn |> put_status(:accepted) |> json(%{data: result})
    else
      {:error, :missing_gateway_eui} ->
        conn |> put_status(:bad_request) |> json(%{error: "Missing gateway_eui"})

      {:error, err} when err in [:missing_token, :invalid_token, :token_not_set] ->
        conn |> put_status(:unauthorized) |> json(%{error: "Gateway authentication failed"})

      {:error, :unknown_gateway} ->
        conn |> put_status(:not_found) |> json(%{error: "Unknown gateway"})

      {:error, reason} ->
        conn |> put_status(:unprocessable_entity) |> json(%{error: inspect(reason)})
    end
  end

  defp extract_token(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token | _] ->
        token

      _ ->
        case get_req_header(conn, "x-gateway-token") do
          [token | _] -> token
          _ -> nil
        end
    end
  end
end

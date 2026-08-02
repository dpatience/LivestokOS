defmodule LivestokOsWeb.Plugs.ClientApp do
  @moduledoc """
  Tags API requests with the calling frontend (`farm` or `admin`).

  Reads `X-Livestok-Client` from the browser (set by herd-oracle-nexus) or
  infers from the CORS `Origin` port in development. Stored on
  `conn.assigns[:client_app]` for logging and future policy checks.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    assign(conn, :client_app, resolve_client(conn))
  end

  defp resolve_client(conn) do
    case get_req_header(conn, "x-livestok-client") do
      [app | _] when app in ["farm", "admin"] ->
        app

      _ ->
        infer_from_origin(conn)
    end
  end

  defp infer_from_origin(conn) do
    case get_req_header(conn, "origin") do
      [origin | _] ->
        cond do
          String.contains?(origin, ":5174") or String.contains?(origin, ":4174") -> "admin"
          String.contains?(origin, ":5173") or String.contains?(origin, ":4173") -> "farm"
          true -> "unknown"
        end

      _ ->
        "unknown"
    end
  end
end

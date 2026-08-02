defmodule LivestokOsWeb.UserSocket do
  @moduledoc """
  Authenticated websocket entry point.

  Clients connect with their JWT: `/socket/websocket?token=<jwt>`. The same
  Guardian token used for the REST API authenticates the socket, and the
  user's farm scope travels with the socket assigns.
  """
  use Phoenix.Socket

  channel "agent:*", LivestokOsWeb.AgentChannel
  channel "farm:*", LivestokOsWeb.FarmChannel

  @impl true
  def connect(%{"token" => token}, socket, _connect_info) do
    case LivestokOs.Guardian.resource_from_token(token) do
      {:ok, user, _claims} ->
        {:ok, assign(socket, user_id: user.id, farm_id: user.farm_id, role: user.role)}

      {:error, _reason} ->
        :error
    end
  end

  def connect(_params, _socket, _connect_info), do: :error

  @impl true
  def id(socket), do: "user_socket:#{socket.assigns.user_id}"
end

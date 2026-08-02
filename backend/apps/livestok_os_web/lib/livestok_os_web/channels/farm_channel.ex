defmodule LivestokOsWeb.FarmChannel do
  @moduledoc """
  Live farm event feed.

  Join `"farm:<farm_id>"` (own farm only, unless super admin) to receive:

  - `"alert_created"` — every new alert, as it happens
  - `"cow_update"` — digital-twin behavior transitions (subscribe to a cow
    by pushing `"watch_cow"` with `%{"cow_id" => id}`)
  """
  use Phoenix.Channel

  alias LivestokOsWeb.AlertJSON

  @impl true
  def join("farm:" <> farm_id_str, _params, socket) do
    farm_id = String.to_integer(farm_id_str)

    if socket.assigns.role == "super_admin" or socket.assigns.farm_id == farm_id do
      Phoenix.PubSub.subscribe(LivestokOs.PubSub, "farm:#{farm_id}")
      {:ok, socket}
    else
      {:error, %{reason: "You can only join your own farm's feed"}}
    end
  end

  @impl true
  def handle_in("watch_cow", %{"cow_id" => cow_id}, socket) do
    Phoenix.PubSub.subscribe(LivestokOs.PubSub, "cow:#{cow_id}")
    {:reply, {:ok, %{watching: cow_id}}, socket}
  end

  @impl true
  def handle_info({:alert_created, alert}, socket) do
    push(socket, "alert_created", AlertJSON.data(alert))
    {:noreply, socket}
  end

  def handle_info({:cow_update, snapshot}, socket) do
    push(socket, "cow_update", snapshot)
    {:noreply, socket}
  end
end

defmodule LivestokOs.GatewaysTest do
  use LivestokOs.DataCase, async: true

  alias LivestokOs.Gateways

  setup do
    {:ok, farm} = LivestokOs.Inventory.create_farm(%{name: "Gateway Farm", location: "Testville"})
    %{farm: farm}
  end

  test "provision issues a plaintext token once and stores only its hash", %{farm: farm} do
    assert {:ok, gateway, token} =
             Gateways.provision(%{"gateway_eui" => "GW-0001", "farm_id" => farm.id})

    assert is_binary(token) and byte_size(token) > 20
    assert gateway.auth_token_hash != nil
    refute gateway.auth_token_hash == token
  end

  test "authenticate accepts the correct token", %{farm: farm} do
    {:ok, _gateway, token} =
      Gateways.provision(%{"gateway_eui" => "GW-0002", "farm_id" => farm.id})

    assert {:ok, gateway} = Gateways.authenticate("GW-0002", token)
    assert gateway.gateway_eui == "GW-0002"
  end

  test "authenticate rejects a wrong token", %{farm: farm} do
    {:ok, _gateway, _token} =
      Gateways.provision(%{"gateway_eui" => "GW-0003", "farm_id" => farm.id})

    assert {:error, :invalid_token} = Gateways.authenticate("GW-0003", "not-the-token")
  end

  test "authenticate reports unknown gateways and missing tokens" do
    assert {:error, :unknown_gateway} = Gateways.authenticate("GW-NOPE", "whatever")
    assert {:error, :missing_gateway_eui} = Gateways.authenticate(nil, "x")
    assert {:error, :missing_token} = Gateways.authenticate("GW-0003", nil)
  end

  test "rotate_token invalidates the previous token", %{farm: farm} do
    {:ok, gateway, first} =
      Gateways.provision(%{"gateway_eui" => "GW-0004", "farm_id" => farm.id})

    {:ok, _gateway, second} = Gateways.rotate_token(gateway)

    assert first != second
    assert {:error, :invalid_token} = Gateways.authenticate("GW-0004", first)
    assert {:ok, _} = Gateways.authenticate("GW-0004", second)
  end
end

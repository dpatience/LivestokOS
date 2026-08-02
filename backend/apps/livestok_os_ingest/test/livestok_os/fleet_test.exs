defmodule LivestokOs.FleetTest do
  use LivestokOs.DataCase

  alias LivestokOs.{Fleet, Inventory, Repo, Scans, Telemetry}
  alias LivestokOs.Infrastructure.LoraGateway
  alias LivestokOs.LoRaWAN.Gateway

  setup do
    {:ok, farm} = Inventory.create_farm(%{name: "Fleet Farm", location: "Naivasha"})

    {:ok, cow} =
      Inventory.create_cow(%{
        tag_id: "302",
        name: "Bella",
        breed: "Friesian",
        birth_date: ~D[2021-03-10],
        status: "active",
        farm_id: farm.id
      })

    %{farm: farm, cow: cow}
  end

  describe "device lifecycle" do
    test "provision → bind → unbind → retire, with a full audit trail", %{farm: farm, cow: cow} do
      assert {:ok, device} =
               Fleet.provision_device(%{
                 "serial" => "EUI-302",
                 "hardware_type" => "lora_collar",
                 "codec" => "gps_collar_v1",
                 "farm_id" => farm.id
               })

      assert {:ok, device} = Fleet.bind_device(device, cow.id)
      assert device.cow_id == cow.id

      assert {:ok, device} = Fleet.unbind_device(device, "collar swap")
      assert device.cow_id == nil

      assert {:ok, device} = Fleet.retire_device(device, "animal sold")
      assert device.status == "retired"
      assert device.retirement_reason == "animal sold"
      assert device.retired_at

      events = Fleet.list_device_events(device.id) |> Enum.map(& &1.event)
      assert Enum.sort(events) == Enum.sort(~w(provisioned bound unbound retired))
    end

    test "retiring an actively bound device unbinds it", %{farm: farm, cow: cow} do
      {:ok, device} =
        Fleet.provision_device(%{
          "serial" => "EUI-303",
          "hardware_type" => "lora_collar",
          "farm_id" => farm.id,
          "cow_id" => cow.id
        })

      assert {:ok, retired} = Fleet.retire_device(device, "sold")
      assert retired.cow_id == nil
      assert retired.status == "retired"
    end

    test "cannot bind a retired device", %{farm: farm, cow: cow} do
      {:ok, device} =
        Fleet.provision_device(%{
          "serial" => "EUI-304",
          "hardware_type" => "lora_collar",
          "farm_id" => farm.id
        })

      {:ok, retired} = Fleet.retire_device(device, "broken")
      assert {:error, :device_retired} = Fleet.bind_device(retired, cow.id)
    end

    test "reactivate undoes retirement", %{farm: farm} do
      {:ok, device} =
        Fleet.provision_device(%{
          "serial" => "EUI-305",
          "hardware_type" => "lora_collar",
          "farm_id" => farm.id
        })

      {:ok, retired} = Fleet.retire_device(device, "mistake")
      assert {:ok, active} = Fleet.reactivate_device(retired)
      assert active.status == "online"
      assert active.retired_at == nil
    end
  end

  describe "gateway ingest with retired devices" do
    test "rejects uplinks from retired chips", %{farm: farm} do
      {:ok, _gateway} =
        %LoraGateway{}
        |> LoraGateway.changeset(%{
          gateway_eui: "GW-FLEET-1",
          name: "Barn Gateway",
          farm_id: farm.id
        })
        |> Repo.insert()

      {:ok, device} =
        Fleet.provision_device(%{
          "serial" => "EUI-RETIRED",
          "hardware_type" => "lora_collar",
          "farm_id" => farm.id
        })

      {:ok, _} = Fleet.retire_device(device, "sold")

      payload = %{
        "gateway_eui" => "GW-FLEET-1",
        "dev_eui" => "EUI-RETIRED",
        "readings" => [%{"latitude" => 1.0, "longitude" => 2.0, "activity" => "grazing"}]
      }

      assert {:error, :device_retired} = Gateway.ingest_payload(payload)
    end
  end

  describe "identity resolution" do
    test "resolves by device serial, ISO tag, and cow tag", %{farm: farm, cow: cow} do
      {:ok, _device} =
        Telemetry.create_device(%{
          "serial" => "EUI-ID-1",
          "hardware_type" => "lora_collar",
          "iso_tag" => "276000123456789",
          "farm_id" => farm.id,
          "cow_id" => cow.id
        })

      assert {:ok, %{matched_by: "device_serial", cow: %{id: cow_id}}} =
               Fleet.resolve_identity(farm.id, "EUI-ID-1")

      assert cow_id == cow.id

      assert {:ok, %{matched_by: "iso_tag"}} =
               Fleet.resolve_identity(farm.id, "276000123456789")

      assert {:ok, %{matched_by: "cow_tag", cow: %{id: ^cow_id}}} =
               Fleet.resolve_identity(farm.id, "302")

      assert {:error, :unknown_tag} = Fleet.resolve_identity(farm.id, "nothing")
    end

    test "does not resolve identities across farms", %{farm: farm} do
      {:ok, other_farm} = Inventory.create_farm(%{name: "Other Farm", location: "Nakuru"})

      {:ok, _device} =
        Telemetry.create_device(%{
          "serial" => "EUI-OTHER",
          "hardware_type" => "lora_collar",
          "farm_id" => other_farm.id
        })

      assert {:error, :unknown_tag} = Fleet.resolve_identity(farm.id, "EUI-OTHER")
    end
  end

  describe "scans" do
    test "records a scan resolved to the animal", %{farm: farm, cow: cow} do
      assert {:ok, scan} =
               Scans.record_scan(farm.id, %{
                 "tag_value" => "302",
                 "tag_type" => "ear_tag",
                 "reader_id" => "parlor-race-1",
                 "purpose" => "milking"
               })

      assert scan.cow_id == cow.id
      assert scan.metadata["matched_by"] == "cow_tag"
      assert [listed] = Scans.list_scans(farm.id)
      assert listed.id == scan.id
    end

    test "records unknown tags with no cow", %{farm: farm} do
      assert {:ok, scan} = Scans.record_scan(farm.id, %{"tag_value" => "GHOST-1"})
      assert scan.cow_id == nil
      assert scan.metadata["matched_by"] == nil
    end
  end
end

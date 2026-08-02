defmodule LivestokOs.Agent.ToolsTest do
  use ExUnit.Case, async: false

  alias LivestokOs.{Fleet, Inventory, Repo}
  alias LivestokOs.Agent.{Audit, Memory, Tools}
  alias LivestokOs.Telemetry.Device

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    {:ok, farm} = Inventory.create_farm(%{name: "Agent Test Farm", location: "Testville"})

    {:ok, cow} =
      Inventory.create_cow(%{
        tag_id: "302",
        name: "Bella",
        breed: "Friesian",
        birth_date: ~D[2022-01-15],
        status: "active",
        farm_id: farm.id
      })

    {:ok, device} =
      Fleet.provision_device(%{
        serial: "COLLAR-302-A",
        hardware_type: "gps_collar",
        farm_id: farm.id,
        cow_id: cow.id,
        status: "online"
      })

    scope = %{farm_id: farm.id, user_id: nil, conversation_id: "conv_test"}

    %{farm: farm, cow: cow, device: device, scope: scope}
  end

  describe "registry" do
    test "exposes provider-neutral specs for every tool" do
      specs = Tools.specs()

      assert length(specs) == length(Tools.all())
      assert Enum.all?(specs, &(is_binary(&1.name) and is_binary(&1.description)))
      assert Enum.any?(specs, &(&1.name == "find_animal"))
      assert Enum.any?(specs, &(&1.name == "retire_device"))
    end

    test "unknown tool returns a readable error" do
      assert {:error, %{error: message}} = Tools.execute("launch_rocket", %{}, %{farm_id: 1})
      assert message =~ "Unknown tool"
    end
  end

  describe "read tools" do
    test "find_animal resolves by ear tag and lists bound devices", %{scope: scope, cow: cow} do
      assert {:ok, result} = Tools.execute("find_animal", %{"identifier" => "302"}, scope)
      assert result.animal.id == cow.id
      assert [%{serial: "COLLAR-302-A"}] = result.devices
    end

    test "find_animal resolves by name", %{scope: scope, cow: cow} do
      assert {:ok, result} = Tools.execute("find_animal", %{"identifier" => "bella"}, scope)
      assert result.animal.id == cow.id
    end

    test "animals from another farm are invisible", %{cow: cow} do
      {:ok, other_farm} = Inventory.create_farm(%{name: "Other Farm", location: "Elsewhere"})
      other_scope = %{farm_id: other_farm.id, user_id: nil, conversation_id: "conv_other"}

      assert {:error, %{error: message}} =
               Tools.execute("find_animal", %{"identifier" => cow.tag_id}, other_scope)

      assert message =~ "No animal"
    end

    test "every execution is audited", %{scope: scope, farm: farm} do
      {:ok, _} = Tools.execute("find_animal", %{"identifier" => "302"}, scope)

      assert [action] = Audit.list_for_farm(farm.id)
      assert action.tool_name == "find_animal"
      assert action.tier == "read"
      assert action.status == "ok"
      assert action.conversation_id == "conv_test"
    end

    test "search_product_help returns how-to excerpts", %{scope: scope} do
      assert {:ok, result} =
               Tools.execute(
                 "search_product_help",
                 %{"query" => "pair device collar"},
                 scope
               )

      assert result.count >= 1
      assert Enum.any?(result.topics, &(&1.excerpt =~ "Pair" or &1.topic =~ "pair"))
    end
  end

  describe "action tools" do
    test "mark_animal_departed soft-deletes, unbinds devices, and remembers", ctx do
      %{scope: scope, cow: cow, device: device, farm: farm} = ctx

      assert {:ok, result} =
               Tools.execute(
                 "mark_animal_departed",
                 %{"identifier" => "302", "reason" => "sold", "note" => "sold at market"},
                 scope
               )

      assert result.departed.status == "sold"
      assert [%{id: device_id, cow_id: nil}] = result.unbound_devices
      assert device_id == device.id

      # The cow row still exists (history preserved) — just status-changed.
      assert Inventory.get_cow!(cow.id).status == "sold"

      # The departure landed in farm memory for future conversations.
      facts = Memory.recall(farm.id, "sold 302")
      assert Enum.any?(facts, &(&1.content =~ "302"))
    end

    test "retire_device resolves 'the collar on cow 302' via the animal", ctx do
      %{scope: scope, device: device} = ctx

      assert {:ok, result} =
               Tools.execute(
                 "retire_device",
                 %{"device_identifier" => "302", "reason" => "animal sold"},
                 scope
               )

      assert result.retired.id == device.id
      assert result.retired.status == "retired"
      assert Repo.get!(Device, device.id).status == "retired"
    end

    test "retired devices can be reactivated (undo path)", ctx do
      %{scope: scope, device: device} = ctx

      {:ok, _} =
        Tools.execute(
          "retire_device",
          %{"device_identifier" => device.serial, "reason" => "mistake"},
          scope
        )

      assert {:ok, result} =
               Tools.execute("reactivate_device", %{"device_identifier" => device.serial}, scope)

      assert result.reactivated.status == "online"
    end

    test "register_animal creates a farm-scoped cow", %{scope: scope, farm: farm} do
      assert {:ok, result} =
               Tools.execute(
                 "register_animal",
                 %{"tag_id" => "410", "name" => "Daisy", "birth_date" => "2024-03-01"},
                 scope
               )

      assert result.registered.tag_id == "410"
      assert Inventory.get_cow!(result.registered.id).farm_id == farm.id
    end

    test "failed actions are audited with error status", %{scope: scope, farm: farm} do
      assert {:error, %{error: message}} =
               Tools.execute(
                 "retire_device",
                 %{"device_identifier" => "GHOST-DEVICE", "reason" => "n/a"},
                 scope
               )

      assert message =~ "No device"

      audit = Audit.list_for_farm(farm.id)
      assert Enum.any?(audit, &(&1.tool_name == "retire_device" and &1.status == "error"))
    end
  end

  describe "memory" do
    test "remember + keyword recall without embeddings", %{farm: farm} do
      {:ok, _} = Memory.remember(farm.id, "The west water trough leaks on hot days")
      {:ok, _} = Memory.remember(farm.id, "Farmer prefers rotations on Mondays")

      facts = Memory.recall(farm.id, "water trough leaking")
      assert Enum.any?(facts, &(&1.content =~ "trough"))
    end

    test "facts are farm-scoped", %{farm: farm} do
      {:ok, other_farm} = Inventory.create_farm(%{name: "Fact Farm", location: "Away"})
      {:ok, _} = Memory.remember(other_farm.id, "Secret of the other farm")

      assert Memory.recall(farm.id, "secret") == []
    end
  end
end

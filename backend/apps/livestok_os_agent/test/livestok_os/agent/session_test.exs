defmodule LivestokOs.Agent.SessionTest do
  use ExUnit.Case, async: false

  alias LivestokOs.{Inventory, Repo}
  alias LivestokOs.Agent
  alias LivestokOs.Agent.ScriptedLLM

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    previous_client = Application.get_env(:livestok_os_ai, :llm_client)
    Application.put_env(:livestok_os_ai, :llm_client, ScriptedLLM)

    on_exit(fn ->
      Application.put_env(:livestok_os_ai, :llm_client, previous_client)
    end)

    {:ok, farm} = Inventory.create_farm(%{name: "Session Farm", location: "Testville"})

    {:ok, cow} =
      Inventory.create_cow(%{
        tag_id: "302",
        name: "Bella",
        breed: "Friesian",
        birth_date: ~D[2022-01-15],
        status: "active",
        farm_id: farm.id
      })

    %{farm: farm, cow: cow}
  end

  test "agent answers directly when no tools are needed", %{farm: farm} do
    ScriptedLLM.script([
      {:ok, %{content: "All quiet on the farm today.", tool_calls: []}}
    ])

    assert {:ok, reply} = Agent.chat(farm.id, nil, "How are things?")
    assert reply.response == "All quiet on the farm today."
    assert reply.actions == []
    assert is_binary(reply.conversation_id)
  end

  test "agent runs tools, feeds results back, and reports actions", %{farm: farm, cow: cow} do
    ScriptedLLM.script([
      {:ok,
       %{
         content: nil,
         tool_calls: [
           %{id: "call_1", name: "find_animal", arguments: %{"identifier" => "302"}}
         ]
       }},
      {:ok, %{content: "Bella (tag 302) is active and healthy.", tool_calls: []}}
    ])

    assert {:ok, reply} = Agent.chat(farm.id, nil, "How is cow 302?")
    assert reply.response =~ "Bella"
    assert [%{tool: "find_animal", status: :ok}] = reply.actions

    # The tool run is in the durable audit trail under this conversation.
    actions = Agent.list_conversation_actions(reply.conversation_id)
    assert [%{tool_name: "find_animal", status: "ok", farm_id: farm_id}] = actions
    assert farm_id == farm.id
    assert cow.id
  end

  test "a full worker task: sold cow 302 — retire its collar", %{farm: farm} do
    {:ok, _device} =
      LivestokOs.Fleet.provision_device(%{
        serial: "COLLAR-302-A",
        hardware_type: "gps_collar",
        farm_id: farm.id,
        cow_id: LivestokOs.Repo.get_by!(LivestokOs.Inventory.Cow, tag_id: "302").id,
        status: "online"
      })

    ScriptedLLM.script([
      {:ok,
       %{
         content: nil,
         tool_calls: [
           %{
             id: "call_1",
             name: "mark_animal_departed",
             arguments: %{"identifier" => "302", "reason" => "sold"}
           },
           %{
             id: "call_2",
             name: "retire_device",
             arguments: %{"device_identifier" => "COLLAR-302-A", "reason" => "animal sold"}
           }
         ]
       }},
      {:ok, %{content: "Done — Bella is marked sold and her collar is retired.", tool_calls: []}}
    ])

    assert {:ok, reply} =
             Agent.chat(farm.id, nil, "Delete the cow necklace 302, we sold her.")

    assert reply.response =~ "retired"
    assert Enum.map(reply.actions, & &1.tool) == ["mark_animal_departed", "retire_device"]
    assert Enum.all?(reply.actions, &(&1.status == :ok))
  end

  test "conversation keeps context across messages", %{farm: farm} do
    ScriptedLLM.script([
      {:ok, %{content: "First answer.", tool_calls: []}},
      {:ok, %{content: "Second answer.", tool_calls: []}}
    ])

    {:ok, first} = Agent.chat(farm.id, nil, "Hello")
    {:ok, second} = Agent.chat(farm.id, nil, "And again", first.conversation_id)

    assert second.conversation_id == first.conversation_id

    {:ok, history} = LivestokOs.Agent.Session.get_history(first.conversation_id)
    user_turns = Enum.filter(history, &(&1.role == "user"))
    assert length(user_turns) == 2
  end

  test "tool-round budget stops runaway loops", %{farm: farm} do
    endless =
      {:ok,
       %{
         content: nil,
         tool_calls: [%{id: "x", name: "list_alerts", arguments: %{}}]
       }}

    ScriptedLLM.script(List.duplicate(endless, 20))

    assert {:error, :too_many_tool_rounds} = Agent.chat(farm.id, nil, "loop forever")
  end

  test "graceful message when no LLM is configured", %{farm: farm} do
    ScriptedLLM.script([{:error, :llm_not_configured}])

    assert {:ok, reply} = Agent.chat(farm.id, nil, "Hi")
    assert reply.actions == []
    assert is_binary(reply.response)
  end
end

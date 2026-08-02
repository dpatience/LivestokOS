defmodule LivestokOs.Agent.ProductDocsTest do
  use ExUnit.Case, async: true

  alias LivestokOs.Agent.ProductDocs

  test "baseline loads orientation text" do
    baseline = ProductDocs.baseline()
    assert baseline =~ "LivestokOS"
    assert baseline =~ "Devices"
  end

  test "relevant_topics matches pairing questions" do
    topics = ProductDocs.relevant_topics("How do I pair a new GPS collar?", 2)
    files = Enum.map(topics, &elem(&1, 0))
    assert "pair_devices.md" in files
  end

  test "search returns excerpts for paddock questions" do
    results = ProductDocs.search("assign cows to paddock", 2)
    assert length(results) >= 1
    assert Enum.any?(results, &(&1.topic =~ "assign" or &1.excerpt =~ "paddock"))
  end

  test "how_to_files lists markdown guides" do
    files = ProductDocs.how_to_files()
    assert "pair_devices.md" in files
    assert "device_types.md" in files
    assert "how_devices_work.md" in files
    assert length(files) >= 10
  end

  test "relevant_topics matches device type questions" do
    topics = ProductDocs.relevant_topics("What is the difference between GPS collar and rumen bolus?", 3)
    files = Enum.map(topics, &elem(&1, 0))
    assert "device_types.md" in files
  end
end

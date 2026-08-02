defmodule LivestokOs.FarmClockTest do
  use ExUnit.Case, async: true

  alias LivestokOs.FarmClock
  alias LivestokOs.Inventory.Farm

  test "context includes authoritative date in prompt" do
    farm = %Farm{name: "Test Farm", location: "Nairobi, Kenya", timezone: "UTC"}

    ctx = FarmClock.context(farm)

    assert ctx.date =~ ~r/^\d{4}-\d{2}-\d{2}$/
    assert ctx.prompt =~ "Farm clock"
    assert ctx.prompt =~ "Never guess" or ctx.prompt =~ "AUTHORITATIVE"
    assert ctx.timezone == "Africa/Nairobi"
  end

  test "days_until uses farm-local today" do
    farm = %Farm{name: "Test", location: "UTC", timezone: "UTC"}
    today = FarmClock.today(farm)
    assert FarmClock.days_until(farm, today) == 0
    assert FarmClock.days_until(farm, Date.add(today, 10)) == 10
  end
end

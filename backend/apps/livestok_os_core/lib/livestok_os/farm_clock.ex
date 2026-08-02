defmodule LivestokOs.FarmClock do
  @moduledoc """
  Authoritative farm-local date and time for prompts and tools.

  LLMs do not know the real-world clock — inject `context/1` into agent and
  consult system prompts so "today", "soon", and day-count questions are correct.
  """

  alias LivestokOs.Inventory.Farm

  @location_hints [
    {"nairobi", "Africa/Nairobi"},
    {"kenya", "Africa/Nairobi"},
    {"kigali", "Africa/Kigali"},
    {"rwanda", "Africa/Kigali"},
    {"kampala", "Africa/Kampala"},
    {"uganda", "Africa/Kampala"},
    {"dar es salaam", "Africa/Dar_es_Salaam"},
    {"tanzania", "Africa/Dar_es_Salaam"},
    {"addis ababa", "Africa/Addis_Ababa"},
    {"ethiopia", "Africa/Addis_Ababa"},
    {"london", "Europe/London"},
    {"uk", "Europe/London"},
    {"new york", "America/New_York"}
  ]

  @doc "Returns a map describing now at the farm, plus a prompt-ready paragraph."
  def context(%Farm{} = farm) do
    tz = resolve_timezone(farm)
    now = now_in_zone(tz)
    date = DateTime.to_date(now)

    %{
      timezone: tz,
      iso: DateTime.to_iso8601(now),
      date: Date.to_iso8601(date),
      time: Calendar.strftime(now, "%H:%M"),
      weekday: Calendar.strftime(now, "%A"),
      offset: utc_offset_label(now),
      prompt: prompt_paragraph(farm, now, tz)
    }
  end

  @doc "Farm-local today as a `Date`."
  def today(%Farm{} = farm) do
    farm |> context() |> Map.get(:date) |> Date.from_iso8601!()
  end

  @doc "Days from farm-local today until `target_date` (negative if overdue)."
  def days_until(%Farm{} = farm, %Date{} = target_date) do
    Date.diff(target_date, today(farm))
  end

  defp prompt_paragraph(farm, now, tz) do
    date = DateTime.to_date(now)

    """
    ## Farm clock (AUTHORITATIVE — never guess today's date)
    - Farm: #{farm.name} (#{farm.location || "location not set"})
    - Now at farm: #{Calendar.strftime(now, "%A, %d %B %Y")} at #{Calendar.strftime(now, "%H:%M")} (#{tz}, #{utc_offset_label(now)})
    - ISO: #{DateTime.to_iso8601(now)}
    - Calendar date for "today": #{Date.to_iso8601(date)}

    Use this clock for all "today", "tomorrow", "how soon", and overdue questions.
    When tools return `days_until_calving` or similar fields, trust those numbers over your own date math.
    """
    |> String.trim()
  end

  defp resolve_timezone(%Farm{timezone: tz}) when is_binary(tz) and tz != "" and tz != "UTC" do
    tz
  end

  defp resolve_timezone(%Farm{timezone: tz, location: location}) when tz in ["UTC", nil] do
    case infer_from_location(location) do
      nil -> default_timezone()
      inferred -> inferred
    end
  end

  defp resolve_timezone(_), do: default_timezone()

  defp infer_from_location(location) when is_binary(location) do
    down = String.downcase(location)

    @location_hints
    |> Enum.find_value(fn {hint, zone} ->
      if String.contains?(down, hint), do: zone
    end)
  end

  defp infer_from_location(_), do: nil

  defp default_timezone do
    Application.get_env(:livestok_os_core, :default_farm_timezone, "UTC")
  end

  defp now_in_zone(tz) do
    DateTime.now!(tz)
  rescue
    ArgumentError ->
      DateTime.utc_now() |> DateTime.truncate(:second)
  end

  defp utc_offset_label(%DateTime{std_offset: std, utc_offset: utc}) do
    total = std + utc
    sign = if total >= 0, do: "+", else: "-"
    hours = div(abs(total), 3600)
    mins = div(rem(abs(total), 3600), 60)

    if mins == 0, do: "UTC#{sign}#{hours}", else: "UTC#{sign}#{hours}:#{String.pad_leading("#{mins}", 2, "0")}"
  end
end

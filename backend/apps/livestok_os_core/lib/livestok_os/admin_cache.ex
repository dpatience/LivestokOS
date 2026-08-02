defmodule LivestokOs.AdminCache do
  @moduledoc """
  Short-lived in-memory cache for expensive admin summary endpoints.
  Uses `:persistent_term` — zero extra processes, ~60s TTL.
  """

  @ttl_ms 60_000

  def fetch(key, fun) when is_function(fun, 0) do
    now = System.monotonic_time(:millisecond)
    cache_key = {__MODULE__, key}

    case :persistent_term.get(cache_key, nil) do
      {value, expires_at} when expires_at > now ->
        value

      _ ->
        value = fun.()
        :persistent_term.put(cache_key, {value, now + @ttl_ms})
        value
    end
  end

  def bust(key) do
    :persistent_term.erase({__MODULE__, key})
    :ok
  end

  def bust_billing, do: bust(:billing_summary)
  def bust_support, do: bust(:support_summary)
end

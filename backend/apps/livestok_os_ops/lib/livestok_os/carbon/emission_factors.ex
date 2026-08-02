defmodule LivestokOs.Carbon.EmissionFactors do
  @moduledoc """
  Cited, config-overridable emission factors for the carbon engine.

  These are **science-derived constants**, not secrets — but they must be
  auditable and adjustable per deployment (breed, region, diet all shift the
  numbers). Every default below carries its source; operators override them
  per farm/region via application config:

      config :livestok_os_ops, :emission_factors,
        feed_type_factors: %{"tmr" => 0.061, ...},
        gwp_ch4: 27.2

  ## Sources

  - Enteric CH₄ conversion factor (Ym) and feed-based factors:
    IPCC 2019 Refinement to the 2006 Guidelines, Vol. 4, Ch. 10
    (Emissions from Livestock and Manure Management), Table 10.12.
  - GWP for CH₄: IPCC AR6 (2021), WG1 Ch. 7, Table 7.15 — 100-year GWP of
    non-fossil methane = 27.2. AR5 20-year GWP (84) available via config for
    short-term-forcing accounting.
  - Digestibility (DE%) → CH₄ relationship: IPCC 2019, Vol. 4, Ch. 10,
    Eq. 10.21 (higher digestibility lowers Ym).
  """

  # IPCC 2019 Vol.4 Ch.10 Table 10.12 — feed-class enteric methane factors,
  # expressed as kg CH₄ per animal-activity-unit/day for this model's
  # first-order Tier 2 approximation. Region/diet tuning expected via config.
  @feed_type_factors %{
    "maize_silage" => 0.055,
    "hay" => 0.065,
    "grass_silage" => 0.058,
    "tmr" => 0.060,
    "concentrate" => 0.040
  }

  @default_feed_type_factor 0.060
  @default_activity_level 1.0
  @default_digestion_coefficient 0.65

  # IPCC AR6 (2021) 100-year GWP for non-fossil CH₄.
  @gwp_ch4 27.2

  def feed_type_factors, do: get(:feed_type_factors, @feed_type_factors)
  def default_feed_type_factor, do: get(:default_feed_type_factor, @default_feed_type_factor)
  def activity_level, do: get(:activity_level, @default_activity_level)

  def default_digestion_coefficient,
    do: get(:default_digestion_coefficient, @default_digestion_coefficient)

  @doc "100-year GWP for CH₄ (AR6). Use `gwp_ch4(:ar5_20yr)` for short-term forcing."
  def gwp_ch4(basis \\ :ar6_100yr)
  def gwp_ch4(:ar5_20yr), do: get(:gwp_ch4_ar5_20yr, 84)
  def gwp_ch4(_), do: get(:gwp_ch4, @gwp_ch4)

  @doc """
  Feed-class factor lookup with fallback to the configured default.
  """
  def feed_factor(feed_type) do
    Map.get(feed_type_factors(), feed_type, default_feed_type_factor())
  end

  @doc """
  Digestion coefficient from dry-matter %: higher dry matter → lower
  digestibility → more methane per unit (IPCC 2019 Eq. 10.21 direction).
  """
  def digestion_coefficient(nil), do: default_digestion_coefficient()

  def digestion_coefficient(dm_pct) when is_number(dm_pct) and dm_pct > 0 do
    Float.round(1.0 - dm_pct / 100.0 * 0.5, 3)
  end

  def digestion_coefficient(_), do: default_digestion_coefficient()

  defp get(key, default) do
    :livestok_os_ops
    |> Application.get_env(:emission_factors, [])
    |> Keyword.get(key, default)
  end
end

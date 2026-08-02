defmodule LivestokOsIngest.MixProject do
  use Mix.Project

  def project do
    [
      app: :livestok_os_ingest,
      version: "0.1.0",
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      mod: {LivestokOsIngest.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:livestok_os_core, in_umbrella: true},
      {:livestok_os_ops, in_umbrella: true},
      {:livestok_os_twin, in_umbrella: true},
      {:livestok_os_satellite, in_umbrella: true},
      {:livestok_os_ai, in_umbrella: true},
      {:ecto_sql, "~> 3.13"},
      {:broadway, "~> 1.3"},
      {:oban, "~> 2.23"},
      # ChirpStack integration: MQTT uplinks + REST downlinks
      {:tortoise311, "~> 0.12"},
      {:req, "~> 0.5"},
      # Constant-time token comparison for gateway auth
      {:plug_crypto, "~> 2.0"}
    ]
  end
end

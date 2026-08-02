defmodule LivestokOsOps.MixProject do
  use Mix.Project

  def project do
    [
      app: :livestok_os_ops,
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
      mod: {LivestokOsOps.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:livestok_os_core, in_umbrella: true},
      {:livestok_os_ai, in_umbrella: true},
      {:ecto_sql, "~> 3.13"},
      # Required for Jason.encode! in GeofenceEnforcer (PostGIS GeoJSON polygon check).
      {:jason, "~> 1.2"},
      # Required for HerdCentroidWorker Oban.Worker behaviour.
      {:oban, "~> 2.23"},
      # Real-time alert broadcast to Phoenix channels (web app subscribes).
      {:phoenix_pubsub, "~> 2.1"},
      # HTTP client for the feed-robot controller adapter.
      {:req, "~> 0.5"}
    ]
  end
end

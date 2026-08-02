defmodule LivestokOsAgent.MixProject do
  use Mix.Project

  def project do
    [
      app: :livestok_os_agent,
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
      mod: {LivestokOsAgent.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # The agent sits ABOVE every domain app: its tools are thin wrappers over
  # the same context functions the REST controllers use, so it needs to see
  # all of them. Nothing depends on the agent except the web app.
  defp deps do
    [
      {:livestok_os_core, in_umbrella: true},
      {:livestok_os_ai, in_umbrella: true},
      {:livestok_os_ingest, in_umbrella: true},
      {:livestok_os_ops, in_umbrella: true},
      {:livestok_os_twin, in_umbrella: true},
      {:ecto_sql, "~> 3.13"},
      {:pgvector, "~> 0.4.0"},
      {:jason, "~> 1.2"}
    ]
  end
end

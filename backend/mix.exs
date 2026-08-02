defmodule LivestokOs.Umbrella.MixProject do
  use Mix.Project

  def project do
    [
      apps_path: "apps",
      version: "0.1.0",
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      releases: releases()
    ]
  end

  defp releases do
    [
      livestok_os: [
        applications: [
          livestok_os_core: :permanent,
          livestok_os_ingest: :permanent,
          livestok_os_twin: :permanent,
          livestok_os_ops: :permanent,
          livestok_os_satellite: :permanent,
          livestok_os_ai: :permanent,
          livestok_os_agent: :permanent,
          livestok_os_web: :permanent
        ]
      ]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test, "phx.server": :dev, "iex -S phx.server": :dev]
    ]
  end

  defp deps, do: []

  defp aliases do
    [
      # `mix do --app` runs only in livestok_os_web (unlike `mix cmd`, which fans out
      # to every umbrella app and breaks relative --cd paths).
      "phx.server": "do --app livestok_os_web -- phx.server",
      "iex -S phx.server": "do --app livestok_os_web -- iex -S mix phx.server",
      setup: ["deps.get", "ecto.setup"],
      "ecto.setup": [
        "ecto.create",
        "ecto.migrate",
        "run apps/livestok_os_core/priv/repo/seeds.exs"
      ],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end

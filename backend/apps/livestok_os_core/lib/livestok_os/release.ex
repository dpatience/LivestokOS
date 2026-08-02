defmodule LivestokOs.Release do
  @moduledoc """
  Release tasks executed inside a `mix release` binary, where Mix is not
  available.

      bin/livestok_os eval "LivestokOs.Release.migrate"
      bin/livestok_os eval "LivestokOs.Release.rollback(LivestokOs.Repo, 20250101000000)"
      bin/livestok_os eval "LivestokOs.Release.seed"
  """

  @app :livestok_os_core

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc "Runs the demo seeds. Intended for staging/demo environments only."
  def seed do
    load_app()

    for repo <- repos() do
      {:ok, _, _} =
        Ecto.Migrator.with_repo(repo, fn _repo ->
          seeds = Application.app_dir(@app, "priv/repo/seeds.exs")

          if File.exists?(seeds) do
            Code.eval_file(seeds)
          end
        end)
    end
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    Application.load(@app)
  end
end

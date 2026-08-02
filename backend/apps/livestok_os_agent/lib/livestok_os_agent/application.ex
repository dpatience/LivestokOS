defmodule LivestokOsAgent.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Registry, keys: :unique, name: LivestokOs.Agent.SessionRegistry},
      {DynamicSupervisor, name: LivestokOs.Agent.SessionSupervisor, strategy: :one_for_one},
      {Task.Supervisor, name: LivestokOs.Agent.TaskSupervisor}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: LivestokOsAgent.Supervisor)
  end
end

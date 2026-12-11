defmodule Paperknight.Application do
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      {Phoenix.PubSub, name: Paperknight.PubSub},
      {Registry, keys: :unique, name: Paperknight.RoomRegistry},
      {DynamicSupervisor, name: Paperknight.Battles, strategy: :one_for_one},
      PaperknightWeb.Endpoint
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Paperknight.Supervisor)
  end
end

defmodule GhostGateway.Application do
  @moduledoc """
  Ghost Chat Elixir/BEAM OTP Supervision Tree.
  Manages millions of lightweight WebSocket processes, distributed presence,
  and fault-isolated Manifold fanout partitions.
  """
  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    port = String.to_integer(System.get_env("PORT", "4200"))

    children = [
      {Registry, keys: :duplicate, name: GhostGateway.RoomRegistry},
      {Registry, keys: :unique, name: GhostGateway.UserRegistry},
      GhostGateway.ManifoldRouter,
      {Bandit, plug: GhostGateway.Router, port: port, scheme: :http}
    ]

    Logger.info("⚡ Ghost Chat Elixir/BEAM Gateway (manifold + erlpack) listening on port #{port}")
    Supervisor.start_link(children, strategy: :one_for_one, name: GhostGateway.Supervisor)
  end
end

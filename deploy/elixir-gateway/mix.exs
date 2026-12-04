defmodule GhostGateway.MixProject do
  use Mix.Project

  def project do
    [
      app: :ghost_gateway,
      version: "4.0.0",
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :crypto],
      mod: {GhostGateway.Application, []}
    ]
  end

  defp deps do
    [
      {:bandit, "~> 1.5"},
      {:plug, "~> 1.16"},
      {:websock_adapter, "~> 0.5"},
      {:jason, "~> 1.4"},
      {:manifold, "~> 1.4"},
      {:erlpack, "~> 0.5"}
    ]
  end
end

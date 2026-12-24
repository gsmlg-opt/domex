defmodule Domex.Umbrella.MixProject do
  use Mix.Project

  def project do
    [
      apps_path: "apps",
      version: "0.1.0",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      aliases: aliases(),
      releases: [
        domex: [
          applications: [
            domex_protocol: :permanent,
            domex_core: :permanent,
            domex_web: :permanent
          ],
          steps: [:assemble, &remove_runtime_data/1, :tar]
        ]
      ],
      listeners: [Phoenix.CodeReloader]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  defp deps do
    [
      # Apply the existing Gaoxy adapter override across all umbrella dependencies.
      {:websock_adapter, "~> 0.16", hex: :gaoxy_websock_adapter, override: true}
    ]
  end

  defp remove_runtime_data(release) do
    version = release.applications.domex_core[:vsn]

    # Device credentials belong to the running installation, never the release artifact.
    release.path
    |> Path.join("lib/domex_core-#{version}/priv/data")
    |> File.rm_rf!()

    release
  end

  defp aliases do
    [
      setup: ["cmd mix setup"],
      "assets.setup": ["do --app domex_web cmd mix npm.install"],
      "assets.build": ["duskmoon_bundler.build domex_web --tailwind --no-hash"],
      "assets.deploy": [
        "do --app domex_web cmd mix phx.digest.clean",
        "duskmoon_bundler.build domex_web --tailwind --no-hash",
        "do --app domex_web cmd mix phx.digest"
      ],
      precommit: ["compile --warnings-as-errors", "deps.unlock --unused", "format", "test"]
    ]
  end
end

defmodule Doodlex.MixProject do
  use Mix.Project

  def project do
    [
      app: :doodlex,
      version: File.read!(Path.join(__DIR__, "VERSION")) |> String.trim(),
      elixir: "~> 1.20.5",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Doodlex.Application, []},
      extra_applications: [:logger, :runtime_tools]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:bcrypt_elixir, "~> 4.0.0"},
      {:phoenix, "~> 1.8.19"},
      {:phoenix_ecto, "~> 4.7.1"},
      {:ecto_sql, "~> 3.15.0"},
      {:ecto_sqlite3, "~> 0.27.0"},
      {:phoenix_html, "~> 4.4.0"},
      {:phoenix_live_reload, "~> 1.7.0", only: :dev},
      {:phoenix_live_view, "~> 1.2.18"},
      {:lazy_html, "~> 0.1.17", only: :test},
      {:phoenix_live_dashboard, "~> 0.9.1"},
      {:esbuild, "~> 0.10.1", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.5.3", runtime: Mix.env() == :dev},
      {:swoosh, "~> 1.32.0"},
      {:finch, "~> 0.25.0"},
      {:telemetry_metrics, "~> 1.2.0"},
      {:telemetry_poller, "~> 1.3.0"},
      {:gettext, "~> 1.1.0"},
      {:jason, "~> 1.4.5"},
      {:dns_cluster, "~> 0.3.1"},
      {:plug_cowboy, "~> 2.9.0"},
      {:credo, "~> 1.7.19", only: [:dev, :test], runtime: false}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup", "assets.setup", "assets.build"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"],
      "assets.setup": ["tailwind.install --if-missing", "esbuild.install --if-missing"],
      "assets.build": ["tailwind default", "tailwind admin", "esbuild default"],
      "assets.deploy": [
        "tailwind default --minify",
        "tailwind admin --minify",
        "esbuild default --minify",
        "phx.digest"
      ]
    ]
  end
end

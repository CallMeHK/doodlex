# Start one isolated application for Playwright. No development data or seeds.
unless Mix.env() == :test and is_nil(Process.whereis(Doodlex.Repo)) do
  raise "Run with MIX_ENV=test mix run --no-start --no-halt test/browser/server.exs"
end

Application.put_env(:doodlex, Doodlex.Repo,
  database: ":memory:",
  journal_mode: :memory,
  pool_size: 1
)

endpoint = Application.fetch_env!(:doodlex, DoodlexWeb.Endpoint)

Application.put_env(
  :doodlex,
  DoodlexWeb.Endpoint,
  Keyword.merge(endpoint, server: true, url: [host: "127.0.0.1"])
)

{:ok, _} = Application.ensure_all_started(:doodlex)

Doodlex.AccountsFixtures.super_user_fixture(%{
  email: "gm@example.test",
  password: "test-only-password"
})

Doodlex.PartyTrackerFixtures.session_fixture(%{alias: "north"})
|> Doodlex.PartyTrackerFixtures.character_fixture()

Doodlex.PartyTrackerFixtures.session_fixture(%{name: "Southbound", alias: "south"})

Doodlex.PartyTrackerFixtures.session_fixture(%{name: "Westbound", alias: "west"})
|> Doodlex.PartyTrackerFixtures.character_fixture()

for name <- ~w(battle vault portraits source sync photos) do
  s = Doodlex.PartyTrackerFixtures.session_fixture(%{name: name, alias: name})
  if name not in ~w(portraits photos), do: Doodlex.PartyTrackerFixtures.character_fixture(s)

  if name == "vault" do
    {:ok, _} =
      Doodlex.PartyTracker.Table.manage(s.id, %{gm: true}, "mode", %{"mode" => "protected"})
  end
end

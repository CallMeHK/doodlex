# Doodlex

A personal homepage and résumé alongside a real-time tabletop RPG Party Tracker. A GM creates a campaign session and shares its link or alias. Players can manage characters and see hit points change across open views.

[Code map and routes](docs/architecture.md) · [DigitalOcean deployment guide](docs/deployment.md) · [Agent instructions](AGENTS.md)

## Local development

The app uses Phoenix 1.7.10, LiveView 0.20.2, Ecto and SQLite. Use the versions in your checkout's `.tool-versions` and check `mix.exs` before compiling. This working copy targets Elixir 1.18.2 with Erlang/OTP 27.2.4. GitHub revision `5611f9b` still specifies `main-otp-26` and OTP 26.2.1. With mise, run `mise install` for the selected versions and use `mise exec -- mix ...` if needed. Install Hex, Rebar and a C build toolchain for native dependencies.

From the project root, for a fresh local database without demo accounts, run

```sh
mix deps.get
mix ecto.create
mix ecto.migrate
mix assets.setup
mix assets.build
mix phx.server
```

Open [home](http://localhost:4000/), [résumé](http://localhost:4000/resume) or [Party Tracker](http://localhost:4000/party-tracker). Use `iex -S mix phx.server` for an interactive shell. Development binds to loopback and uses `doodlex_dev.db` in the project root. Starting the app can run pending migrations.

**Demo data** — On a fresh disposable local checkout, `mix setup` combines dependencies, database setup, [seeds](priv/repo/seeds.exs) and asset setup/build. It creates a superuser and two ordinary accounts with publicly known credentials. Keep this data local. Repeating seeds can duplicate aliases and break lookup. Never seed production.

To try the tracker with demo data, enter `test_alias` for a five-character roster or `test_alias_blank` for an empty one. Open a character in a second tab. Change HP there, verify the roster updates, then use **Toggle HP Buttons** on the roster to test the reverse direction. Reload to check persistence. Superusers manage sessions at `/party-tracker/session/all` and `/party-tracker/session/create`.

## Where to work

| Area | Source |
| --- | --- |
| Boot, persistence, accounts, tracker | [lib/doodlex](lib/doodlex), [migrations](priv/repo/migrations) |
| Requests, templates, LiveViews, access | [lib/doodlex_web](lib/doodlex_web), [router](lib/doodlex_web/router.ex) |
| Runtime and build settings | [config](config), [Mix aliases](mix.exs), [lockfile](mix.lock) |
| Browser assets | [assets](assets), [static files](priv/static), [résumé source](priv/static/markdown/resume.md) |
| Tests and fixtures | [test](test), [support](test/support) |
| Production entry point | PM2 runs the [Mix launcher](prod_start.sh) behind nginx. The [release overlays](rel/overlays/bin) are unused on the droplet. |

Mix manages Tailwind and esbuild. No separate npm install is part of setup. Most files in `assets/` are vendored Heroicons. Dev watchers rebuild JS and the default Tailwind profile (`utilities.css` for the tracker). Run `mix tailwind admin` for account-page `app.css` changes or `mix assets.build` for both profiles and JS. Outputs go to `priv/static/assets/`. Some older digested files outside that directory are tracked.

## Production

The [deployment guide](docs/deployment.md) covers the verified launch chain, migration behavior, asset build, checks and recovery. The 2026-12-30 inventory found a source checkout on a single DigitalOcean droplet. Its SQLite data lives inside that checkout. **Keep local setup and seed commands off production.** Check toolchain compatibility before deploying changes to `.tool-versions` or `mix.exs`.

### Deploy from this workstation

After committing and pushing the reviewed changes to `master`, run `./deploy` from the project root. It deploys the pushed commit over `ssh doodlex`. Uncommitted edits stay local. The [deployment guide](docs/deployment.md#one-command-deployment) explains the backup, build, PM2 restart and checks.

Open [the local health page](http://localhost:4000/health) to see website and database status. The production page uses the same path. It renders HTML with a fresh UTC timestamp and a **Check again** link.

## Verification

`mix test` creates and migrates `doodlex_test.db` and uses Ecto SQL Sandbox. Tests cover accounts, authentication, home and error rendering. There are no committed tracker tests. Use `mix phx.routes` for the active routes and `mix format --check-formatted` for formatting.

### Baseline on 2026-12-30

Checked a disposable copy of `5611f9b` with the local toolchain and router edits, using cached dependencies and asset tools.

| Check | Result |
| --- | --- |
| `mix test --max-cases 1 --seed 0` | 125 passed, 8 failed. Six registration tests and two navigation tests expect the disabled `/users/register` route. |
| `mix test` | 30 failures in this run, including 22 SQLite `Database busy` errors. Use the serial command above to isolate contention. |
| `mix assets.build` | Built app.js, app.css and utilities.css. |
| `mix format --check-formatted` | Existing formatting differences across the project. |
| Temporary LiveView smoke test | Résumé and tracker landing page loaded. Two connected views exchanged HP changes in both directions. SQLite reflected 12 → 7 → 12, including the upper clamp. This test ran only in the disposable copy. |

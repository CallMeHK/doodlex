# Doodlex

A personal homepage and résumé alongside a real-time tabletop RPG Party Tracker. A GM creates a campaign session and shares its link or alias. Players can track combat, resources, shared notes and inventory in real time. See [Party Tracker access and controls](docs/architecture.md#party-tracker) for session modes, PINs, character transfers and recovery.

[Code map and routes](docs/architecture.md) · [DigitalOcean deployment guide](docs/deployment.md) · [Upgrade plan](docs/upgrade-plan.md) · [Agent instructions](AGENTS.md)

## Local development

The app uses Phoenix 1.8.19, LiveView 1.2.18, Ecto and SQLite. Use the versions in your checkout's `.tool-versions` and check `mix.exs` before compiling. The local pins match the production builder (Elixir 1.20.5 and Erlang/OTP 28.5.0.11). With mise, run `mise install` for the selected versions and use `mise exec -- mix ...` if needed. Use Hex 2.8.0 and Rebar 3.28.0 as pinned in [the builder](ops/Containerfile). Install a C and C++ toolchain for native dependencies. The browser suite uses Node 26.15.1 with npm 11.21.3.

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

**Demo data** — On a fresh disposable local checkout, `mix setup` combines dependencies, database setup, [seeds](priv/repo/seeds.exs) and asset setup/build. It creates a superuser and two ordinary accounts with publicly known credentials. Keep this data local. Repeated seeds can fail on existing accounts or aliases. Never seed production.

To try the tracker with demo data, enter `test_alias` for a five-character roster or `test_alias_blank` for an empty one. Open a character in a second tab. Change HP there, verify the roster updates, then use **Toggle HP Buttons** on the roster to test the reverse direction. Reload to check persistence. Superusers manage sessions at `/party-tracker/session/all` and `/party-tracker/session/create`.

## Where to work

| Area | Source |
| --- | --- |
| Boot, persistence, accounts, tracker | [lib/doodlex](lib/doodlex), [migrations](priv/repo/migrations) |
| Requests, templates, LiveViews, access | [lib/doodlex_web](lib/doodlex_web), [router](lib/doodlex_web/router.ex) |
| Runtime and build settings | [config](config), [Mix aliases](mix.exs), [lockfile](mix.lock) |
| Browser assets | [assets](assets), [static files](priv/static), [résumé source](lib/doodlex_web/controllers/resume_html.ex) |
| Tests and fixtures | [test](test), [support](test/support) |
| Production entry point | [systemd](ops/doodlex.service) runs the [release launcher](rel/overlays/bin/server) behind nginx. |

Mix manages Tailwind 4.3.5 and esbuild 0.28.2. Both CSS profiles load [shared sources and variants](assets/css/common.css) and the [icon plugin](assets/icons.cjs). Only the account profile includes Preflight and the forms plugin. See the [Tailwind 4 browser requirements](https://tailwindcss.com/docs/upgrade-guide#browser-requirements). No separate npm install is part of setup. Most files in `assets/` are vendored Heroicons. Dev watchers rebuild JS and the default Tailwind profile (`utilities.css` for the tracker). Run `mix tailwind admin` for account-page `app.css` changes or `mix assets.build` for both profiles and JS. Outputs go to `priv/static/assets/`. Some older digested files outside that directory are tracked.

## Production

The [deployment guide](docs/deployment.md) covers the verified launch chain, migration behavior, asset build, checks and recovery. Local Podman builds an Ubuntu 22.04 Mix release. The single DigitalOcean droplet runs the extracted archive and keeps SQLite outside the release tree. **Keep local setup and seed commands off production.** Check toolchain compatibility before deploying changes to `.tool-versions` or `mix.exs`.

### Deploy from this workstation

Run `./review --install` once per clone and again when upgrading from the old review-only hook. With the intended release [committed](#versioned-commits) on `master`, run the [local checks](#verification), push through independent review, then deploy with the [production browser checks](#production-browser-checks).

```sh
mise exec -- ./release --smoke
```

Git stops a rejected push before updating the remote. The release hook runs read-only preflight, checks, review and the Podman build concurrently and requires all four to pass before publishing. The [deployment guide](docs/deployment.md#one-command-deployment) explains the build, backup, systemd switch and checks. Use `./deploy --rollback --smoke` to return to the previous compatible release.

Open [the local health page](http://localhost:4000/health) to see website status, database connectivity and the running application's version. The production page uses the same path. Both healthy and degraded pages show the version and a fresh UTC timestamp.

### Versioned commits

Stage your intended files and run [`./commit`](commit) from the project root. Choose the impact explicitly. The helper stages [`VERSION`](VERSION) and adds two Git message trailers to the commit.

```sh
git add path/to/changed-file
./commit minor "Show the release on the health page"
```

| Impact | Use for | Example from 0.1.0 |
| --- | --- | --- |
| `patch` | Fixes, tests, docs and maintenance | 0.1.1 |
| `minor` | Backward-compatible features | 0.2.0 |
| `major` | Breaking changes | 1.0.0 |

For that example the trailers are `Impact: minor` and `SemVer: 0.2.0`. These travel with each commit. There are no separate release tag refs. Native `git commit` also works if both trailers and the staged version are correct.

On a tracked branch the helper starts from the published version. All pending commits share one release bump, upgraded if a later commit has a larger impact. A patch followed by a feature and another patch goes from 0.1.0 to 0.2.0. The next patch after that push becomes 0.2.1. A rejected push leaves the remote version unchanged. Use `git push -u origin BRANCH` for a new branch to establish tracking.

The commit hook checks the proposed version. The push hook verifies every new commit and the destination version before requesting review. A failed check leaves history intact. No-op pushes, tags and deletions do not publish releases.

### Independent review before push

The [review script](review) needs Git, Python 3.12+ and a signed-in Codex CLI on the workstation. Check `codex login status` before your first push. The installer preserves existing hooks and custom hook paths. The hook runs locally on branch pushes, uses Codex inference and needs no GitHub Actions or software on the droplet.

The installer copies the commit checker, reviewer and rubric into the clone's Git directory so switching branches cannot replace them. After reviewing changes to those tools, run `./review --install` again to adopt them. The hook checks for private filenames such as `.secret`, `.local-ops/` and SQLite files throughout outgoing history. If a private file was committed, remove it from the unpublished history before retrying. This check cannot detect secrets embedded in arbitrary code.

Git supplies each outgoing branch tip and its previous remote commit. A fresh, read-only Codex session uses the [Doodlex review skill](.agents/skills/doodlex-review/SKILL.md) to inspect their combined diff and the committed source. Local edits and ignored files stay out. `./review` previews `origin/master` to `HEAD` without pushing. Use `./review BASE TIP` for another committed range. A preview never exempts a push from review.

| Result | Next step |
| --- | --- |
| Approved, including any P2–P4 advice | Git proceeds. Consider suggestions separately. |
| Rejected for a P0 or P1 regression | Check the reported location, trigger and fix. Correct the issue or demonstrate the intended behavior with a regression test. Commit, retest and push the revised range. |
| Incomplete review | Git stops. Resolve CLI, authentication, missing Git history or response errors and retry. |

The [hook tests](test/review_test.exs) use local Git remotes and a stand-in reviewer. Run them with `mix test test/review_test.exs` without a Codex account.

## Verification

Run **`mise exec -- ./check`** from the project root on this workstation. With Elixir, Erlang, Node and npm already on PATH, use `./check`. The [script](check) runs the Python 3.11+ deployment tests and ExUnit, builds the browser assets and runs headless Chromium. It exits on failure. Only the explicit `prod` mode contacts the live site. No GitHub Actions setup is required.

For a new checkout, install the Mix dependencies and asset tools above, then install the test-only dependencies with the pinned Node and bundled npm. Repeat after changing the Playwright version.

```sh
npm --prefix test/browser ci
npm --prefix test/browser run install-browser
```

| To check | Command |
| --- | --- |
| Full pre-push checks on committed HEAD with verified dependency and asset caches | `./check release` |
| Rebuild test dependencies and assets and run the same release checks | `./check release --cold` |
| Critical and main workflows locally | `./check p0 p1` |
| One priority locally | `./check p2` |
| All Elixir tests | `mix test` |
| Critical Elixir tests | `mix test --only priority:p0` |
| Session and character logic | `mix test test/doodlex/party_tracker_test.exs test/doodlex/table_test.exs` |
| Tracker access and LiveView events | `mix test test/doodlex_web/live/party_tracker_test.exs` |
| Chromium only, after building assets | `npm --prefix test/browser test` |
| Two-tab synchronization only | `npm --prefix test/browser test -- -g "hit points"` |

ExUnit uses Ecto SQL Sandbox and `doodlex_test.db`. Keep tests that write to SQLite serial. To reproduce a failure, use the test seed printed by ExUnit, for example `mix test --seed 42 --max-cases 1`.

[Local Playwright](test/browser/playwright.config.js) starts a separate [test server](test/browser/server.exs) on `127.0.0.1:4002` with a fresh in-memory SQLite database. Keep that port free. It runs migrations and creates test fixtures. The [local workflows](test/browser/site.spec.js) cover alias lookup, real-time HP updates across tabs, reload persistence, GM login and campaign edits, logout, guest character management, cancellation and responsive images. The [tracker workflows](test/browser/party.spec.js) exercise combat, PIN claims, transfers and campaign management. The [public checks](test/browser/public.spec.js) also run locally.

Failed local browser tests retain a trace under `test/browser/test-results/`. For `./check release`, failed runs print the private results directory under `tmp/release-check/failure-*/test-results/` before the snapshot is removed. From `test/browser`, open one with `npx playwright show-trace <path-to-trace.zip>`. Keep these traces private.

### Test priorities

Give each test one priority based on the impact of a regression. Use `@tag priority: :p1` above an ExUnit test or `{ tag: '@p1' }` in Playwright. Combine any levels with spaces, for example `./check p1 p3`. Run the full suite before deployment.

| Priority | What a failure puts at risk |
| --- | --- |
| P0 | Site availability, access controls, or integrity of shared data |
| P1 | Main workflows such as joining a campaign, character management and password recovery |
| P2 | Supporting behavior, validation and recovery from stale links or bad input |
| P3 | Secondary interactions, cancellation and user feedback |
| P4 | Low-impact details such as banner breakpoints or legacy response text |

### Production browser checks

Set `DOODLEX_URL` to the public HTTPS origin or put it on one line in the ignored `.local-ops/site-url`. The environment variable takes precedence. Run from the workstation with the browser dependencies installed.

| Command | Effect |
| --- | --- |
| `./check prod --list` | Preview the selected tests offline |
| `./check prod` | Check the current live site without deploying |
| `./deploy --smoke` | Deploy, verify the health page, then run the same browser checks |

The [production configuration](test/browser/production.config.js) runs only P0 or P1 cases explicitly tagged `@prod` in `public.spec.js`. It checks the uncached health page and database status, navigation to the tracker and résumé, LiveView connections, guest redirects, and fingerprinted CSS and JS on both layouts. It uses anonymous browser contexts, with no login, form submissions, campaign links, test fixtures or Mix startup. Workflows that modify data stay local regardless of priority.

Both modes serve Pico CSS from pinned test packages, so the checks skip CDN availability. Production traces are disabled. The checks exercise public HTTPS and WebSockets. Review systemd, migrations and the deployed SHA separately in the [deployment guide](docs/deployment.md#one-command-deployment).

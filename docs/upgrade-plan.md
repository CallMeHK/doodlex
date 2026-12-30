# Doodlex upgrade plan

Audited 2026-12-30 against `bdac197` (0.3.13). **Start with the web stack on the existing release runtime.** Ship the database fixes promptly after it. Keep the operating system, language runtime and visual changes independently reversible. No new GitHub infrastructure is required.

## What needs attention

- All 22 direct Mix dependencies have newer releases. Nine current requirements exclude the newest versions. The [full inventory](dependency-inventory.md) covers all 52 locked packages, including transitive dependencies, and three prospective additions.
- Of 44 packages in the production dependency tree, 15 locked versions match Hex advisory records. These are triage candidates. Reachability depends on configuration and use. Prioritize [Phoenix](https://hex.pm/packages/phoenix/1.7.10/advisories), [LiveView](https://hex.pm/packages/phoenix_live_view/0.20.2/advisories), their HTTP dependencies and rendering. Even [LiveView 0.20.17](https://hex.pm/packages/phoenix_live_view/0.20.17/advisories) has advisory matches. Check the [upstream advisories](https://github.com/phoenixframework/phoenix_live_view/security) when picking the release.
- Installed Hex 2.3.1's `mix hex.audit` reported a retirement, [Earmark](https://hex.pm/packages/earmark/1.4.46/advisories). Its latest release is retired too. Check release-specific security metadata separately. The browser npm audit reported zero vulnerabilities.
- Both proposed dependency sets resolved in disposable snapshots on Elixir 1.18.2 / OTP 27.2.4. The priority set (49 packages) passed `mix deps.get --check-locked`. The target has 48. Neither set had matching Hex advisories at audit time. Recheck before shipping. This is a registry snapshot, with no assurance about unreported issues or native libraries.

**Compile trial.** The web-only intermediate set and the full target both completed `MIX_ENV=test mix compile` with warnings against unchanged application sources. The target still calls missing `Earmark.as_html/1` and `/2`. Replace those calls before shipping or the résumé can fail at runtime. Also address the Gettext deprecation, undeclared `finput` placeholder and LiveView HP template variables. A TLS alert appeared during the target build. Verify dependency fetches and native binaries in a clean builder. The priority set was checked for resolution only. No application tests, browser tests or production builds ran for this plan.

## Recommended release order

### 0. Establish a reproducible baseline

1. Reconcile the committed `.tool-versions` (Elixir `main-otp-26`, OTP 26.2.1) and `mix.exs` (`~> 1.14`) with [the builder](../ops/Containerfile). The local edits already select 1.18.2 / 27.2.4 and `~> 1.18`. Review them separately and leave unrelated router edits alone. Record exact versions in mise and the builder. Keep the Mix requirement consistent with the tested minimum.
2. Run the current cold suite in a disposable checkout, record counts, warnings, timings and screenshots of both layouts. Remove only the three confirmed unused entries with `mix deps.unlock --unused` (`burrito`, `req`, `typed_struct`). Check the diff and rerun `mix deps.unlock --check-unused`.
3. For each step below, update named packages, inspect the entire lock diff and regenerate assets. The inventory shows results of fresh resolutions. Incremental updates may retain older vulnerable transitive versions. Investigate differences before release.

### 1. Close the web and rendering gaps first

- Move together to Phoenix 1.7.26, LiveView 1.0.22, Phoenix HTML 3.3.5, Phoenix Ecto 4.7.1, Plug Cowboy 2.9.0, Finch 0.25.0, Swoosh 1.32.0 and test-only Floki 0.38.5. Floki 0.35.2 blocked resolution. Review Plug, Plug Crypto, Cowboy, Cowlib, Mint and HPAX against the priority column. Keep Cowboy and the existing mail adapter. Swoosh uses Local here, so assess adapter-specific findings individually.
- This intermediate set compiled in the test environment with warnings. Replace deprecated `push_redirect` and `live_flash` calls. Follow the [LiveView 1.0 migration](https://phoenix-live-view.hexdocs.pm/1.0.9/changelog.html). Replace `phx-feedback-for` in [core components](../lib/doodlex_web/components/core_components.ex) with `used_input?/1` error filtering and remove the obsolete Tailwind variant. Rebuild the Phoenix, HTML and LiveView clients imported by [app.js](../assets/js/app.js) from Mix dependencies.
- Test direct requests, connected mounts, reconnects and privileged events as guest, ordinary user and superuser. Cover session management, dashboard and thermostat. Keep guest alias access and two-tab HP updates working. Verify untouched fields, invalid submissions, login, reset and existing signed sessions. Preserve salts and cookie settings.
- Replace the sole Earmark caller in [the résumé](../lib/doodlex_web/controllers/resume_html.ex). Prefer a reviewed HEEx template for this static content. Preserve the existing Markdown source if it remains the authoring format by generating a reviewed static page from it instead. Document the chosen source of truth, remove the raw Markdown helper and dependency, and compare text, embedded HTML, styling and PDF links.

### 2. Finish the priority set with SQLite

Upgrade Ecto SQL to 3.15.0, Ecto SQLite3 to 0.27.0 and Jason to 1.4.5 together. The old Jason 1.4.1 conflicted with Decimal 3. Verify Ecto 3.15.0, Decimal 3.2.1, DBConnection 2.10.3 and Exqlite 0.44.0. A fresh web-only resolution also advanced Exqlite, so **run these checks at the first driver change**. The web-only trial still had Ecto and Decimal advisory matches.

Use empty and populated disposable databases created by the previous release. Run pending-migration checks, integrity checks, account and session lookups, HP writes, reloads and concurrent browser activity. Repeat the lock-sensitive tests with serial SQLite writers. Exercise WAL backup and reopen the upgraded fixture with the old release. Check direct Exqlite calls in [the release rehearsal](../ops/test-release) and Python SQLite backups in [activation](../ops/activate.py). Expect no application schema change. Separate any required migration and plan its recovery before proceeding.

### 3. Complete the application upgrade

Use the target column in small groups. Verify each intermediate resolution. Only the combined target was solved for this stage.

- Change [Gettext](../lib/doodlex_web/gettext.ex) to `use Gettext.Backend, otp_app: :doodlex` and callers to `use Gettext, backend: DoodlexWeb.Gettext`. Check translated errors and pluralization with Gettext 1.1.0.
- Follow the [LiveView 1.1](https://phoenix-live-view.hexdocs.pm/1.1.28/changelog.html) and [1.2](https://phoenix-live-view.hexdocs.pm/changelog.html) changes to 1.2.18. Move tests from Floki to LazyHTML 0.1.17 and check native builds and selector assertions. Upgrade [Phoenix to 1.8.19](https://phoenix.hexdocs.pm/1.8.19/changelog.html), HTML to 4.4.0, LiveDashboard to 0.9.1 and LiveReload to 1.7.0. Preserve existing authentication, routes and both layouts. Test development reload and dashboard metrics.
- Update DNSCluster, Telemetry Metrics, Telemetry Poller and Credo per the inventory. Verify single-node boot without DNS configuration, metric names, and lint differences. Keep formatting churn separate.
- Isolate bcrypt_elixir 4.0.0. Verify hashes created by 3.1.0, failed logins, unknown users, password changes and the 72-byte boundary with multibyte input. Verify the old release can read newly generated hashes. Exercise native code in the extracted artifact. Avoid rewriting stored hashes in bulk.

### 4. Refresh languages and build tools

| Layer | Recommendation | Verification |
|---|---|---|
| Elixir and Erlang | Try Elixir 1.20.5 on OTP 27 first, then [OTP 28.5.0.11](https://www.erlang.org/patches/OTP-28.5.0.11). [Elixir compatibility](https://elixir.hexdocs.pm/compatibility-and-deprecations.html) permits this split. | Resolve new compiler diagnostics. Recompile all native dependencies, check TLS, signed sessions and rollback on the same host ABI. |
| Podman builder | Candidate [Jammy image](https://hub.docker.com/r/hexpm/elixir/tags?name=1.20.5-erlang-28) tag `1.20.5-erlang-28.5.0.11-ubuntu-jammy-20261110` was listed. Verify linux/amd64, pull and pin its digest. | Pin a tested Hex (candidate 2.8.0) and Rebar3 version in place of floating installs. Check cold and warm cache paths and both tool versions in build output. |
| Browser runner | Replace mise's Node 25.2.1 / npm 11.6.2 with [Node 26.15.1 LTS and npm 11.21.3](https://nodejs.org/en/download/archive/v26.15.1). Pin in mise and document how to avoid shell PATH drift. | Run `npm ci`, `npm audit` and `npm run install-browser` in [test/browser](../test/browser). Keep Playwright test, playwright and core together at 1.66.1 for now. Reinstall matched Chromium on each update. |
| Python and operations | Keep workstation Python 3.15.3 and support the droplet's Python 3.10 until host replacement. No new Python packages needed. | Exercise activation under the server interpreter and review tooling locally. Record known-good Podman 6.2.1, Git 2.56.1, rsync 3.5.2 and Codex CLI 0.180.0. Test review output parsing, SSH and rsync compatibility after tool changes. |

The image was checked through registry metadata only. Keep the release self-contained. No Elixir, Node or container runtime installation is needed on the droplet.

### 5. Upgrade browser assets independently

1. Move the esbuild wrapper 0.8.1 → 0.10.1 and binary 0.17.11 → 0.28.2. Rebuild and test JS, CSRF, LiveSocket reconnect and asset digests.
2. Update the Tailwind wrapper 0.2.2 → 0.5.3 separately from CLI 3.3.2 → 4.3.5. First verify [v4 browser requirements and migration steps](https://tailwindcss.com/docs/upgrade-guide). Remain on a patched 3.4 line if older browsers are required. Check explicit config and source discovery, forms, Heroicons, custom variants and both CSS entry points. Compare mobile and desktop screenshots for tracker, accounts, homepage and résumé.
3. For each binary change, reconcile both Tailwind declarations and esbuild in [config](../config/config.exs), binary download formats and checksums in [asset-tools](../ops/asset-tools), cache inputs in [assets](../ops/assets), watchers and rehearsal assertions. Verify `utilities.css` and `app.css` on clean and cached builds. Confirm the empty `assets/package-lock.json` has no consumers before deleting it.
4. Pin or self-host the same Pico versions in production and browser fixtures. Keep separate 1.5.13 and 2.1.1 aliases while the layouts use different majors. Update both templates, [mock routing](../test/browser/support.js) and public checks together. Refresh vendored topbar 2.0.0 → 3.0.1 and Heroicons 2.0.16 → 2.2.0 separately, following the [icon instructions](../assets/vendor/heroicons/UPGRADE.md). Preserve licenses and check icon names and loading indicators.

### 6. Schedule host replacement in parallel

Book Q1 2027 for a separate cutover before [Ubuntu 22.04 standard support ends in May 2027](https://ubuntu.com/22-04). Keep Ubuntu security updates current meanwhile. Rehearse on a replacement Ubuntu 24.04 LTS x86-64 droplet with distro-managed Python, nginx, OpenSSL, systemd, SSH, rsync and SQLite. Test both current and previous Jammy-built archives, native library loading, permissions, service guard, TLS, WebSockets and backups. Move the builder to the new OS only once rollback works.

During authorized cutover, pause writes, stop the old service, take and verify a final SQLite backup including committed WAL data, transfer state and secrets securely, validate the new service and switch traffic. Keep a single writer. Before new writes, traffic can return to the original host. After new writes, reconcile the latest database before switching back. Never serve a stale snapshot.

## Release gate for each batch

1. Add focused P0–P4 tests for each changed behavior. Run `python3 -B -m unittest discover -s ops` for operations changes. Follow [versioned commits](../README.md#versioned-commits) and use `mise exec -- ./check release --cold` on committed HEAD. Require the complete local suite, both asset profiles and a disposable release rehearsal. Compare warnings and test counts with baseline, including any skipped tests.
2. For an authorized release from master use `env DOODLEX_COLD=1 DOODLEX_PODMAN_REMOTE=1 mise exec -- ./release --smoke` on this workstation. Keep independent review, backup, extracted archive verification and every existing gate. Stop on any failed gate. Confirm systemd, the expected version on `/health`, and read-only public P0/P1 browsers. Compare cold and warm timings separately.
3. Watch for reconnect loops, SQLite locks, account failures, HTTP errors and resource pressure before the next batch. Follow the [deployment runbook](deployment.md). Use `./deploy --rollback --smoke` only with authorization and a compatible previous schema. If migration is pending, halt and preserve writes and the guard. Never automatically restore the database.

Repeat the dependency and advisory review monthly and on relevant security notices. Revisit runtime and OS support quarterly. Refresh the inventory when a batch lands.

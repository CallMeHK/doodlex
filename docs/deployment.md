# DigitalOcean deployment

**Verified by read-only SSH on 2026-12-30.** The droplet runs a single Phoenix instance from a Git checkout. The live checkout was clean on `master` at [5611f9b](https://github.com/CallMeHK/doodlex/commit/5611f9b4e3508dd76774a452bfc9a78cd62cc858), matching GitHub that day. This is a snapshot. Check for drift before the next deployment.

This guide separates the original inventory from the new deployment script. No deployment, restart, migration or restore was performed during inventory. On the operator's workstation, the ignored file `.local-ops/droplet.md` holds the host-specific paths, access instructions and findings.

## What runs

```text
Browser
  → nginx on 80/443, HTTPS redirect and TLS termination
  → HTTP/1.1 on 127.0.0.1:4000, including /live/websocket upgrades
  → Cowboy / DoodlexWeb.Endpoint → LiveView, controllers and static files
  → Doodlex.Repo → SQLite in the project root

PM2 → Bash → prod_start.sh → asdf Mix → BEAM
```

| Layer | Evidence and consequence |
| --- | --- |
| Host | Ubuntu 22.04.5 LTS, one CPU, about 1 GiB RAM, 25 GiB root disk. Check free memory and disk before on-host builds. |
| Supervisor | PM2 manages a single forked Bash launcher with automatic process restart and file watching off. Its PID file names the shell. Inspect the child BEAM and HTTP listener to confirm readiness. A Git pull alone leaves the running VM in place. |
| Launcher | [prod_start.sh](../prod_start.sh) sets `MIX_ENV=prod` and runs `/root/.asdf/shims/mix phx.server`. It relies on its working directory and inherited environment. It does not fetch code or build assets. The droplet does not use a Mix release. |
| Toolchain | Erlang/OTP 26.2.1, asdf Elixir `main-otp-26` reporting 1.17.0-dev at source revision `0586b37`. Compiled packages include Phoenix 1.7.10, LiveView 0.20.2, Ecto 3.11.1 and ecto_sqlite3 0.14.0. |
| Proxy | nginx forwards Host, client IP and scheme, supports WebSocket upgrades and sets a 360-second upstream read timeout. The site also routes unrelated services. Preserve those location blocks. Certbot uses the nginx plugin with an enabled systemd timer. |
| Data | The running VM had five connections to `doodlex.db` plus open `-wal` and `-shm` files in the checkout. A separate dev database exists. All seven [migrations](../priv/repo/migrations) through `20250216214636` were applied. |
| Files | Phoenix serves `priv/static`. The [résumé reader](../lib/doodlex_web/components/core_components.ex) resolves Markdown relative to the process working directory. Replacing the whole checkout can lose production state. |

## How updates reached the droplet

Git reflog shows fast-forward pulls from GitHub. On 2025-02-17 the two newest pulls landed at 09:21 and 09:54 UTC. The session alias migration ran at 09:25, the LiveViews touched by the final commit compiled at 09:54, and PM2 restarted the app at 09:55. A later VM start on 2026-09-11 used the same checkout. Process start time and deployed revision date answer different questions.

Historical commands included `git pull origin master`, on-host Mix tasks and `pm2 restart prod_start`. Earlier changes used individual dependency, compile, migration and digest steps. Later commands included production `mix setup`. **Do not replay that shortcut.** The [Mix aliases](../mix.exs) run `ecto.setup`, including [seeds](../priv/repo/seeds.exs) with public demo credentials and non-idempotent sample campaigns. They build plain assets without refreshing the production digest. No tracked CI deployment workflow or active checkout hook was found.

### Startup and configuration

- [Application](../lib/doodlex/application.ex) passes `skip: true` to Ecto Migrator when `RELEASE_NAME` is present, despite the adjacent comment. It was absent in the running process. **A restart can migrate the live database.** The unused [release overlays](../rel/overlays/bin) have a separate `bin/migrate` calling [Doodlex.Release](../lib/doodlex/release.ex).
- [Runtime config](../config/runtime.exs) requires a stable `SECRET_KEY_BASE`. The current process inherits it from PM2. A fresh SSH command does not. Keep secret values out of commands, logs and Git. Preserve the existing environment across restarts.
- Without overrides, `DATABASE_PATH` resolves to the project-root `doodlex.db`, `POOL_SIZE` is 5 and `PORT` is 4000. The fallback path makes the later missing-path error unreachable. The HTTP listener binds a wildcard address even though nginx connects via loopback.
- `PHX_HOST` controls generated HTTPS URLs on port 443. Its fallback is `example.com`. Test absolute links separately from browser navigation. Production sets `check_origin: false`. Assess the proxy, firewall and origin policy together before changes.
- Any set `PHX_SERVER` string enables serving. The Mix server task already enables it. `DNS_CLUSTER_QUERY` is optional. [Production config](../config/prod.exs) configures Finch and disables Swoosh local storage while the [mailer config](../config/config.exs) selects Local. External mail delivery remains unverified.

### Static assets

[Production config](../config/prod.exs) reads `priv/static/cache_manifest.json`. The installed manifest was dated 2024-07-09 and all 14 referenced files existed. The non-fingerprinted bundles were rebuilt on 2025-02-17. Access logs show requests for the older fingerprinted files. A separate local build of `5611f9b` using matching tool binaries reproduced the deployed digests of `app.js` and `utilities.css`. The served `app.css` differed and lacked ten simple selectors present in the newer plain CSS. This finding alone does not establish a visible regression.

Use `./deploy` on this droplet. The standard `mix assets.deploy` alias digests the entire live static directory. Phoenix reads its inputs into memory, which exhausted the droplet's RAM when unrelated media was present. The script runs the same minifiers but stages only Git-tracked static files and the three generated bundles as inputs to `mix phx.digest`. Existing host-only files stay in place. Check the manifest before restart and actual asset URLs afterwards.

## One-command deployment

Install the local commit and [review hooks](../README.md#independent-review-before-push) with `./review --install`, including on clones with the old hook. Use [versioned commits](../README.md#versioned-commits) on `master`. The last unversioned Doodlex commit is `a20c78e` with a baseline of 0.1.0. No history rewrite is needed.

```sh
mise exec -- ./check && git push origin master && ./deploy --smoke
```

Git calls the hook before it updates a branch. Existing branches use the previous remote tip. A new topic branch uses its common ancestor with the destination remote's tracked `master`. A separate push URL, unknown destination, new master or missing common ancestor triggers a full review. Each distinct range gets a fresh read-only Codex reviewer after local privacy and release checks. Tags and branch deletions are skipped.

Every new commit must carry one `Impact` and one numeric `SemVer` trailer matching its own `VERSION` file. The tip must advance by at least the largest impact since the destination tip. This permits a secondary remote to catch up on multiple releases. Invalid metadata, P0/P1 findings and incomplete review stop the entire push. Fix invalid metadata on the unpublished commit itself. For code defects, correct the issue, retest and commit the correction before pushing again. P2–P4 suggestions can wait.

Keep the commands chained so a failed review or push stops deployment. The hook is local to this clone. GitHub web edits, other clones without the hook and clients that skip hooks fall outside it. Running `./deploy` separately checks the pushed revision and starts deployment without performing a retrospective review.

The installer preserves unrelated hooks. For manual integration, pass the message path to `./commit --check-message "$1"` from commit-msg. For pre-push, save Git's reference updates once, then feed the same bytes to your other hook and `./review --pre-push "$1" "$2"`. These arguments identify the remote and destination URL. Propagate either failure. The reviewer reads a Git diff and a `git archive` snapshot. Revisit snapshot generation if adding `export-ignore` or `export-subst` attributes, since those can omit or rewrite context files.

[The script](../deploy) requires the existing SSH alias `doodlex`, agent access, a known host key and the original PM2/asdf installation. Set `DOODLEX_URL` to the public HTTPS origin or put that origin on one line in the ignored file `.local-ops/site-url`. Without a URL the default command checks only the droplet's loopback listener. The original workstation has a site URL configured.

The `--smoke` flag adds browser verification. Install the [browser dependencies](../README.md#verification) on the workstation first. The flag validates the HTTPS origin and lists the eligible checks before SSH. After the public health check passes, it runs `./check prod` from the workstation. If the browser suite fails, the deployment has already happened. Inspect the failure and rerun `./check prod` without restarting the server.

To preview the tests offline, run `./check prod --list`. Only [anonymous P0/P1 checks](../README.md#production-browser-checks) marked `@prod` are eligible. They exercise HTTPS, guest access, LiveView WebSockets and digested assets. The local `./check p0 p1` selection includes writes to disposable test data and stays on the workstation.

**Before running**, review changes to migrations, assets, runtime, configuration and dependencies. Run the [local suite](../README.md#verification) with `mise exec -- ./check` and plan for a brief interruption. The current toolchain cannot run the workstation's pending Elixir 1.18 changes. Confirm adequate free memory and disk. Plan independent backups and a maintenance window for schema changes. The script keeps serving requests during the build, so the pre-build snapshot can predate later writes.

1. The script deploys local HEAD only if it matches the droplet's fresh fetch of GitHub `master`. It locks the deployment, checks for a clean server checkout, a fast-forward and unchanged runtime pins, and verifies the active process and SQLite file. Uncommitted workstation changes are excluded.
2. Before updating files it makes a private, timestamped SQLite backup and copies the old asset manifest under `~/backups/doodlex/` on the droplet. It restores the database into memory and checks integrity and migration metadata. These on-host copies accumulate until deliberately archived or removed. Keep independent off-host backups.
3. It fast-forwards the existing checkout, fetches production dependencies when Mix inputs change, compiles, installs missing asset tools and builds the scoped asset digest described above. It checks the bundles and tracked changes. Equivalent gzip output for already tracked assets keeps its original bytes. If the build fails, the checkout may have advanced while the old VM is still running. Inspect both before retrying.
4. It refreshes the OTP application version and restarts the existing PM2 entry with the retained environment. Startup applies pending migrations. It waits for the old VM to exit and the rendered `/health` page to show **All systems operational** and the committed version. Public HTTPS and the optional browser smoke check verify that same version. A standalone `./check prod` checks the version format without assuming the local branch is deployed.
5. Verify the SHA and check the affected public pages and assets. For tracker changes check a connected LiveView. Record the deployment time, backup location and outcomes privately. A failed check exits nonzero and does not automatically roll back data or code.

## Recovery

- **502 or unavailable app.** Check the PM2 daemon, launcher, BEAM child, listener and boot logs before changing nginx. PM2's process restart setting operates while the daemon is alive. Automatic recovery after reboot was not established.
- **Bad build or assets.** Halt the cutover. Restore the known-good revision with its matching dependencies, static files and manifest. Confirm compatibility with the current schema before starting it. Preserve ignored state. Avoid destructive Git cleanup or replacing the live directory.
- **Migration failure or incompatible schema.** Keep writes stopped. Record applied versions and preserve the failed state. Decide between a reviewed forward fix and restoring the validated database with its matching code. Account for writes since the recovery point. A Git rollback cannot undo a database migration.
- **Lost process definition.** Verify the saved PM2 definition, scope of every entry, secret source, runtime and migration implications before any authorized resurrection. Do not start a parallel server or enable an old service unit based on its name.

# DigitalOcean deployment

One Ubuntu 22.04 amd64 droplet runs an extracted Phoenix release under [systemd](../ops/doodlex.service). nginx handles TLS, HTTP redirects and LiveView WebSocket upgrades to 127.0.0.1 port 4000. Preserve the other proxy locations and Certbot timer. Host history and access details stay in the ignored `.local-ops/droplet.md`.

## One-time PM2 cutover

**Run this once before the first routine deploy on the original droplet.** The old PM2 launcher uses Mix, the checkout database and an inherited signing key. Keep it serving until step 5. Use the reviewed deployment tools on the workstation, and a private root shell on the droplet. Stop on any failed check. Do not repeat these steps on an initialized systemd host.

1. Pause other deployments and hold the old checkout's `.git/doodlex-deploy.lock` with `flock`. Check the PM2 launcher PID and its BEAM child, working directory, open SQLite file descriptors, active listener and checkout SHA. The supported baseline is `9684f0b5ce6a3e4316c71cb537a585c1855a50b3`, version 0.2.0. Confirm its migration files match the live history. Check free disk, keep the old checkout intact and confirm the PM2 command can restart that exact entry with its retained environment.
2. On the workstation run `mkdir -p tmp` and `./ops/build 9684f0b5ce6a3e4316c71cb537a585c1855a50b3 tmp/baseline.tar.gz`. The builder adds a relative bin/priv link for this legacy résumé reader. Record `sha256sum tmp/baseline.tar.gz`. Transfer the tarball, [unit](../ops/doodlex.service) and [activation helpers](../ops/activate.py) over SSH into an empty mode 0700 staging directory on the server. Keep that directory outside the release tree.
3. Create a system user and group named doodlex with home /var/lib/doodlex and no login shell. Create the state directory owned by doodlex mode 0700, /opt/doodlex/releases owned by root mode 0755, and /etc/doodlex owned by root mode 0700. Read SECRET_KEY_BASE directly from the verified live BEAM's NUL-delimited /proc/PID/environ on the host. Write that same value and the HTTPS hostname PHX_HOST into /etc/doodlex/environment mode 0600. Validate the key format for systemd first. Never print it, use shell tracing, transfer it to the workstation or assume the checkout's .secret matches.
4. In the private staging directory use Python to call `activate.unpack(sha, "0.2.0", archive_path, digest)` with the full verified SHA, a pathlib.Path and the workstation checksum. Pass its returned path to `activate.switch(activate.CURRENT, target)`. Install the unit as root mode 0644 and run `systemctl daemon-reload`. Keep it disabled for now. Use `activate.snapshot(live_path, backup_path)` for a new private backup. Verify its returned versions equal `activate.migrations(target)`. Rehearse bin/migrate and bin/server as doodlex in a private systemd network namespace with disposable SQLite and writable RELEASE_TMP. Check /health and /resume there.
5. Recheck the original process, key and paths. Take a verified pre-stop snapshot. Stop only the existing entry with `pm2 stop prod_start`, confirm the BEAM exited and port 4000 is free. Make another verified snapshot with SQLite's backup API after the last write. Compare its migration set again. **Install that final snapshot** as /var/lib/doodlex/doodlex.db mode 0600 owned by doodlex, only into empty state with no sidecars. Do not copy just the original main database file.
6. Run `systemctl start doodlex`, then `activate.healthy(target)` from the staging directory. Check public HTTPS, version 0.2.0 and `./check prod`. Enable the healthy service with `systemctl enable doodlex`. Retire the PM2 entry and any saved startup definition for it, preserving unrelated services. Keep the final SQLite backup private. Routine deployment now has a known working previous version available.
7. If cutover fails before any new writes, stop and disable systemd, confirm there is no listener or writer, then restart the retained PM2 entry with its original environment and verify the site. If the new service could have accepted writes, preserve both database sets including sidecars. Reconcile them before any fallback. Never put the stale checkout back in service blindly. After a successful cutover use release rollback below.

## One-command deployment

Requires the initialized systemd layout above. Use the first-time procedure if PM2 still owns the listener.

Install the local commit and [review hooks](../README.md#independent-review-before-push) with `./review --install`, including on clones with the old hook. Use [versioned commits](../README.md#versioned-commits) on `master`. The last unversioned Doodlex commit is `a20c78e` with a baseline of 0.1.0. No history rewrite is needed.

```sh
mise exec -- ./release --smoke
```

Use this command on local master with origin set to `https://github.com/CallMeHK/doodlex.git` and an up-to-date origin/master tracking ref. For the local Podman socket run `env DOODLEX_PODMAN_REMOTE=1 mise exec -- ./release --smoke`. The release command checks the installed hooks against the committed tools. When changing the hooks or rubric, first run `./review origin/master HEAD` and resolve any rejection before refreshing with `./review --install`.

Git negotiates the exact outgoing master update. The installed hook verifies that range, privacy and metadata, then runs read-only SSH and smoke selection preflight, full checks, independent review and Podman build concurrently for the same SHA. It waits for all four and rejects a changed HEAD or missing archive. A failed gate can leave other jobs running until they finish. The temporary archive is discarded on exit. On success the deployer verifies GitHub master and reconstructs the exact tested tree. Use `./deploy --smoke` for an already published commit, including retries after upload failures. Ordinary pushes retain the independent reviewer alone alongside metadata and privacy checks.

[Release checks](../ops/release_check.py) export committed HEAD into a new temporary directory. After one app compile, ExUnit runs alongside asset building and then Chromium. The script waits for both results, even on failure. The local check script unsets PHX_SERVER to reserve port 4002 for Playwright. Browser startup requires a successful asset build and uses a separate in-memory database. Release checks run the full suite, including fresh app compilation, disposable SQLite, both Tailwind profiles, JS and Chromium. npm installs from the browser lockfile. Local edits stay out of the snapshot. Use plain `./check` when testing uncommitted changes.

Both the snapshot and Podman run [the shared asset installer](../ops/asset-tools). It checks SHA-256 before executing copied or downloaded Linux x86-64 tools, replaces stale copies inside the snapshot and verifies both tools again after Mix setup. Update the URLs and digests together with the versions in `config/config.exs`.

[Asset caching](../ops/assets) uses a private host directory under tmp/release-check and a locked Podman cache mount for minified production outputs. Each CSS profile and JS bundle has its own checksum and input stamp covering tool binaries, toolchain, locked dependencies, task configuration, assets and build environment. Both CSS profiles also track template sources. Update the keys when adding inputs. Missing or corrupt entries rebuild. Production digest generation and archive rehearsal run on every build. Use `env DOODLEX_COLD=1 mise exec -- ./release --smoke` to bypass both asset caches and the Podman app seed. Use `./check release --cold` to rebuild local dependencies and assets.

When local release browser tests fail, the checker prints a private directory under `tmp/release-check/failure-<revision>-*/test-results/`. Use an absolute trace path with `npx playwright show-trace` from `test/browser`. Remove private failure directories once debugging is complete. Production tracing stays disabled.

The first run compiles locked Mix test dependencies. Later runs reuse a checksum-verified archive of dependency sources and compiled libraries in `tmp/release-check/`. The key covers mix.exs, mix.lock, config, .tool-versions, runtime and compiler versions, architecture, libc and build flags. A mismatch or corrupt archive triggers a rebuild. The app, consolidated protocols, static bundles, databases and test results are excluded. This private per-clone cache never enters the Podman build. Use `mise exec -- ./check release --cold` after changing system libraries or to diagnose a suspect cache. Keep port 4002 available.

Git calls the hook before it updates a branch. Existing branches use the previous remote tip. A new topic branch uses its common ancestor with the destination remote's tracked `master`. A separate push URL, unknown destination, new master or missing common ancestor triggers a full review. Each distinct range gets a fresh read-only Codex reviewer after local privacy and release checks. Tags and branch deletions are skipped.

Every new commit must carry one `Impact` and one numeric `SemVer` trailer matching its own `VERSION` file. The tip must advance by at least the largest impact since the destination tip. This permits a secondary remote to catch up on multiple releases. Invalid metadata, P0/P1 findings and incomplete review stop the entire push. Fix invalid metadata on the unpublished commit itself. For code defects, correct the issue, retest and commit the correction before pushing again. P2–P4 suggestions can wait.

A failed review or push stops deployment. The hook is local to this clone. GitHub web edits, other clones without the hook and clients that skip hooks fall outside it. Running `./deploy` separately checks the pushed revision and starts deployment without performing a retrospective review.

The installer preserves unrelated hooks. For manual integration, pass the message path to `./commit --check-message "$1"` from commit-msg. For pre-push, save Git's reference updates once, then feed the same bytes to your other hook and `./review --pre-push "$1" "$2"`. These arguments identify the remote and destination URL. Propagate either failure. The reviewer reads a Git diff and a `git archive` snapshot. Revisit snapshot generation if adding `export-ignore` or `export-subst` attributes, since those can omit or rewrite context files.

### Workstation

Install rsync on the workstation. The [release tests](../ops/test_speed.py) run it locally even when you select a full archive upload.

The default staged transfer also requires rsync on the droplet. Preflight checks for it before Git publishes. If the droplet lacks rsync, run `env DOODLEX_FULL_UPLOAD=1 mise exec -- ./release --smoke` to send the full archive over SSH.

Use Git, SSH with the pinned `doodlex` host key and agent, curl, tar, sha256sum and local rootless Podman on x86-64 Linux. Install the [test dependencies](../README.md#verification). Put the public HTTPS origin in `.local-ops/site-url` or set `DOODLEX_URL`. Smoke mode validates the test selection and URL alongside the read-only SSH revision check. Plain `./deploy` skips browser checks and only checks public HTTPS if configured.

On this workstation Codex may lack permission for nested user namespaces. With the local user Podman socket active, use `env DOODLEX_PODMAN_REMOTE=1 ./deploy --smoke` from Fish or sh. Keep the socket private and local. No registry push, VM, CI runner or container runtime on the server is required.

The deployer uses a private SSH control socket per run and closes it after remote cleanup, including on failure. A three-minute idle timeout covers interrupted runs. Production Playwright uses six workers across the six anonymous checks while curl independently verifies the public page. Both checks must pass. Local Playwright uses three workers with independent browser contexts and separate rosters for HP changes, character creation and deletion cancellation. Keep each mutating workflow isolated. The in-memory server serializes database access through one connection. The offline Git hook tests use separate temporary repositories in asynchronous ExUnit modules, while SQLite writers remain serial.

During a release the host test VM and Podman app compilation each use four Erlang schedulers with idle spinning disabled. The host respects an existing `ERL_FLAGS` setting. Standalone checks, dependency cache inputs, the archive rehearsal and the droplet runtime retain their usual settings.

### What changes

1. [deploy](../deploy) checks the active SHA, fast-forward ancestry, committed version and GitHub master. Repeating the current SHA checks health, the running process and the live SQLite migration versions against the packaged migrations without restarting or taking a backup. Commit changes to deployment tools first. Other working edits stay local.
2. [ops/build](../ops/build) exports only committed app inputs. The [Containerfile](../ops/Containerfile) uses Jammy, OTP 28.5.0.11 and Elixir 1.20.5 with locked dependencies. The placeholder VERSION lets Podman reuse the dependency layer. An immutable layer compiles the app with the placeholder. Changes to source, config, assets, priv or earlier layers invalidate it. The final pass installs the real VERSION, recompiles affected modules and regenerates the application metadata. Keep compile-time version reads marked with @external_resource. Always use ops/build to prepare that context. The final Mix invocation compiles, prepares assets and assembles the release. The same layer packages with gzip level 1 and rehearses the archive. The extracted archive must serve the expected application version. Keep the OS, architecture, toolchain and native libraries compatible when upgrading.
3. [The build test](../ops/test-release) extracts the archive into a temporary directory, initializes WAL on a fresh SQLite file before the migration pool opens, checks bcrypt and every digested manifest entry including both CSS profiles and JS, starts Phoenix and requests the versioned health page and résumé. Migrations must pass without a SQLite lock, even if Ecto recovers. Run `./ops/build HEAD tmp/release.tar.gz` locally to rehearse after creating `tmp/`. Keep archives private. The tarball contains the runtime, release cookie, app, native dependencies and static assets. Production credentials and data stay on the droplet.
4. After publication, rsync stages the extracted archive under a private temporary directory. It copies unchanged files from the exact previous SHA with `--copy-dest`. No hard links or in-place edits are allowed. The client rechecks GitHub master and the server verifies a SHA-256 digest of every relative name, mode, type and file content under the deployment lock before activation. A mismatch stops the deploy. Use `DOODLEX_FULL_UPLOAD=1` for a full archive transfer or retry a published SHA with `./deploy --smoke`, which always uses the archive path. [Activation](../ops/activate.py) locks deployments, checks for drift and validates SHA-256, the manifest and migration history. Release directories are root-owned and keyed by Git SHA. A repeat deployment of a retained SHA reuses its installed files.
5. The deployer verifies the serving binary and database handle, snapshots SQLite including committed WAL data, checks integrity and compares migration versions. It stops the service briefly. Before stopping for pending migrations it uses busctl to check that systemd has loaded the mandatory startup guard. It takes another snapshot after shutdown and runs [bin/migrate](../rel/overlays/bin/migrate) as the service user. Release startup skips Ecto migration. Never use Mix, seeds or reset commands on production.
6. Activation replaces the current symlink atomically and starts the service. It verifies the HTML status and version, the systemd main executable and the database handle before recording the previous release. Public HTTPS and the optional anonymous P0/P1 Chromium suite follow. Expect a short interruption and LiveView reconnects on this single instance.

## Server layout and checks

| Path | Purpose |
| --- | --- |
| `/opt/doodlex/releases/<sha>` | Extracted release including its VERSION and [bin/server](../rel/overlays/bin/server) |
| `/opt/doodlex/current`, `previous` | Active release and immediate rollback target |
| `/var/lib/doodlex/doodlex.db` | Persistent SQLite owned by the dedicated doodlex account. Preserve WAL and SHM alongside it |
| `/etc/doodlex/environment` | Root-only mode 0600. Stable SECRET_KEY_BASE and public PHX_HOST without scheme |
| `/opt/doodlex/migration-pending` | Persistent root-owned marker that blocks service startup and deployment during migration recovery |
| `/run/doodlex` | Writable release runtime configuration, recreated by systemd |
| `/var/backups/doodlex/` | Private on-host timestamped recovery copies. Arrange separate off-host recovery |
| `/etc/systemd/system/doodlex.service` | Enabled service. Install unit changes separately and run `systemctl daemon-reload` |

For a replacement host install nginx/TLS, systemd, Python 3.10+, tar, glibc, OpenSSL 3, ncurses and zlib. Create a system account and group named doodlex without a login shell. Install the unit, private environment and verified database with owner doodlex in a mode 0700 state directory. Stage a trusted release under its full SHA with VERSION at its root, set current and verify schema compatibility before enabling the unit. Routine deploys expect this initialized layout. Never resurrect the retired PM2 launcher or use the old checkout as a database source after cutover.

```sh
ssh doodlex 'systemctl is-enabled doodlex && systemctl is-active doodlex && systemctl show -p MainPID -p NRestarts doodlex'
ssh doodlex 'readlink -e /opt/doodlex/current && cat /opt/doodlex/current/VERSION && df -h /'
ssh doodlex 'curl -fsS http://127.0.0.1:4000/health | grep app-version'
./check prod
```

Check private journal entries locally on the host if needed. Avoid sharing logs, environments or account data. Monitor disk space and prune unreferenced releases and older backups only after confirming recovery coverage. Keep both linked releases.

## Rollback and recovery

```sh
./deploy --rollback --smoke
```

This uses SSH and the retained release without rebuilding or fetching GitHub. It verifies the backup and refuses a different migration set before stopping the app. A successful rollback swaps current and previous, preserves live data and rechecks the selected version. Repeating the rollback switches back. Check the links before acting.

- A failed final backup before migration, failed startup or droplet check with unchanged schema attempts to restore and verify the prior service automatically. Deployment still exits unsuccessfully. Inspect current before taking more action.
- A public HTTPS or browser failure leaves the locally healthy service running. Check proxy, DNS, version and browser output before deciding to roll back.
- Before running migrations, activation writes a persistent marker. Systemd skips startup while it exists, even after reboot. The deployer clears it only after verifying the migrated snapshot and switching current to the matching release. Failed post-migration startup or health checks restore the marker and stop the service. Keep it stopped, preserve the current database with sidecars and compare migration history with both releases. Prefer a forward fix. Never assume a down migration or an older snapshot preserves later writes.
- For an authorized database recovery, restore the selected snapshot into a separate directory, run SQLite integrity and schema checks and test with the matching release first. With all writers stopped, preserve the entire old database set, install the verified copy without stale sidecars, correct ownership and point current at the matching release. Confirm the migrator has exited, the restored database passes integrity checks, and its migration versions exactly match current. Only after explicit recovery approval, remove `/opt/doodlex/migration-pending` if present, start doodlex and verify process, health and public checks. A host-local copy cannot recover a lost droplet.

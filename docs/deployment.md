# DigitalOcean deployment

One Ubuntu 22.04 amd64 droplet runs an extracted Phoenix release under [systemd](../ops/doodlex.service). nginx handles TLS, HTTP redirects and LiveView WebSocket upgrades to 127.0.0.1 port 4000. Preserve the other proxy locations and Certbot timer. Host history and access details stay in the ignored `.local-ops/droplet.md`.

## One-command deployment

Install the local commit and [review hooks](../README.md#independent-review-before-push) with `./review --install`, including on clones with the old hook. Use [versioned commits](../README.md#versioned-commits) on `master`. The last unversioned Doodlex commit is `a20c78e` with a baseline of 0.1.0. No history rewrite is needed.

```sh
mise exec -- ./check && git push origin master && ./deploy --smoke
```

Git calls the hook before it updates a branch. Existing branches use the previous remote tip. A new topic branch uses its common ancestor with the destination remote's tracked `master`. A separate push URL, unknown destination, new master or missing common ancestor triggers a full review. Each distinct range gets a fresh read-only Codex reviewer after local privacy and release checks. Tags and branch deletions are skipped.

Every new commit must carry one `Impact` and one numeric `SemVer` trailer matching its own `VERSION` file. The tip must advance by at least the largest impact since the destination tip. This permits a secondary remote to catch up on multiple releases. Invalid metadata, P0/P1 findings and incomplete review stop the entire push. Fix invalid metadata on the unpublished commit itself. For code defects, correct the issue, retest and commit the correction before pushing again. P2–P4 suggestions can wait.

Keep the commands chained so a failed review or push stops deployment. The hook is local to this clone. GitHub web edits, other clones without the hook and clients that skip hooks fall outside it. Running `./deploy` separately checks the pushed revision and starts deployment without performing a retrospective review.

The installer preserves unrelated hooks. For manual integration, pass the message path to `./commit --check-message "$1"` from commit-msg. For pre-push, save Git's reference updates once, then feed the same bytes to your other hook and `./review --pre-push "$1" "$2"`. These arguments identify the remote and destination URL. Propagate either failure. The reviewer reads a Git diff and a `git archive` snapshot. Revisit snapshot generation if adding `export-ignore` or `export-subst` attributes, since those can omit or rewrite context files.

### Workstation

Use Git, SSH with the pinned `doodlex` host key and agent, curl, tar, sha256sum and local rootless Podman on x86-64 Linux. Install the [test dependencies](../README.md#verification). Put the public HTTPS origin in `.local-ops/site-url` or set `DOODLEX_URL`. Smoke mode validates the test selection and URL before contacting the droplet. Plain `./deploy` skips browser checks and only checks public HTTPS if configured.

On this workstation Codex may lack permission for nested user namespaces. With the local user Podman socket active, use `env DOODLEX_PODMAN_REMOTE=1 ./deploy --smoke` from Fish or sh. Keep the socket private and local. No registry push, VM, CI runner or container runtime on the server is required.

### What changes

1. [deploy](../deploy) checks the active SHA, fast-forward ancestry, committed version and GitHub master. Repeating the current SHA verifies it without a restart. Commit changes to deployment tools first. Other working edits stay local.
2. [ops/build](../ops/build) exports only committed app inputs. The [Containerfile](../ops/Containerfile) uses Jammy, OTP 27.2.4 and Elixir 1.18.2 with locked dependencies. The placeholder VERSION lets Podman reuse the dependency layer. The real VERSION replaces it before app compilation. Both Tailwind profiles, esbuild and the digest run in the clean tree. Keep the OS, architecture, toolchain and native libraries compatible when upgrading.
3. [The build test](../ops/test-release) extracts the archive into a temporary directory, migrates disposable SQLite, checks bcrypt, starts Phoenix and requests the versioned health page and résumé. Run `./ops/build HEAD tmp/release.tar.gz` locally to rehearse after creating `tmp/`. Keep archives private. The tarball contains the runtime, release cookie, app, native dependencies and static assets. Production credentials and data stay on the droplet.
4. SSH uploads a private temporary file and rechecks master. [Activation](../ops/activate.py) locks deployments, checks for drift and validates SHA-256, the manifest and migration history. Release directories are root-owned and keyed by Git SHA. A repeat deployment of a retained SHA reuses its installed files.
5. The deployer snapshots SQLite including committed WAL data, checks integrity and compares migration versions. It stops the service briefly. With pending migrations it takes another snapshot after shutdown and runs [bin/migrate](../rel/overlays/bin/migrate) as the service user. Release startup skips Ecto migration. Never use Mix, seeds or reset commands on production.
6. Activation replaces the current symlink atomically and starts the service. It verifies the HTML status and version, the systemd main executable and the database handle before recording the previous release. Public HTTPS and the optional anonymous P0/P1 Chromium suite follow. Expect a short interruption and LiveView reconnects on this single instance.

## Server layout and checks

| Path | Purpose |
| --- | --- |
| `/opt/doodlex/releases/<sha>` | Extracted release including its VERSION and [bin/server](../rel/overlays/bin/server) |
| `/opt/doodlex/current`, `previous` | Active release and immediate rollback target |
| `/var/lib/doodlex/doodlex.db` | Persistent SQLite owned by the dedicated doodlex account. Preserve WAL and SHM alongside it |
| `/etc/doodlex/environment` | Root-only mode 0600. Stable SECRET_KEY_BASE and public PHX_HOST without scheme |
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

- A failed startup or droplet check with unchanged schema attempts to restore and verify the prior service automatically. Deployment still exits unsuccessfully. Inspect current before taking more action.
- A public HTTPS or browser failure leaves the locally healthy service running. Check proxy, DNS, version and browser output before deciding to roll back.
- Following a migration attempt, activation failure stops the service for inspection. Keep it stopped, preserve the current database with sidecars and compare migration history with both releases. Prefer a forward fix. Never assume a down migration or an older snapshot preserves later writes.
- For an authorized database recovery, restore the selected snapshot into a separate directory, run SQLite integrity and schema checks and test with the matching release first. With all writers stopped, preserve the entire old database set, install the verified copy without stale sidecars, correct ownership and point current at the matching release. Start systemd and verify process, health and public checks. A host-local copy cannot recover a lost droplet.

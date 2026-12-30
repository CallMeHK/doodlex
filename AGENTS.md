# Working in Doodlex

Doodlex is a single Phoenix app for a personal site, résumé and shared tabletop Party Tracker. Start with [README](README.md) for setup, [the code map](docs/architecture.md) for request and data flows, and [deployment notes](docs/deployment.md) before touching production.

## Before editing

- Check `git status --short --branch` and `git diff`. The GitHub default branch is `master`. Keep unrelated edits, including local toolchain changes. Check the actual `.tool-versions`, `mix.exs` and `elixir -v` together. With mise, prefix Mix commands with `mise exec --` if PATH selects another version.
- Treat existing SQLite files and their WAL/SHM sidecars as user data. Even starting the app under Mix normally runs pending migrations. Use a disposable checkout with no copied databases for experiments. Never run `mix ecto.reset` on valued data. Seeds contain public example credentials, create a superuser and are unsafe to repeat.
- Keep secrets, account data, database copies and raw server output out of commits. This repository is public. Put host-specific observations in the ignored `.local-ops/` directory and never force-add it.

## Production

- Read [deployment.md](docs/deployment.md) and, on this workstation, `.local-ops/droplet.md` before operations. Check systemd, the current symlink and the public version for drift. The retired source checkout no longer identifies the live revision.
- Local interactive shell is Fish. Use POSIX syntax inside quoted `ssh doodlex '...'` commands. Noninteractive SSH lacks the interactive version-manager setup. For an inventory use `ssh -T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ClearAllForwardings=yes doodlex '...'` with read-only checks. Avoid PM2 commands, Mix tasks, live SQLite connections, raw environment dumps and unfiltered logs.
- Before committing from a new clone, install both [local hooks](review) with `./review --install`. After staging only the intended changes, use `./commit patch "Summary"`, choosing `patch`, `minor` or `major` by [impact](README.md#versioned-commits). Each commit requires Impact and SemVer trailers. The helper stages VERSION, reserving one bump per push at the highest pending impact. Keep deployment checks and the health page aligned with that version.
- Git launches a fresh read-only Codex reviewer with [the Doodlex skill](.agents/skills/doodlex-review/SKILL.md) after checking outgoing metadata. Never bypass review or reroll a rejection. Git uses the installed copy across branch switches. After changes to `commit`, `review` or the skill have passed review, refresh it with `./review --install`. Exercise both hooks offline with `mix test test/review_test.exs`.
- A P0/P1 rejection stops the push. Investigate the trigger, fix the regression or demonstrate the intended behavior with a test, then commit and retest before pushing again. Treat P2–P4 findings as advice. For incomplete reviews, resolve the tooling issue before retrying. Surface unresolved disagreements to the user.
- For an authorized release from `master`, use `mise exec -- ./check && git push origin master && ./deploy --smoke`. Keep the steps conditional on success. [The deploy script](deploy) builds committed sources in local Podman, validates the extracted release, uploads it over SSH, backs up SQLite and checks systemd, the rendered health page and public browsers. Use `DOODLEX_PODMAN_REMOTE=1` with the workstation's local user socket if direct rootless namespaces are unavailable. Keep the builder on the target Ubuntu ABI.
- Production uses [systemd](ops/doodlex.service) and a native release in `/opt/doodlex/current`. Preserve `/var/lib/doodlex/doodlex.db` and WAL/SHM, the root-only environment file and recovery copies. Never run seeds, Mix, Git updates or PM2 there. Releases skip startup migrations. [Activation](ops/activate.py) explicitly migrates after a verified backup and stop.
- With authorization use `./deploy --rollback --smoke` for the previous same-schema release. Never automatically downgrade or restore SQLite. Inspect migration failures and preserve new writes. Keep the systemd startup guard installed. Never clear /opt/doodlex/migration-pending without verified, authorized recovery. Test deployment changes with `python3 -B -m unittest discover -s ops` and a disposable release build. Verify both Tailwind profiles, manifest, résumé, SQLite, bcrypt and LiveView.

## Change the right layer

- Follow `lib/doodlex_web/router.ex` through the pipeline, LiveView mount and event handlers. Loading a user permits anonymous visitors. Verify authorization at the server operation and scope character lookups to the intended session. Preserve the shared-link workflow unless the task changes access requirements.
- Tracker views use inline HEEx. Check both embedded form changesets and persisted schemas in `lib/doodlex/party_tracker/`. Add new migrations under `priv/repo/migrations/` for deployed schema changes. Consider existing rows and SQLite constraints.
- For HP changes, check both session and detail views, sender assigns and peer broadcasts. Exercise two connected views, boundary values and persistence after reload.
- Edit original assets, templates and undigested Markdown. Avoid hand-editing vendor icons, compiled assets or fingerprinted copies. Check diffs after asset tasks. Keep the two Tailwind profiles distinct.
- Update the linked docs if commands, access rules, event payloads, data paths or operational assumptions change. Mark observations from the server with a date and deployed revision.

## Verify

- Use `mix test path/to/file_test.exs` for focused checks, then `mix test`. Use `Doodlex.DataCase` or `DoodlexWeb.ConnCase` with `Phoenix.LiveViewTest`. Keep SQLite writes serial. Before deploying, run `mise exec -- ./check` for the [local suite](README.md#verification), including the asset build and Playwright. Keep port 4002 available for its in-memory test server. Keep traces private.
- Give each test one [P0–P4 priority](README.md#test-priorities) using `@tag priority: :p1` in ExUnit or `{ tag: '@p1' }` with the shared Playwright test from `test/browser/support.js`. Run `./check p0 p1` for the high-priority local subset. Keep fixture-based and state-changing workflows in `site.spec.js`.
- Use `./check prod --list` to preview and `./check prod` to run anonymous production checks. For an authorized deployment, `./deploy --smoke` includes them after the public health check. Reserve `@prod` for read-only P0/P1 tests in `test/browser/public.spec.js`. Review the request allowlist when adding pages. Keep credentials, form submissions and campaign data out of this suite.
- Run `mix format --check-formatted <changed Elixir/HEEx files>` and `git diff --check` on your changes. Avoid repository-wide formatting churn. Run `mix assets.build` for UI changes and check the affected page. Credo is available via `mix credo`.
- Report actual checks and failures. Keep source findings separate from verified deployment facts. Do not deploy, migrate production or restart services as part of documentation work.

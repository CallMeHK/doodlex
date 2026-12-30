# Mix dependency inventory

Snapshot of commit `bdac197` on 2026-12-30. See the [upgrade plan](upgrade-plan.md) for sequence and acceptance checks. Versions are observations and candidate pins for reproducing a solver run. The two candidate columns come from separate, fresh Hex resolutions against the committed project manifest with exact direct requirements, except that the final test parser used `lazy_html ~> 0.1.0`. Keep transitive packages under resolver control.

**Current use** comes from the current Mix trees. Prod indicates a production dependency path and can include build tools. It does not show whether a module actually runs on a request. Unused means Mix identified a stale lock entry. A dash means absent in that resolution. The advisory column links to [Hex](https://hex.pm/) for current locked releases with registry advisories. Aliases can describe the same issue. Recheck at implementation time.

| Package | Current use | Locked | Priority set | Target set | Current advisory |
|---|---|---:|---:|---:|---|
| [bcrypt_elixir](https://hex.pm/packages/bcrypt_elixir) | Prod direct | 3.1.0 | 3.1.0 | 4.0.0 | — |
| [credo](https://hex.pm/packages/credo) | Dev/test direct | 1.7.2 | 1.7.2 | 1.7.19 | — |
| [dns_cluster](https://hex.pm/packages/dns_cluster) | Prod direct | 0.1.1 | 0.1.1 | 0.3.1 | — |
| [earmark](https://hex.pm/packages/earmark) | Prod direct | 1.4.46 | — | — | [Review](https://hex.pm/packages/earmark/1.4.46/advisories) |
| [ecto_sql](https://hex.pm/packages/ecto_sql) | Prod direct | 3.11.1 | 3.15.0 | 3.15.0 | — |
| [ecto_sqlite3](https://hex.pm/packages/ecto_sqlite3) | Prod direct | 0.14.0 | 0.27.0 | 0.27.0 | — |
| [esbuild](https://hex.pm/packages/esbuild) | Prod direct | 0.8.1 | 0.8.1 | 0.10.1 | — |
| [finch](https://hex.pm/packages/finch) | Prod direct | 0.16.0 | 0.25.0 | 0.25.0 | — |
| [floki](https://hex.pm/packages/floki) | Dev/test direct | 0.35.2 | 0.38.5 | — | — |
| [gettext](https://hex.pm/packages/gettext) | Prod direct | 0.24.0 | 0.24.0 | 1.1.0 | — |
| [jason](https://hex.pm/packages/jason) | Prod direct | 1.4.1 | 1.4.5 | 1.4.5 | — |
| [phoenix](https://hex.pm/packages/phoenix) | Prod direct | 1.7.10 | 1.7.26 | 1.8.19 | [Review](https://hex.pm/packages/phoenix/1.7.10/advisories) |
| [phoenix_ecto](https://hex.pm/packages/phoenix_ecto) | Prod direct | 4.4.3 | 4.7.1 | 4.7.1 | — |
| [phoenix_html](https://hex.pm/packages/phoenix_html) | Prod direct | 3.3.3 | 3.3.5 | 4.4.0 | [Review](https://hex.pm/packages/phoenix_html/3.3.3/advisories) |
| [phoenix_live_dashboard](https://hex.pm/packages/phoenix_live_dashboard) | Prod direct | 0.8.3 | 0.8.3 | 0.9.1 | — |
| [phoenix_live_reload](https://hex.pm/packages/phoenix_live_reload) | Dev/test direct | 1.4.1 | 1.4.1 | 1.7.0 | — |
| [phoenix_live_view](https://hex.pm/packages/phoenix_live_view) | Prod direct | 0.20.2 | 1.0.22 | 1.2.18 | [Review](https://hex.pm/packages/phoenix_live_view/0.20.2/advisories) |
| [plug_cowboy](https://hex.pm/packages/plug_cowboy) | Prod direct | 2.6.1 | 2.9.0 | 2.9.0 | [Review](https://hex.pm/packages/plug_cowboy/2.6.1/advisories) |
| [swoosh](https://hex.pm/packages/swoosh) | Prod direct | 1.14.3 | 1.32.0 | 1.32.0 | [Review](https://hex.pm/packages/swoosh/1.14.3/advisories) |
| [tailwind](https://hex.pm/packages/tailwind) | Prod direct | 0.2.2 | 0.2.2 | 0.5.3 | — |
| [telemetry_metrics](https://hex.pm/packages/telemetry_metrics) | Prod direct | 0.6.1 | 0.6.1 | 1.2.0 | — |
| [telemetry_poller](https://hex.pm/packages/telemetry_poller) | Prod direct | 1.0.0 | 1.0.0 | 1.3.0 | — |
| [bunt](https://hex.pm/packages/bunt) | Dev/test | 1.0.0 | 1.0.0 | 1.0.0 | — |
| [burrito](https://hex.pm/packages/burrito) | Unused | 1.0.1 | — | — | — |
| [castore](https://hex.pm/packages/castore) | Prod | 1.0.5 | 1.0.22 | — | — |
| [cc_precompiler](https://hex.pm/packages/cc_precompiler) | Prod | 0.1.9 | 0.1.11 | 0.1.11 | — |
| [comeonin](https://hex.pm/packages/comeonin) | Prod | 5.4.0 | 5.5.1 | — | — |
| [cowboy](https://hex.pm/packages/cowboy) | Prod | 2.10.0 | 2.23.0 | 2.23.0 | [Review](https://hex.pm/packages/cowboy/2.10.0/advisories) |
| [cowboy_telemetry](https://hex.pm/packages/cowboy_telemetry) | Prod | 0.4.0 | 0.4.0 | 0.4.0 | — |
| [cowlib](https://hex.pm/packages/cowlib) | Prod | 2.12.1 | 2.24.0 | 2.24.0 | [Review](https://hex.pm/packages/cowlib/2.12.1/advisories) |
| [db_connection](https://hex.pm/packages/db_connection) | Prod | 2.6.0 | 2.10.3 | 2.10.3 | [Review](https://hex.pm/packages/db_connection/2.6.0/advisories) |
| [decimal](https://hex.pm/packages/decimal) | Prod | 2.1.1 | 3.2.1 | 3.2.1 | [Review](https://hex.pm/packages/decimal/2.1.1/advisories) |
| [ecto](https://hex.pm/packages/ecto) | Prod | 3.11.1 | 3.15.0 | 3.15.0 | [Review](https://hex.pm/packages/ecto/3.11.1/advisories) |
| [elixir_make](https://hex.pm/packages/elixir_make) | Prod | 0.7.7 | 0.10.1 | 0.10.1 | — |
| [expo](https://hex.pm/packages/expo) | Prod | 0.5.1 | 0.5.2 | 1.1.1 | — |
| [exqlite](https://hex.pm/packages/exqlite) | Prod | 0.17.0 | 0.44.0 | 0.44.0 | — |
| [file_system](https://hex.pm/packages/file_system) | Dev/test | 0.2.10 | 0.2.10 | 1.1.1 | — |
| [fine](https://hex.pm/packages/fine) | New | — | — | 0.2.0 | — |
| [hpax](https://hex.pm/packages/hpax) | Prod | 0.1.2 | 1.1.1 | 1.1.1 | [Review](https://hex.pm/packages/hpax/0.1.2/advisories) |
| [idna](https://hex.pm/packages/idna) | New | — | 8.0.0 | 8.0.0 | — |
| [lazy_html](https://hex.pm/packages/lazy_html) | New direct in target | — | — | 0.1.17 | — |
| [mime](https://hex.pm/packages/mime) | Prod | 2.0.5 | 2.0.7 | 2.0.7 | — |
| [mint](https://hex.pm/packages/mint) | Prod | 1.5.2 | 1.12.2 | 1.12.2 | [Review](https://hex.pm/packages/mint/1.5.2/advisories) |
| [nimble_options](https://hex.pm/packages/nimble_options) | Prod | 1.1.0 | 1.2.0 | 1.2.0 | — |
| [nimble_pool](https://hex.pm/packages/nimble_pool) | Prod | 1.0.0 | 1.2.0 | 1.2.0 | — |
| [phoenix_pubsub](https://hex.pm/packages/phoenix_pubsub) | Prod | 2.1.3 | 2.4.1 | 2.4.1 | — |
| [phoenix_template](https://hex.pm/packages/phoenix_template) | Prod | 1.0.4 | 1.1.0 | 1.1.0 | — |
| [plug](https://hex.pm/packages/plug) | Prod | 1.15.2 | 1.21.0 | 1.21.0 | [Review](https://hex.pm/packages/plug/1.15.2/advisories) |
| [plug_crypto](https://hex.pm/packages/plug_crypto) | Prod | 2.0.0 | 2.2.1 | 2.2.1 | [Review](https://hex.pm/packages/plug_crypto/2.0.0/advisories) |
| [ranch](https://hex.pm/packages/ranch) | Prod | 1.8.0 | 2.5.0 | 2.5.0 | — |
| [req](https://hex.pm/packages/req) | Unused | 0.3.12 | — | — | [Review](https://hex.pm/packages/req/0.3.12/advisories) |
| [telemetry](https://hex.pm/packages/telemetry) | Prod | 1.2.1 | 1.4.3 | 1.4.3 | — |
| [typed_struct](https://hex.pm/packages/typed_struct) | Unused | 0.3.0 | — | — | — |
| [websock](https://hex.pm/packages/websock) | Prod | 0.5.3 | 0.5.4 | 0.5.4 | — |
| [websock_adapter](https://hex.pm/packages/websock_adapter) | Prod | 0.5.5 | 0.5.9 | 0.7.2 | — |

## How to refresh

Run `mise exec -- mix deps.tree --only prod`, repeat for test and dev, then run `mix deps.unlock --check-unused`, `mix hex.outdated` and `mix hex.audit` under the same runtime. Check each release using [Hex release metadata](https://hex.pm/api/packages/phoenix/releases/1.7.10) by substituting the package and locked version. Inspect both retirement and security fields. Re-resolve the intended direct set in a clean, disposable snapshot and compare every added, removed and changed transitive package before committing a lockfile.

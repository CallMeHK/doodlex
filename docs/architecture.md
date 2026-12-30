# Doodlex code map

## From boot to browser

[Mix](../mix.exs) starts [Doodlex.Application](../lib/doodlex/application.ex). Its one-for-one supervisor starts telemetry, the SQLite Repo, Ecto Migrator, optional DNSCluster, Phoenix PubSub, Finch and the web endpoint in that order. On the [DigitalOcean deployment](deployment.md), systemd starts the bundled release as the doodlex user and nginx terminates TLS and proxies HTTP and LiveView WebSockets to Cowboy. Mix startup checks for pending migrations. Releases skip that check and the deployer runs `bin/migrate` explicitly when versions are pending.

[Endpoint](../lib/doodlex_web/endpoint.ex) serves static paths from [DoodlexWeb](../lib/doodlex_web.ex), parses requests, sets up a signed cookie session and dispatches to the [router](../lib/doodlex_web/router.ex). Both HTML pipelines fetch session, flash and current user and apply CSRF protection and secure browser headers. The JSON pipeline has no routed API. [app.js](../assets/js/app.js) reads the CSRF meta tag, connects LiveSocket to `/live` and drives topbar progress. Tracker interactions are LiveView events.

| Surface | Routes and code | Access and presentation |
| --- | --- | --- |
| `/health` | [HealthController](../lib/doodlex_web/controllers/health_controller.ex) → [standalone HTML](../lib/doodlex_web/controllers/health_html/index.html.heex) | Public, no session lookup or external assets. Reads a constant from the sessions table. Both the uncached 200 and 503 pages display the running OTP application's version, built by Mix from [VERSION](../VERSION). |
| Personal site | `/` → HomeController.home → `controllers/home_html/index.html.heex`. `/resume` → ResumeController.index → ResumeHTML.index | Public. Controllers select `base` with Pico v1 and inline dark styles. |
| Tracker | `/party-tracker` → PartyTrackerLive in [party_tracker_home_live.ex](../lib/doodlex_web/live/party_tracker_home_live.ex). Subroutes below. | Pico v2 from CDN, `base_light`, utilities.css and app.js. |
| Sign-in and recovery | GET/POST `/users/log_in`, `/users/reset_password` and `/users/reset_password/:token` | Signed-in visitors redirect away. Account pages use Phoenix root with app.css and app.js. |
| Confirmation and logout | `/users/confirm`, `/users/confirm/:token`, GET or DELETE `/users/log_out` | Current user optional. |
| Settings | `/users/settings`, `/users/settings/confirm_email/:token` | Requires authentication through plug and LiveView mount. |
| Operations and demo | `/dashboard` and `/thermostat` | Superuser plug. LiveDashboard uses telemetry. ThermostatLive in `live/todos_live.ex` only increments socket state. |
| Mail preview | `/dev/mailbox` | Compiled with dev routes enabled. |

[CoreComponents](../lib/doodlex_web/components/core_components.ex) provides shared navigation, inputs and Markdown rendering. The résumé reads the application's packaged `priv/static/markdown/resume.md` at request time, converts with Earmark with escaping disabled and emits raw HTML. Only use trusted files. The PDF is a separate static asset. Changing Markdown does not regenerate it. The generated PageController template is outside the active home path.

## Party Tracker

All paths in this table follow `/party-tracker/session`. The [LiveViews](../lib/doodlex_web/live/party_tracker) call [Session and Character](../lib/doodlex/party_tracker) directly. These modules own both Ecto schemas and Repo operations.

| Suffix | Handler | HTTP access |
| --- | --- | --- |
| `/create`, `/:session_id/edit` | CreateSessionLive, embedded SessionForm | Superuser |
| `/all` | AllSessionsLive loads all sessions and all characters | Superuser |
| `/:session_id` | SessionLive roster and HP controls | Public |
| `/:session_id/character/create`, `/:session_id/character/edit/:id` | CreateCharacterLive, embedded CharacterForm | Public |
| `/:session_id/character/:id` | ViewCharacterLive, HP and delete dialog | Public |

Keep the literal routes ahead of overlapping parameters. Both edit routes use `:method` and only match `"edit"` specially in mount. The session admin scope uses `require_super_user` on HTTP but its mount hook only loads the user. Revisit mount and event authorization together when changing privileges.

### Join and edit

1. PartyTrackerLive validates an AliasForm. Submit calls `Session.get_by_alias/1`, waits 1.5 seconds and redirects to the UUID URL or displays an error. A direct session link skips alias lookup. SessionLive stores the recent ID and name in browser localStorage under `recentSession`. The landing page reads that entry into its recent-session link.
2. SessionLive fetches the session and its characters. Session create/edit returns to the roster. Character create/edit converts numeric form values and redirects to detail. Creation injects the session ID and defaults current HP to maximum unless supplied. Delete removes the character and navigates to the roster.
3. Character submits recast only the editable fields. The mounted view supplies the session and character IDs. Session and alias submits still consult the last assigned changeset's validity. Missing sessions and invalid or deleted character links redirect to the tracker. If another tab deletes a character, the next HP update from its detail view redirects to the roster.

### Live HP synchronization

- SessionLive subscribes to `session:<uuid>` and each existing `character:<integer>`. Detail subscribes to its character. The shared [Healthbar](../lib/doodlex_web/live/party_tracker/components/health_bar_live_component.ex) renders the ratio and changes color above 20% and 40%.
- Both handle `update-hp`. The roster receives `id` and `update`, detail receives `value` and uses the mounted character. `Character.update_hp/2` reads, adds, clamps to zero through max and writes. Simultaneous read-modify-write operations can lose an update.
- Each sender updates its own assigns and calls `Endpoint.broadcast_from/4` excluding itself on the character topic. Peers merge `update-character` payloads containing `id` and `character_current_hp` in `handle_info/2`. No matching roster broadcast was found for create, edit or delete. Reload other open rosters after membership changes.

## SQLite and identity

[Seven migrations](../priv/repo/migrations) create four application tables. Campaign sessions and authentication sessions are independent.

| Table | Storage and assumptions |
| --- | --- |
| `users` | Unique case-insensitive email, bcrypt hash, confirmation time and `super_user` default false. |
| `users_tokens` | User FK with cascade delete, unique context/token pair, recipient and insertion time. [UserToken](../lib/doodlex/accounts/user_token.ex) allows 60 days for sessions, one day for password reset, seven days for confirmation and email change. |
| `sessions` | UUID primary key, name, description and alias. The changeset requires alias but the migration allows null and duplicates. Alias lookup returns no match for duplicate aliases. The original UUID links still work. Check legacy rows before adding constraints or repeating seeds. |
| `characters` | Integer primary key, name, class, heritage, picture URL, level, current/max HP, AC and CDC. Schema requires binary session ID. Migration uses nullable `references(:sessions)` without explicit UUID type or cascade. Character name has a changeset constraint annotation but no matching unique index. Max HP must be positive for the health bar division. |

[Accounts](../lib/doodlex/accounts.ex) handles registration, credentials and token workflows. UserSessionController hands successful password checks to [UserAuth](../lib/doodlex_web/user_auth.ex), which renews the session and optionally writes a signed remember-me cookie. Logout deletes the session token and disconnects the live socket. UserNotifier uses Doodlex.Mailer.

## Known gaps to account for

- There is no campaign membership or character owner table. Anyone with a session link can access character actions. Detail and edit check the character's session ID. Roster HP updates require an ID in the mounted roster. Establish intended permissions before changing shared access.
- Public registration is disabled. Login and recovery pages omit registration links. Account creation is still available through the Accounts context. Tracker quick links to `/party-tracker/create-character` and `/party-tracker/join-session` lack routes. `join_session_live.ex` is empty.
- Several tracker handlers inspect assigns or form values in logs. Keep logs private. Avoid introducing sensitive fields into debug output.

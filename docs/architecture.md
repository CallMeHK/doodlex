# Doodlex code map

## From boot to browser

[Mix](../mix.exs) starts [Doodlex.Application](../lib/doodlex/application.ex). Its one-for-one supervisor starts telemetry, the SQLite Repo, Ecto Migrator, optional DNSCluster, Phoenix PubSub, Finch and the web endpoint in that order. On the [DigitalOcean deployment](deployment.md), systemd starts the bundled release as the doodlex user and nginx terminates TLS and proxies HTTP and LiveView WebSockets to Cowboy. Mix startup checks for pending migrations. Releases skip that check and the deployer runs `bin/migrate` explicitly when versions are pending.

[Endpoint](../lib/doodlex_web/endpoint.ex) serves static paths from [DoodlexWeb](../lib/doodlex_web.ex), parses requests, sets up a signed cookie session and dispatches to the [router](../lib/doodlex_web/router.ex). Both HTML pipelines fetch session, flash and current user and apply CSRF protection and secure browser headers. The JSON pipeline has no routed API. [app.js](../assets/js/app.js) reads the CSRF meta tag, connects LiveSocket to `/live` and drives topbar progress. Tracker interactions are LiveView events.

| Surface | Routes and code | Access and presentation |
| --- | --- | --- |
| `/health` | [HealthController](../lib/doodlex_web/controllers/health_controller.ex) → [standalone HTML](../lib/doodlex_web/controllers/health_html/index.html.heex) | Public, no session lookup or external assets. Reads a constant from the sessions table. Both the uncached 200 and 503 pages display the running OTP application's version, built by Mix from [VERSION](../VERSION). |
| Personal site | `/` → HomeController.home → `controllers/home_html/index.html.heex`. `/resume` → ResumeController.index → ResumeHTML.index | Public. Controllers select `base` with Pico 1.5.13 and inline dark styles. |
| Tracker | `/party-tracker` → PartyTrackerLive in [party_tracker_home_live.ex](../lib/doodlex_web/live/party_tracker_home_live.ex). Subroutes below. | Pico 2.1.1 from CDN, `base_light`, utilities.css and app.js. |
| Sign-in and recovery | GET/POST `/users/log_in`, `/users/reset_password` and `/users/reset_password/:token` | Signed-in visitors redirect away. Account pages use Phoenix root with app.css and app.js. |
| Confirmation and logout | `/users/confirm`, `/users/confirm/:token`, GET or DELETE `/users/log_out` | Current user optional. |
| Settings | `/users/settings`, `/users/settings/confirm_email/:token` | Requires authentication through plug and LiveView mount. |
| Operations and demo | `/dashboard` and `/thermostat` | Superuser plug. LiveDashboard uses telemetry. ThermostatLive in `live/todos_live.ex` only increments socket state. |
| Mail preview | `/dev/mailbox` | Compiled with dev routes enabled. |

[CoreComponents](../lib/doodlex_web/components/core_components.ex) provides shared navigation and inputs. Edit the [résumé template](../lib/doodlex_web/controllers/resume_html.ex) directly. The PDF and legacy Markdown download remain separate static files. The generated PageController template is outside the active home path.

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
3. Session, character and join handlers validate the submitted fields even if no change event arrived. Mounted IDs determine the edit target. Missing sessions and invalid character links redirect to the tracker. If a peer deletes the character, an open detail view returns to the roster.

### Live roster and HP synchronization

- Connected roster and detail views subscribe to `session:<uuid>`. Successful character creates, edits, deletions and HP changes publish `{:character_changed, id}` through Phoenix PubSub, excluding the sender. Peers load current data so late notifications cannot overwrite a newer value. Detail views ignore unrelated IDs.
- The roster accepts `id` and `update` for a mounted character. Detail accepts `value` for its own character. Both senders refresh their own state. The [health bar](../lib/doodlex_web/live/party_tracker/components/health_bar_live_component.ex) renders the current ratio directly.
- `Character.update_hp/2` adds and clamps in a single SQLite update that returns the row. Edits take an immediate transaction before reading HP and clamp current HP to the new maximum. Raising the maximum preserves current HP.

## SQLite and identity

[Seven migrations](../priv/repo/migrations) create four application tables. Campaign sessions and authentication sessions are independent.

| Table | Storage and assumptions |
| --- | --- |
| `users` | Unique case-insensitive email, bcrypt hash, confirmation time and `super_user` default false. |
| `users_tokens` | User FK with cascade delete, unique context/token pair, recipient and insertion time. [UserToken](../lib/doodlex/accounts/user_token.ex) allows 60 days for sessions, one day for password reset, seven days for confirmation and email change. |
| `sessions` | UUID primary key, name, description and alias. Session writes serialize alias checks and saves in an immediate SQLite transaction. Aliases are required and case-sensitive. The legacy schema allows duplicates, so use the Session module for writes. Ambiguous aliases fail lookup until a GM renames them. UUID links still work. |
| `characters` | Integer primary key, name, class, heritage, picture URL, level, current/max HP, AC and CDC. Schema requires binary session ID. Migration uses nullable `references(:sessions)` without explicit UUID type or cascade. Character name has a changeset constraint annotation but no matching unique index. Max HP must be positive for the health bar division. |

[Accounts](../lib/doodlex/accounts.ex) handles registration, credentials and token workflows. UserSessionController hands successful password checks to [UserAuth](../lib/doodlex_web/user_auth.ex), which renews the session and optionally writes a signed remember-me cookie. Logout deletes the session token and disconnects the live socket. UserNotifier uses Doodlex.Mailer.

## Known gaps to account for

- There is no campaign membership or character owner table. Anyone with a session link can access character actions. Detail and edit check the character's session ID. Roster HP updates require an ID in the mounted roster. Establish intended permissions before changing shared access.
- Public registration is disabled. Login and recovery pages omit registration links. Account creation is still available through the Accounts context. GMs have quick links for creating and listing sessions. Create characters from a specific roster.

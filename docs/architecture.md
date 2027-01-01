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

All paths in this table follow `/party-tracker/session`. The [LiveViews](../lib/doodlex_web/live/party_tracker) use [Play](../lib/doodlex_web/live/party_tracker/play.ex) for connected roster and detail events, [Table](../lib/doodlex/party_tracker/table.ex) for scoped writes and [Sheet](../lib/doodlex/party_tracker/sheet.ex) for combat and portable character data.

| Suffix | Handler | HTTP access |
| --- | --- | --- |
| `/create`, `/:session_id/edit` | CreateSessionLive, embedded SessionForm | Superuser |
| `/all` | AllSessionsLive separates archived campaigns and lists active characters | Superuser |
| `/:session_id` | SessionLive roster and HP controls | Public |
| `/:session_id/character/create`, `/:session_id/character/edit/:id` | CreateCharacterLive, embedded CharacterForm | Public |
| `/:session_id/character/:id` | ViewCharacterLive, HP and delete dialog | Public |

Keep the literal routes ahead of overlapping parameters. Both edit routes use `:method` and only match `"edit"` specially in mount. The session admin scope checks superuser access in the HTTP pipeline and in LiveView mounts.

### Sharing and permissions

The UUID link and alias grant read access to the roster, active character sheets, notes and exports. Treat them as shared information. A GM is a site superuser. GMs choose access under **GM settings**. Changes apply to connected views. Table checks the current mode, session and character inside an immediate SQLite transaction before every mutation.

| Mode | Guest access |
| --- | --- |
| Open (default) | Manage characters, run encounters and edit the journal and inventory. |
| Protected | Claim unclaimed characters with a 4–8 digit PIN. A matching PIN permits editing that character. Guests can create characters and contribute to the journal and inventory. GMs advance turns and can clear lost PINs. |
| GM controlled | Contribute to the journal and inventory. Only GMs manage characters and turns. |
| Spectator | View only. |

Archived campaigns are read-only for everyone. GMs can restore them from **All Sessions** or duplicate a campaign with a fresh alias. Copies retain the active roster and mode and start with empty history, journal, inventory and claims. Character deletion moves a sheet to the session recycle bin. Restoration follows character editing permissions.

PIN hashes use bcrypt. The server reserves a three-second retry window per character. An encrypted, session-scoped grant in browser sessionStorage permits reconnecting for up to twelve hours. Clearing the PIN invalidates the grant. These controls limit edits. Anyone with access can claim an unclaimed sheet.

### Roster and character data

- [Browser hooks](../assets/js/party.js) remember up to ten campaigns in localStorage under `campaigns`, with fallback to the old `recentSession` entry. The invite panel generates the QR locally using vendored qrcode-generator 2.0.4. Phoenix Presence tracks connected roster and detail tabs on `players:<uuid>`. Display names are self-reported.
- Players can choose or drop a PNG, JPEG or WebP up to 10 MB on the create and edit forms. Built-in SVGs and external image links are optional alternatives. The browser previews the selection and resizes uploads to fit 256 × 256. Saving the character stores the JPEG data URL in the existing picture field. The original file stays on the device. Version 1 JSON exports include sheet data and portrait, excluding IDs, PINs and undo. Import validates fields and binds the new character to the destination session.
- [Events](../lib/doodlex/party_tracker/events.ex) publishes `{:party, kind, session_id, character_id}` after a successful transaction. The writer and peers share the same subscription on `session:<uuid>`. Only index-relevant events reach the GM listing on `party:index`. Never broadcast a whole sheet, PIN or grant.
- The roster reloads the board and replaces the affected card from SQLite, including moves to and from the bin. Detail pages reload their own sheet and follow session and turn changes. Deleting the active character can change the next turn. Deleting the displayed character redirects its viewers to the roster.
- Profile and campaign editors refresh clean forms. Dirty forms and notes keep their drafts on conflicts. The server compares a revision of just the editable fields inside the write transaction, so taking damage cannot invalidate a profile draft. A player can copy unsaved text before discarding a stale draft. The journal tracks its own revision.
- Quick HP buttons and custom amounts use the same rules. Temporary HP takes damage first and keeps the larger of two grants. Healing stops at maximum HP and clears death saves above zero. One undo per character restores HP, temporary HP and saves. Editing maximum HP invalidates undo and clamps current HP.
- Initiative sorts descending with character ID as the tie-breaker. Advancing past the final character starts a new round. The board keeps the latest 100 activity entries. Inventory quantities are absolute and zero removes an item.

## SQLite and identity

[Migrations](../priv/repo/migrations) create four application tables. Campaign sessions and authentication sessions are independent.

| Table | Storage and assumptions |
| --- | --- |
| `users` | Unique case-insensitive email, bcrypt hash, confirmation time and `super_user` default false. |
| `users_tokens` | User FK with cascade delete, unique context/token pair, recipient and insertion time. [UserToken](../lib/doodlex/accounts/user_token.ex) allows 60 days for sessions, one day for password reset, seven days for confirmation and email change. |
| `sessions` | UUID primary key, name, description, alias, mode, archive flag and JSON board. Session writes serialize alias checks and saves in an immediate SQLite transaction. Aliases are required and case-sensitive. The legacy schema allows duplicates, so use the Session module for writes. Ambiguous aliases fail lookup until a GM renames them. UUID links still work. |
| `characters` | Integer primary key, name, class, heritage, portrait, level, current/max HP, AC, CDC, JSON sheet, soft-delete flag, PIN hash and retry timestamp. Schema requires binary session ID. Migration uses nullable `references(:sessions)` without explicit UUID type or cascade. Character name has a changeset constraint annotation but no matching unique index. Max HP must be positive for the health bar division. |

[Accounts](../lib/doodlex/accounts.ex) handles registration, credentials and token workflows. UserSessionController hands successful password checks to [UserAuth](../lib/doodlex_web/user_auth.ex), which renews the session and optionally writes a signed remember-me cookie. Logout deletes the session token and disconnects the live socket. UserNotifier uses Doodlex.Mailer.

## Known gaps to account for

- Public registration is disabled. Login and recovery pages omit registration links. Account creation is still available through the Accounts context. GMs have quick links for creating and listing sessions. Create characters from a specific roster.

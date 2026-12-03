# Elysium — VPS Estate Design

## 1. What this covers

The estate that runs Elysium in production: the game server, the website and its admin
panel, the download host with update push, and the operational layer around them.

Three repositories are involved. The **server** repo gains an admin API and a closed
account-creation path. The **client** repo gains a server-driven artifact manifest and an
update prompt. The **website** is a new repository.

Two product decisions shape everything else, and both were made by the owner:

- The website owns player registration.
- The game rejects logins it does not know.

## 2. Starting point

Verified before designing, not assumed:

| Fact | Evidence |
|---|---|
| The launcher plays Elysium end to end | Patched client reached World 255 and logged in as `elysiumtest1`; window title `Elysium - elysiumtest1` |
| The server already binds every interface | `lsof`: `*:43594`, `*:8080`, `*:9091` |
| The central HTTP server is a third-party artifact | `dev.or2:openrune-central:2.0.2`; its jar contains exactly three routes: `/jav_config.ws`, `/worlds.js`, `/worldslist.ws` |
| There is no admin API and no health endpoint | Same route scan; the central cannot be modified without forking it |
| Accounts live in the game's own Postgres | `AccountLoaderService` uses `GameDatabase` + `CharacterAccountRepository.insertOrSelectAccountId` / `insertAndSelectCharacterId` |
| Auto-create is one branch | `AccountLoaderService.accountNotFoundResponse`: `SearchOrCreateWithPassword` creates, `StrictSearch` and `WorldTypeSwitch` do not |
| An unknown login can be rejected cleanly | `AccountLoadResponse.Err.AccountNotFound` → `LoginResponse.InvalidUsernameOrPassword`, the same message as a wrong password |
| Player count is known to the game | `ZonePlayerMap.playerCount()` |
| The launcher artifact manifest is baked into the launcher | `artifacts.json`, 40 entries, all pointing at `repo.runelite.net` |
| The game client jars are fetched from RuneLite's CDN | Verified with an HTTP CONNECT proxy: the only outbound request was `CONNECT static.runelite.net:443` |
| macOS builds sign and notarise | `codesign` authority `Developer ID Application: Adam Sparkes (D8938RD5RD)`, hardened runtime, `spctl` reports `accepted / source=Notarized Developer ID`, staple validates |

The reference site for the public shape is `exaltedrs.org`. Its download page leads with a
`.jar` and tells players to install Java, which is why the launcher ships a jar.

## 3. Decisions

| Decision | Choice | Why | Rejected alternative |
|---|---|---|---|
| Who registers players | The website | The owner asked for registration on the site; the game stays the system of record for accounts | Keeping registration in the game only |
| Unknown logins | Rejected | A site-registered player and a banned player must be distinguishable from a stranger | Keeping auto-create, which makes site registration and bans bypassable |
| Game ↔ site boundary | Loopback admin API in the game process | One writer for game data; the site never learns the game's schema | Site writing the game DB directly (two writers, duplicated hashing rules); extending the external central (fork a third-party artifact) |
| Website stack | Next.js + TypeScript | The reference is a marketing site; SSR gives SEO, and API routes host the admin client in one codebase | Fastify + server-rendered templates (too thin for the reference shape) |
| Hosting | One VPS | Cheapest and simplest to operate; the admin API is a network hop, so the site can move to its own box later | Several boxes (no need yet, and one box is easier to keep consistent) |
| Launcher self-update | The `.jar` self-updates; the packaged app links to the download | Replacing the jar inside a signed `.app` breaks its signature and macOS refuses to run it | Self-updating the `.app` in place |
| Hiscores scope | Skills and total level first | A leaderboard over account XP is contained; boss and activity tables depend on what the DB tracks | Building all three tables at once |
| Site player login | None in the first version | No public site feature needs one: registration creates the game account and the player then logs into the game directly. Adding one later means verifying against the game, so the site never stores a game password | Storing a second copy of every player's password in the site, which drifts the moment either side changes a password |
| Windows signing | Not signed | SmartScreen prompts are normal for RSPS players, and an Authenticode certificate is not available | Buying a code-signing certificate now |
| Mobile clients | Out of scope | The client is a RuneLite desktop client | Android and iOS clients |

## 4. The estate

One box: Ubuntu 24.04 LTS, 2 vCPU / 4 GB RAM / 60 GB SSD to start. The game JVM holds a
262 MB cache, the download mirror holds ~250 MB of client jars, and PostgreSQL holds the
game data. Go to 8 GB when the server expects more than ~100 concurrent players.

| Concern | Runs as | Port | Exposure |
|---|---|---|---|
| Game protocol | `elysium-server.service` (Kotlin/JVM) | 43594 | **public** |
| `jav_config`, world list | same process (embedded central) | 8080 | loopback, proxied |
| Admin API | same process, new module | 8090 | loopback only |
| Website | `elysium-web.service` (Next.js) | 3000 | loopback, proxied |
| Downloads | static directory | 8081 | public |
| TLS and routing | Caddy | 80 / 443 | **public** |
| Database | PostgreSQL 16 | 5432 | loopback |

The public surface is **443, 80 and 43594**. Everything else never leaves the box.

One DNS A record serves both the website and the game host, because the game takes its host
from the jav_config `codebase` and always dials 43594, so that name has to resolve to this
machine. Caddy terminates TLS and proxies `/jav_config.ws` and `/worldslist.ws` to the
central on 8080, which lets the launcher use `https://` and the jav_config point at the same
public name.

`PLAY_DOMAIN` is the public name; `PLAY_HOST` is the same name used in the jav_config
`codebase` and `param=17`. Both are listed as open inputs in section 12.

The `codebase` port is not significant to the game — only the host is read from it — but
keeping the `:8080` shape matches what the local configuration already does.

## 5. The admin API

A new `api/admin` module in the server repo, serving HTTP on `127.0.0.1:8090` inside the
game process. It authenticates with a bearer token held in `game.yml` as
`admin.api-token`, overridable by the `ELYSIUM_ADMIN_TOKEN` environment variable.

It runs in-process on purpose: it calls the same `CharacterAccountRepository` and the same
password hashing the login path uses, so account creation, password resets and bans cannot
drift from what the game expects.

| Endpoint | Purpose |
|---|---|
| `POST /admin/accounts` | Create an account and its character, exactly as the login path does |
| `POST /admin/accounts/{name}/password` | Set a new password (site-initiated reset) |
| `GET /admin/accounts?q=&limit=` | Search accounts by name |
| `POST /admin/accounts/{name}/ban` | Ban with a reason and an optional expiry |
| `DELETE /admin/accounts/{name}/ban` | Unban |
| `GET /admin/status` | Uptime, players online, database reachable, cache revision, maintenance state |
| `GET /admin/hiscores` | Live leaderboard |
| `POST /admin/maintenance` | Turn maintenance on or off, with a message |
| `GET /admin/worlds` | The world list |

Three game-side changes ride along.

**Auto-create closes.** `AccountLoaderService.accountNotFoundResponse` returns
`Err.AccountNotFound` for `SearchOrCreateWithPassword` instead of creating an account. The
client then shows `InvalidUsernameOrPassword`, the same message as a wrong password, so the
response does not reveal which usernames exist. The behaviour is behind an
`account.auto-create` flag, defaulting to `false`, so the upstream behaviour stays one
toggle away.

**Bans are enforced at the login.** The login path refuses a banned account with the
recorded reason.

**Maintenance is enforced at the login.** The login path refuses logins while maintenance
is on and surfaces the message.

## 6. The website

A new repository, `EchoSh0t/Elysium-Web`. Next.js (App Router) + TypeScript, deployed as a
systemd unit running `next start` against a built `.next` directory. Prisma against the
`elysium_site` database in the same PostgreSQL instance.

The site owns site-level data only. Everything that describes the game comes through the
admin API.

| Page | Shows | Source |
|---|---|---|
| `/` | Hero, feature grid, players online, download call to action, Discord link | Admin API status, site content |
| `/download` | The `.jar` first, then per-platform installers with sizes and sha256 | The manifest |
| `/register` | Creates a game account and hands the player their username and password | Admin API |
| `/updates` | Changelog | Site database, written from the admin panel |
| `/hiscores` | Live leaderboard | Admin API |
| `/gallery` | Screenshots | Site assets |
| `/admin` | Sign in, then dashboard, maintenance, users, deploy, changelog | Admin API, site database |

The admin panel is the working surface for maintenance, server health and user management,
and it is not linked from the public navigation.

**Authentication.** The admin panel is the only thing on the site that needs a credential,
so it is the only thing that has one. The admin's password is stored by the site itself
(argon2) with TOTP as a second factor, and it deliberately does **not** depend on the game:
the panel has to keep working when the game is down, because checking and recovering the
game server is exactly what it is for. Players have no site login in this version — they
register, and then they play with those credentials in the game client. If a player login is
added later, it verifies the password against the game through the admin API rather than
storing a second copy of it in the site.

Site database tables: `admin_user` (email, password hash, TOTP secret, role), `admin_session`,
`announcement`, `changelog_entry`, `audit_log`.

Security: argon2 for the admin password, HttpOnly and Secure session cookies, CSRF tokens on
every form, rate limits on registration and on the admin sign-in, and TOTP for admin
accounts. The game already carries TOTP support, so the concept transfers.

The footer carries the standard disclaimer: not affiliated with or endorsed by Jagex Ltd.

## 7. Downloads and update push

`/srv/elysium/downloads/` holds:

- The launcher's own artifacts: `Elysium.jar`, `Elysium-x64.dmg`, `Elysium-aarch64.dmg`,
  `ElysiumSetup.exe`, `ElysiumSetup32.exe`, `ElysiumSetupAArch64.exe`, `Elysium.AppImage`,
  `Elysium-aarch64.AppImage`.
- The mirrored game client jars from `repo.runelite.net`: the client, the injected client,
  the API jar and their dependencies, ~250 MB.
- `elysium-launcher.json`, the manifest.

The manifest format:

```json
{
  "version": "1.0.0",
  "released_at": "2026-12-03T00:00:00Z",
  "min_launcher_version": "1.0.0",
  "artifacts": [
    { "name": "Elysium.jar", "path": "/downloads/Elysium.jar", "sha256": "…", "size": 2714731 }
  ]
}
```

**Launcher changes.** `ArtifactStore` resolves artifact URLs against a base that comes from
the server's manifest, falling back to the pinned `repo.runelite.net` URLs baked into the
launcher. The launcher fetches `elysium-launcher.json` at startup; if the server's version
is newer it offers the update, and if `min_launcher_version` is above the running version it
refuses to play and links to the download page.

This is what makes "push updates out" real. Today a new game revision needs a new launcher
release, because the manifest is baked in. After the change, uploading the new client jars
and regenerating the manifest is enough — every player gets the new client on their next
launch.

**Deploy flow.** Upload → verify sha256 → write to a temporary name → atomic rename into
place → rewrite the manifest last. Players never observe a half-updated set.

**The signed-app constraint.** The `.jar` may replace itself. The packaged `.app` may not:
swapping the jar inside breaks the code signature and macOS refuses to run it, and the
notarisation ticket no longer matches. The app therefore detects a new version and sends
the player to the download page, where the new `.dmg` is signed and notarised.

## 8. Operations

- **systemd** units for the server and the site, `Restart=always` with a 10 second delay,
  ordered after PostgreSQL, reading secrets from a root-only `EnvironmentFile` per service.
- **PostgreSQL 16** as a service. The game points at it with `central.postgres.jdbc-url`;
  the site uses its own database in the same instance.
- **Backups**: nightly `pg_dump` of both databases, gzipped, 14-day retention, with an
  offsite copy. The RSA keys are backed up separately, encrypted at rest — see section 12,
  because that needs the owner's explicit agreement.
- **Firewall**: ufw allows 22, 80, 443 and 43594 only. 5432, 8080, 8090, 3000 and 8081
  stay on loopback.
- **SSH**: key-only authentication, no root login, a `deploy` user with sudo, password
  authentication disabled.
- **TLS**: Caddy with Let's Encrypt, which needs the public name resolving and port 80 open.
- **Monitoring**: Uptime Kuma watching `/admin/status`, plus a systemd timer checking disk
  space, since the cache and the artifact mirror both grow.
- **Logs**: journald with rotation; `journalctl -u elysium-server`.
- **OS updates**: unattended security patches, plus a documented monthly window for
  updating the game server itself.

**Deployment.** Code reaches the box by `git pull` as the deploy user. The game is
`./gradlew install` followed by `systemctl restart elysium-server`; the site is `npm ci`
and `npm run build` followed by `systemctl restart elysium-web`. The database is never
redeployed — it is backed up and migrated in place.

The admin API token is generated once and stored in `/etc/elysium/`, one root-owned
environment file per service, readable by that service and nothing else. `game.yml` may
also carry `admin.api-token` for local development.

## 9. Release pipeline and signing

The release job is rehearsable: `workflow_dispatch` with `rehearse_release` collects and
verifies the installers without publishing anything. That path has been exercised and
collects eight artifacts — seven installers plus `Elysium.jar`.

macOS builds are signed and notarised, and stapled, which is verified locally. For the
release artifacts to carry the same signature, CI needs the Developer ID certificate
imported into a temporary keychain and a notary profile created on the runner, which means
the certificate and its password as GitHub secrets. Until those secrets exist, CI produces
unsigned macOS builds and the release job should be run in rehearsal mode rather than
publishing.

Windows installers stay unsigned. The release job's verify step now also fails on a
missing `.jar`, so a broken set cannot ship.

## 10. Sequencing

Each phase is independently shippable and is verified before the next begins.

| Phase | Produces | Verified by |
|---|---|---|
| 1. VPS baseline | Box, DNS, TLS, firewall, PostgreSQL, systemd units, deploy user, backup job | The server boots on the VPS and answers on 43594; `curl` over TLS reaches `/jav_config.ws` |
| 2. Admin API | The `api/admin` module, closed auto-create, bans, maintenance, status | A script creates an account through the API and logs in with it; an unknown login is rejected; a banned login is refused |
| 3. Website | The `EchoSh0t/Elysium-Web` repository, public pages, admin panel | Registering on the site produces a playable account; the admin panel shows live status and can flip maintenance |
| 4. Downloads and update push | The mirror, the manifest, the launcher's manifest fetch and update prompt | Changing the manifest makes the launcher pick up a new artifact without a launcher release |
| 5. Release signing | CI keychain import, notary profile, signed release artifacts | A rehearsal run shows a notarised `.dmg`, and `spctl` accepts the published artifact |

## 11. Out of scope

- **League task list.** The reference site has one; it needs a per-player task-progress
  concept the server does not have.
- **Vote and rewards.** Needs a vote-site integration and a way to grant in-game rewards.
- **Mobile clients.** The client is a RuneLite desktop client.
- **Multi-box deployment.** One box, with the site able to move later.
- **Windows code signing.**

## 12. Open inputs

These are needed from the owner and are not assumed anywhere in this design:

1. **The public name** for the site, the downloads and the game host. Everything else in
   this document that says `PLAY_DOMAIN` or `PLAY_HOST` is this one value.
2. **The VPS provider and size.** The design assumes 2 vCPU / 4 GB / 60 GB.
3. **The VPS IP address**, once provisioned, so `codebase` and `param=17` can be set and
   the connection can be tested from a second machine.
4. **The macOS CI signing secrets**, or a decision to keep signing local-only. The local
   path is already working and verified.
5. **Agreement to back the RSA keys up off-box.** This means the private key in
   `.data/game.key` leaves the machine, encrypted at rest. Losing it is not fatal — the
   launcher re-reads the modulus from the jav_config — but every player would have to
   re-patch, so it is worth doing and is not something to decide on the owner's behalf.

## 13. Risks

| Risk | Mitigation |
|---|---|
| The admin API becomes a privilege-escalation path | It binds to loopback, requires a bearer token, and the token lives in a root-only environment file readable only by the web service |
| Two writers on the game database | The site never touches the game database; every game mutation goes through the admin API |
| The site is a single point of failure for registration | Players keep playing if the site is down; only new registrations stop. The admin API is the only dependency and it lives in the game process |
| The launcher stops working after a manifest change | The launcher keeps the baked-in manifest as a fallback, and the verify step in CI proves the manifest is complete before it is published |
| A player is banned but can still log in | Bans are enforced by the game at login, not by the site |
| Maven Central rate-limits the Linux CI runner | Four build attempts with 60/120/180 second backoff |
| The game server is updated and the players are logged out | A documented monthly window, and the site shows a maintenance notice while the server restarts |

## 14. Verification

Each phase carries its own check. The estate as a whole is verified when:

- A player on a second machine installs the published `.dmg`, connects to the VPS over
  43594, logs in with a website-registered account and reaches the world list.
- The launcher on that machine reports the server's manifest version, and a deliberate
  manifest change is picked up without a launcher release.
- The admin panel shows live player count, refuses a banned account, and a maintenance
  toggle stops new logins with a message the client displays.
- The macOS `.dmg` passes `spctl -a -t open --context context:primary-signature` with
  `source=Notarized Developer ID`, and the staple validates.

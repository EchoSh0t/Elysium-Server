# Elysium — Foundation Design

**Date:** 2026-12-02
**Status:** Approved
**Scope:** Server foundation only. Client connection and game content follow as separate milestones.

---

## 1. What Elysium is

Elysium is a RuneScape private server built on OpenRune-Server. The gameplay target is
**vanilla OSRS at live rates** — the differentiator is content completeness, not custom
mechanics, boosted rates or a custom client.

Upstream's own progress report gives the size of the gap Elysium has to close:

| Category | Upstream | Gap |
|---|---|---|
| Skills | 20/23 | 3 |
| Bosses | 34/179 | 145 |
| Raids | 0/4 | 4 |
| Minigames | 2/46 | 44 |

Quests, drops, travel and interfaces are additional real work not counted above
(see `PROGRESS.md`, which is generated and must never be hand-edited).

**Explicitly out of scope for the foundation:** custom rates, custom items, custom quests,
a custom client, a launcher, and the player-facing website. The website is a later
milestone and will be **rebuilt from scratch** — no code from the previous project is
carried over.

---

## 2. Starting point

A fresh clone of `https://github.com/OpenRune/OpenRune-Server.git` at upstream `main`
(commit `245277edd`), with no local commits and no prior project code. Nothing from the
previous project is reused.

### Verified environment

| Item | Value |
|---|---|
| JDK | Temurin 21.0.12.1 (arm64) at `/Library/Java/JavaVirtualMachines/temurin-21.jdk` |
| Gradle | 9.0.0 via wrapper |
| Kotlin | 2.2.0 |
| Workspace | `/Users/snail/Documents/MiniMax/ElysiumRSPS` |
| Git identity | `EchoSh0t <309337452+EchoSh0t@users.noreply.github.com>` |
| GitHub CLI | authenticated as `EchoSh0t`, scopes `repo`, `workflow`, `delete_repo` |

### Verified baseline build

`./gradlew install` performs the bootstrap: downloads the OSRS cache, builds the
`or-cache` artefacts, regenerates `api/generated` sources, generates the RSA keys and
copies `game.example.yml` to `game.yml`.

Result on this machine:

- `.data/cache` — 332 MB (OSRS revision 242 cache, built from the OpenRune file store)
- `api/generated` — 451 generated Kotlin sources
- `.data/game.key`, `.data/client.key` — RSA keypair generated
- `game.yml` — created

`./gradlew run` then boots successfully:

```
Server ready in 24.296220750s (plugin-modules=869.595250ms, guice=610.025333ms,
config=1.047366875s, cache=4.843226791s, map=4.205672917s, bootstrap-get=1.101730458s,
scripts=7.280582875s, services-start=11.610566417s)
Revision: 242
Bound to ports: 43594
Loaded 792 scripts.
```

Runtime services confirmed listening: game port `43594`, central HTTP `8080`, world-link
`9091`, embedded PostgreSQL on `localhost:59282` (23 Flyway migrations applied).

---

## 3. Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Scope of fresh start | Server first; website later, rebuilt from scratch | Keeps the first milestone to something verifiable |
| Revision | 242 (upstream `main`, unchanged) | Fresh start constrains nothing to 241; upstream's monthly bumps stay pullable |
| Game identity | Vanilla-live rates, fill content gaps | Makes the roadmap concrete and matches upstream's data-driven model |
| Rates | 1x XP, live quest gating | The seeded realm ships **150x XP** and bypasses quest requirements — "vanilla-live" is not the upstream default and has to be set deliberately (§6.3) |
| Repository | New standalone `EchoSh0t/Elysium-Server`, `upstream` remote tracked | Keeps upstream updates pullable and "what's mine" always answerable |
| Repository visibility | Public | Matches the user's other repos and allows upstream contribution |
| Content placement | New `content/elysium/` module tree | Zero root-file edits, so upstream merges never conflict with our work |

---

## 4. Repository and branch model

### Remotes

| Remote | URL | Role |
|---|---|---|
| `upstream` | `https://github.com/OpenRune/OpenRune-Server.git` | Source of truth for upstream code; fast-forward target |
| `origin` | `https://github.com/EchoSh0t/Elysium-Server.git` | Our working copy; pushes go here |

`origin` is created as a **standalone** repository, not a GitHub fork, so the Elysium
history is ours from the start. Upstream is tracked as a second remote instead, which
gives the same pull capability without tying the repo to GitHub's fork UI.

### Branches

| Branch | Rule | Purpose |
|---|---|---|
| `main` | Mirrors `upstream/main` exactly. Zero local commits. | Fast-forward target. Never edited directly. |
| `elysium` | Our work. Rebased onto `upstream/main` regularly. | Every Elysium commit lives here. |

The invariant that matters: **`main` never diverges from upstream**. That makes upstream
updates a rebase with no merge commit and no conflict resolution on upstream's files:

```bash
git fetch upstream
git rebase upstream/main        # on elysium
git push origin elysium main
```

It also gives a permanent answer to "is this mine or upstream's":

```bash
git log upstream/main..elysium   # exactly the Elysium commits
```

The previous project had drifted away from this model — its local branch had no commits
distinct from its fork's `origin/main`, and modified `.data/gamevals/*.rscm` files were
sitting uncommitted. That is the failure mode this branch layout exists to prevent.

---

## 5. Content isolation

All Elysium-authored gameplay lives in new modules under `content/elysium/`:

```
content/elysium/<feature>/            # Kotlin game scripts
content/elysium/<feature>-pack/        # cache data: dbtables, enums, sprites, gamevals.toml
```

This works with **no root-file edits** because of two upstream mechanisms:

1. `settings.gradle.kts` calls `includeProjects(project(":content"))`, which walks
   `content/` and includes any directory containing a `build.gradle.kts`.
2. `PluginScriptLoader` classpath-scans for `PluginScript` subclasses at startup and
   Guice-injects their `@Inject` constructors, so no registration is required.

Consequences:

- Adding a feature touches only files under `content/elysium/`.
- Upstream rebases never conflict with our work, because upstream does not know our
  directories exist.
- Custom gamevals go in the feature module's `src/main/resources/gamevals.toml`, then
  the cache is rebuilt with `./gradlew :or-cache:buildCache` (or `mergePluginGamevals`).

Upstream's own content tree stays untouched. If upstream content needs fixing, the fix
is either an upstream pull request or a local patch that is clearly separated from new
Elysium features.

---

## 6. Branding, rates and configuration

### 6.1 Server identity

| Setting | Where | Value |
|---|---|---|
| Server name | `game.yml` → `name` | `Elysium` |
| Game port | `game.yml` → `game-port` | `43594` |
| Revision | `game.yml` → `revision` | `242` |
| World id | `game.yml` → `world` | `255` |

`game.yml` is local state and is not committed.

### 6.2 Realm configuration lives in the database

The realm row is **not** a repo file. `RealmConfigLoader` reads it from the central
server's PostgreSQL database, and the central server ships as an external artifact
(`dev.or2:openrune-central:2.0.2`) whose Flyway migrations seed the row. The seeded
realm was observed live:

```
realm_id                   | 255
name                       | development
login_message              | Welcome to OpenRune.
dev_mode                   | 1
require_registration       | 0
auto_assign_display_names  | 1
player_xp_rate_in_hundreds | 15000
global_xp_rate_in_hundreds | 100
```

The embedded database is reachable with `psql -h localhost -p 59282 -U postgres -d postgres`
while the server runs (port and credentials come from the central config).

Branding is applied with a single update:

```sql
UPDATE realms
SET name = 'Elysium',
    login_message = 'Welcome to Elysium.'
WHERE realm_id = 255;
```

**This must be reproducible.** The database lives under `.data/postgres`, which is local
state, so a fresh clone would come back with "Welcome to OpenRune." unless Elysium
ships an idempotent setup script that applies its realm settings after `install`. That
script is part of Milestone 1.

### 6.3 Rates audit — the server is not vanilla-live out of the box

`baseXpRate` is "the base xp rate assigned to new players during registration", and
effective XP is `baseXpRate × globalXpRate`. The seeded realm sets
`player_xp_rate_in_hundreds = 15000`, i.e. **150x XP** — a rate-multiplied server, not
the vanilla-live target Elysium was chosen for.

Live rates therefore require changing the realm row and `game.yml`:

| Setting | Current | Elysium target | Where |
|---|---|---|---|
| Base XP rate | `15000` (150x) | `100` (1x) | `realms.player_xp_rate_in_hundreds` |
| Global XP rate | `100` (1x) | `100` (1x) | unchanged |
| Quest requirements | `assume-completed` | `respect-progress` | `game.yml` → `gameplay.quest-requirements.mode` |
| Level-up popups | `false` | `true` | `game.yml` → `gameplay.level-up-popups` |
| Drop rate multiplier | `1.0` | `1.0` | unchanged |
| Farming growth | `1` | `1` | unchanged |
| Run energy drain | `1` | `1` | unchanged |

The realm row's XP rate only applies to players registered **after** the change, so this
runs before any account is created.

`gameplay.bots-enabled` and `require_registration` are left as upstream ships them;
both are operator conveniences rather than rate settings, and `require_registration` is
already `0` in the seeded realm.

---

## 7. Fixing `gradlew install`

### The defect

`./gradlew install` fails under Gradle 9's configuration cache, which upstream enables in
`gradle.properties` (`org.gradle.configuration-cache=true`):

```
- Task :install of type `org.gradle.api.tasks.JavaExec`: cannot serialize Gradle script
  object references as these are not supported with the configuration cache.
- Task :install of type `org.gradle.api.tasks.JavaExec`: cannot serialize object of type
  `org.gradle.api.internal.project.DefaultProject`, a subtype of `org.gradle.api.Project`,
  as these are not supported with the configuration cache.
```

Root cause: the root `build.gradle.kts` `install` task calls **Project API inside a task
action**:

```kotlin
tasks.register<JavaExec>("install") {
    doLast {
        copy {                                  // <- Project.copy
            into(rootProject.projectDir)       // <- Project reference
            from("game.example.yml") { rename { "game.yml" } }
        }
    }
}
```

A task action must not capture `Project`. Upstream CI never runs `install` — `ci.yml`
runs `:or-cache:freshCache`, `generateRsa` and `assemble` separately — so the defect was
never caught upstream.

### The fix

Hoist every Project-derived value into a local at configuration time and use plain
`java.io.File` operations inside the action:

```kotlin
tasks.register<JavaExec>("install") {
    // ...
    val exampleConfig = file("game.example.yml")
    val targetConfig = rootProject.projectDir.resolve("game.yml")

    doLast {
        exampleConfig.copyTo(targetConfig, overwrite = true)
        logger.lifecycle("Installation process completed.")
    }
}
```

`copyTo` throws if the source is missing, so a failed bootstrap fails loudly instead of
silently producing an empty `game.yml`.

### Acceptance

`./gradlew install` completes with exit code 0 **with the configuration cache enabled**
(no `--no-configuration-cache` flag), and produces the same `.data`, `game.yml` and
generated-source state as the manual CI-equivalent sequence.

This is small enough to be an upstream pull request, and worth offering upstream once it
is verified locally.

---

## 8. Client access

RSProx — the client upstream recommends — **does not support macOS**. The viable path on
this machine is:

| Component | Choice | Reason |
|---|---|---|
| Client | RuneLite 1.13.6 (official) | Ships OSRS revision 242; runs on macOS; plugin ecosystem |
| Cache | Revision 242 | Must match the server's revision exactly |
| RSA | Modulus from `.data/client.key` | The client must trust the server's key |
| Endpoint | `jav_config.ws` pointing at `127.0.0.1:43594` | Direct local connection |

The client's RSA modulus is patched into the client jar and `jav_config.ws` is rewritten
to point at the local server. Upstream's `OpenRune-Bootstrap` is server-side hosting
infrastructure (it publishes client feeds), not a local patcher, so this needs a small
local script.

### Developer tooling

`OpenRune-Developer-Tools` runs an MCP server inside the client at
`http://127.0.0.1:7780/mcp`, letting an agent drive and observe the game directly:
screenshot interfaces, read varbits, walk dialogue trees, interact with NPCs and objects.
Its install path covers both `.runelite` and `.rsprox` sideload folders, so it works on
macOS with the RuneLite-based client.

This is what makes in-game verification automatable instead of manual, and it gates
efficient content work. It belongs in the client milestone, not the foundation.

---

## 9. Milestones

### Milestone 1 — Foundation *(this design)*

| # | Task | Done when |
|---|---|---|
| 1.1 | Create `EchoSh0t/Elysium-Server` (public) and wire `origin` + `upstream` | `git remote -v` shows both; `git ls-remote` succeeds |
| 1.2 | Establish `main` (mirror) and `elysium` (work) branches | `main` has zero local commits; `elysium` diverges only by Elysium commits |
| 1.3 | Rebrand the server: `game.yml` → `name: "Elysium"` | Server logs `Elysium` |
| 1.4 | Ship an **idempotent** realm setup script (realm name, login message, 1x XP rate) and run it | `realms` row reads `Elysium` / "Welcome to Elysium." / `player_xp_rate_in_hundreds = 100`; running the script twice changes nothing |
| 1.5 | Audit the rest of `game.yml` against live rates | `game.yml` matches the table in §6.3 (quest requirements `respect-progress`, level-up popups `true`) |
| 1.6 | Fix the `install` config-cache defect | `./gradlew install` exits 0 with the config cache enabled |
| 1.7 | Scaffold `content/elysium/` with one small self-contained example feature — a single NPC with dialogue | The feature loads and is visible in-game, added with no edits to root files |
| 1.8 | Write developer setup docs | A new contributor can clone → install → run → connect from the docs alone |
| 1.9 | Push `main` and `elysium` to `origin` | Both branches exist on GitHub |

### Milestone 2 — Client connection

RuneLite 1.13.6 patched for revision 242, connecting to `127.0.0.1:43594`; a client
launch script; the Developer-Tools MCP plugin wired in; verified by logging in, spawning
an item via `::item`, and reading back game state over MCP.

### Milestone 3 — Content

Close the upstream gaps, in order of player-visible impact: raids (0/4), then bosses
(34/179), then minigames (2/46), then the remaining skills and quests. Each feature is a
new `content/elysium/<feature>/` module, verified in a live client via MCP.

### Later

The player-facing website (accounts, staff admin, player tools) — **rebuilt from scratch**,
not ported. The launcher is a separate project from the website.

---

## 10. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Upstream's next revision bump breaks Elysium content | Rebase conflicts, stale gamevals | Rebase onto `upstream/main` in small steps, never batched across a bump; re-run `:or-cache:buildCache` after each bump |
| Content-module name collides with an upstream module | Build failure on rebase | Elysium modules live under `content/elysium/`, a directory upstream does not use |
| Gamevals drift as the cache changes | Runtime "unmapped gameval" errors at boot | `gamevals.toml` symbols are explicit and full (never templated); `:or-cache:checkGamevals -PfailOnMissing` in CI |
| macOS client patching is fiddly | Delays Milestone 2 | Patch script is isolated and repeatable; RuneLite is a standard Java app, so no exotic tooling |
| Public repository exposure | Content visible to other server owners | Accepted — it matches the user's existing repos and enables upstream contribution. Reversible with one GitHub setting |

---

## 11. Verification

Foundation is verified by observable state, not assumption:

1. `./gradlew install` → exit 0, configuration cache enabled, no `--no-configuration-cache`.
2. `./gradlew run` → `Server ready in ...`, `Revision: 242`, `Bound to ports: 43594`.
3. `lsof -nP -iTCP:43594 -sTCP:LISTEN` → the server process is listening.
4. `git log upstream/main..elysium` → exactly the Elysium commits, nothing from upstream.
5. `git diff upstream/main --stat` → only Elysium-authored paths: `content/elysium/**`,
   `docs/**`, the realm setup script under `tools/elysium/**`, the config template
   `game.example.yml`, the Elysium NPC spawn under `.data/raw-cache/map/npcs/`, and the
   `install` fix in `build.gradle.kts`. Nothing under `api/`, `engine/`, `server/`,
   `or-cache/`, `build-logic/`, `tools/` outside `tools/elysium/`, or `content/` outside
   `content/elysium/`.
6. `psql` against the embedded database → the `realms` row matches §6.3.
7. `./gradlew :or-cache:checkGamevals -PfailOnMissing` → no unmapped symbols.
8. `./gradlew test` → green.

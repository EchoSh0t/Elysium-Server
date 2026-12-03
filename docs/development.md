# Elysium — development setup

Elysium is a RuneScape private server built on [OpenRune-Server](https://github.com/OpenRune/OpenRune-Server),
running OSRS revision **242**. The gameplay target is vanilla OSRS at live rates: 1x experience,
upstream's content gaps filled in (skills 20/23, bosses 34/179, raids 0/4, minigames 2/46).

## Requirements

| Tool | Version |
|---|---|
| JDK | 21 (Temurin) |
| PostgreSQL client | any — only `psql` is needed, for the realm configuration script |
| Git | 2.40+ |

Check the JDK:

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
java -version
```

On Homebrew, `psql` may not be on the default PATH:

```bash
export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
```

## Branches

| Branch | Rule |
|---|---|
| `main` | Mirrors `upstream/main` exactly. Never commit here. |
| `elysium` | All Elysium work. Rebased onto `upstream/main`. |

`git log upstream/main..elysium` shows exactly what Elysium has changed.

To pull in upstream's changes (upstream bumps the revision roughly monthly):

```bash
git fetch upstream
git rebase upstream/main
git push origin elysium main
```

## First-time setup

```bash
git clone https://github.com/EchoSh0t/Elysium-Server.git
cd Elysium-Server
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew install
```

`install` downloads the OSRS cache (about 330 MB), builds the cache artefacts,
generates the RSA keys in `.data/`, and writes `game.yml` from `game.example.yml`.
Expect 3–5 minutes on the first run.

The task is configuration-cache compatible, so repeated installs are fast.

## Running the server

```bash
./gradlew run
```

The server is ready when it logs `Server ready in ...`. It listens on:

| Port | Purpose |
|---|---|
| 43594 | Game (client) port |
| 8080 | Central HTTP API |
| 9091 | Central world-link |

The embedded PostgreSQL instance picks a **random port on every boot**.

The boot log also reports how many plugin scripts were registered. Upstream ships 793;
every Elysium content module adds one.

## Applying the Elysium realm configuration

The realm row (server name, login message, XP rate) lives in the `realms` table
of the embedded database, which is local state — a fresh clone starts with
upstream's defaults. Apply Elysium's values with the server running:

```bash
./gradlew elysiumRealm
```

Restart the server afterwards; the realm configuration is read once at startup.

The script is idempotent, so running it again is harmless.

To inspect the current realm row:

```bash
export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
PORT="$(sed -n '4p' .data/postgres/postmaster.pid)"
PGPASSWORD=postgres psql -h localhost -p "${PORT}" -U postgres -d postgres \
  -x -c "SELECT * FROM realms WHERE realm_id = 255;"
```

## Adding content

New gameplay goes in `content/elysium/<feature>/`. Gradle discovers the module
automatically and the plugin loader registers the script at startup, so **no
root file needs editing**.

```
content/elysium/guide/
├── build.gradle.kts
└── src/
    ├── main/kotlin/org/rsmod/content/elysium/guide/
    │   ├── ElysiumGuideScript.kt
    │   └── ElysiumGuide.kt
    └── test/kotlin/org/rsmod/content/elysium/guide/
        └── ElysiumGuideTest.kt
```

A script is a `PluginScript` subclass that binds handlers in `startup()`:

```kotlin
public class ElysiumGuideScript @Inject constructor() : PluginScript() {
    override fun ScriptContext.startup() {
        onOpNpc1("npc.clerk") { startDialogue(it.npc) { greet() } }
    }
}
```

Handlers use **gameval symbols** (`"npc.clerk"`, `"obj.star_dust"`), never raw
numeric ids. Game data belongs in the cache as dbtables and enums rather than
in Kotlin maps.

> **If a new module does not show up in the boot log**, Gradle's configuration
> cache can hold a stale runtime classpath, and the classpath scan then misses
> the module entirely — the plugin script count stays at the baseline. Run
> `rm -rf .gradle/configuration-cache` and boot again before concluding the
> module failed to register.

### Spawning NPCs

Spawns live as TOML in `.data/raw-cache/map/npcs/`, one `[[spawn]]` block per
NPC, and are packed into the cache by `:or-cache:buildCache`:

```toml
[[spawn]]
npc = "npc.clerk"
coords = "0_50_50_33_35"
```

`coords` is `level_mx_mz_lx_lz`. The file name is yours to choose — every
`.toml` in that directory is packed.

### Tests

Unit tests live in `src/test/kotlin`. Upstream also has a game-test harness in
`src/integration/kotlin` (wired up by the `integration-test-suite` plugin), but it needs a live
player coroutine that it does not create, so dialogue paths cannot be driven from it. Prefer
pure functions plus a server-level boot check:

```bash
./gradlew :content:elysium:guide:test
```

### Rebuilding the cache

After adding or changing a `-pack` module's resources or a `gamevals.toml`:

```bash
./gradlew :or-cache:buildCache
```

(`:or-cache:mergePluginGamevals` also exists, but it writes release-CI artefacts
into `.data/gamevals/*.rscm` — ordinary development does not need it.)

Check that every symbol resolves:

```bash
./gradlew :or-cache:checkGamevals -PfailOnMissing
```

## Project layout

| Path | Purpose |
|---|---|
| `engine/` | Game loop, event bus, routing, coroutines, plugin framework |
| `api/` | DI-managed domain logic — the API plugins consume |
| `content/` | Gameplay plugins by category; Elysium's own live in `content/elysium/` |
| `server/` | Runtime: app, install, logging, services, plugin loader |
| `or-cache/` | Cache builder and gameval tooling |
| `tools/` | Operational scripts, including `tools/elysium/` |
| `docs/` | Project documentation |

See `AGENTS.md` at the repository root for the upstream development guide —
conventions, gamevals, interface rules and code style all still apply.

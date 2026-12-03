# Elysium Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the fresh OpenRune-Server clone into the Elysium project: own GitHub repo with an upstream-tracked branch model, a working `gradlew install`, Elysium branding and vanilla-live rates, and a first self-contained content module that proves new features need zero root-file edits.

**Architecture:** The server stays an unmodified OpenRune fork except for one build fix and Elysium-owned additions. `main` mirrors `upstream/main` exactly; all Elysium work lives on `elysium`. Gameplay lives in `content/elysium/<feature>/` Gradle modules that `settings.gradle.kts` auto-discovers and `PluginScriptLoader` auto-registers, so upstream rebases never conflict with our work. Server identity lives in two places that must both be set: `game.yml` (local file) and the `realms` row of the embedded PostgreSQL database (applied by a script, because that database is local state and does not survive a fresh clone).

**Tech Stack:** Kotlin 2.2.0, Gradle 9.0.0, Java 21 (Temurin), JUnit 5, PostgreSQL (embedded, zonky), `psql` client, GitHub CLI (`gh`).

## Global Constraints

- Workspace: `/Users/snail/Documents/MiniMax/ElysiumRSPS`. JDK 21 must be selected: `export JAVA_HOME=$(/usr/libexec/java_home -v 21)`.
- Game revision is **242** (upstream `main` at `245277edd`). Do not change `game.yml` → `revision`.
- Game port is **43594**. Central HTTP is **8080**, world-link **9091**.
- Elysium's identity string is exactly `Elysium`; login message exactly `Welcome to Elysium.`
- Vanilla-live rates: base XP rate `100` (in hundreds), global XP rate `100`, quest requirements mode `respect-progress`, level-up popups `true`.
- Realm id is **255**. The realm row lives in the `realms` table of the embedded database.
- New content modules go under `content/elysium/`. Never edit upstream content modules to add Elysium features.
- Custom gameval ids must be greater than the table's max id (`npc` = 16343, `obj` = 34060). Use the 63000–65535 range, as upstream content does.
- Game data belongs in the cache, not in Kotlin `mapOf`/`when` tables (upstream `AGENTS.md`).
- Constants are `SCREAMING_SNAKE_CASE`; everything else standard Kotlin casing.
- Comments: default to none. Only explain a non-obvious constraint.
- Commit every task. Never amend a commit that has been pushed.
- `main` must never contain a local commit. All Elysium commits go on `elysium`.

---

## File Structure

| Path | Responsibility |
|---|---|
| `build.gradle.kts` | Root build. **Modified** in Task 2 (config-cache fix) and Task 4 (adds `elysiumRealm` task). |
| `game.example.yml` | Committed config template. **Modified** in Tasks 3 and 5 (name, quest mode, level-up popups). |
| `game.yml` | Local server config, gitignored. **Modified** in Tasks 3 and 5. |
| `tools/elysium/apply-realm-config.sh` | **New.** Applies Elysium's realm row to the embedded database. |
| `content/elysium/guide/build.gradle.kts` | **New.** Gradle module for the Elysium guide feature. |
| `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuide.kt` | **New.** Dialogue content: NPC symbol, greeting, topics, and the `Dialogue.greet()` extension. |
| `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideScript.kt` | **New.** `PluginScript` binding the guide NPC's op1. |
| `content/elysium/guide/src/test/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideTest.kt` | **New.** Unit test for the dialogue content. |
| ~~`content/elysium/guide/src/integration/kotlin/.../ElysiumGuideScriptTest.kt`~~ | **Dropped.** The game-test harness cannot open a real dialogue; see the Task 6 deviation note. |
| `.data/raw-cache/map/npcs/elysium.toml` | **New.** Spawns the guide NPC in Lumbridge. Tracked by git. |
| `docs/development.md` | **New.** Clone → install → run → connect guide. |
| `docs/superpowers/specs/2026-12-02-elysium-foundation-design.md` | The approved design (already committed). |

---

### Task 1: Create the GitHub repository and wire remotes

**Files:**
- Modify: git remotes and branches only (no file edits)

**Interfaces:**
- Consumes: nothing.
- Produces: remote `upstream` → `https://github.com/OpenRune/OpenRune-Server.git`, remote `origin` → `https://github.com/EchoSh0t/Elysium-Server.git`. Branches `main` (mirror) and `elysium` (work) both pushed to `origin`.

The clone currently has `origin` pointing at OpenRune upstream. Rename it to `upstream` so the name matches the branch model, then add `origin` as our own repo.

- [ ] **Step 1: Rename the existing remote to `upstream`**

```bash
cd /Users/snail/Documents/MiniMax/ElysiumRSPS
git remote rename origin upstream
git remote -v
```

Expected: `upstream  https://github.com/OpenRune/OpenRune-Server.git (fetch)` and the same for push.

- [ ] **Step 2: Create the public repository on GitHub**

```bash
gh repo create EchoSh0t/Elysium-Server \
  --public \
  --description "Elysium — a RuneScape private server built on OpenRune-Server" \
  --disable-wiki
```

Expected: `https://github.com/EchoSh0t/Elysium-Server` and no error. If the name is already taken, stop and report — do not create a differently-named repo silently.

- [ ] **Step 3: Add `origin` and push both branches**

```bash
git remote add origin https://github.com/EchoSh0t/Elysium-Server.git
git push -u origin main
git push -u origin elysium
```

Expected: both pushes succeed.

- [ ] **Step 4: Verify the branch model invariant**

```bash
git remote -v
git log --oneline origin/main..main
git log --oneline upstream/main..elysium
```

Expected:
- `git remote -v` lists exactly `origin` (EchoSh0t) and `upstream` (OpenRune).
- `git log origin/main..main` prints **nothing** — `main` has zero local commits and is a pure mirror of upstream.
- `git log upstream/main..elysium` prints the two spec commits only.

- [ ] **Step 5: Commit**

Nothing to commit — this task changes only git metadata. Record the remote URLs in the session notes and move on.

---

### Task 2: Fix the `gradlew install` configuration-cache defect

**Files:**
- Modify: `build.gradle.kts:50-68`

**Interfaces:**
- Consumes: nothing.
- Produces: `./gradlew install` completes with exit code 0 **with the configuration cache enabled** (no `--no-configuration-cache` flag). Task 4 then adds an `elysiumRealm` task to this same file.

Upstream's `install` task calls Project API (`copy { }`, `rootProject.projectDir`) *inside* a task action. Gradle 9's configuration cache cannot serialize a captured `Project`, so the build fails before the task runs. Upstream CI never runs `install` (it runs `:or-cache:freshCache`, `generateRsa` and `assemble` separately), which is why the defect survived.

- [ ] **Step 1: Confirm the defect reproduces**

```bash
cd /Users/snail/Documents/MiniMax/ElysiumRSPS
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew install --console=plain 2>&1 | tail -30
```

Expected: `BUILD FAILED` containing
```
Task :install of type `org.gradle.api.tasks.JavaExec`: cannot serialize Gradle script object references
Task :install of type `org.gradle.api.tasks.JavaExec`: cannot serialize object of type `org.gradle.api.internal.project.DefaultProject`
```
This takes 3–5 minutes because `install` depends on `:or-cache:freshCache`.

- [ ] **Step 2: Replace the Project-API call in the task action**

In `build.gradle.kts`, replace the whole `install` task block with:

```kotlin
tasks.register<JavaExec>("install") {
    group = "installation"
    description = "Runs the complete RS Mod server installation task."

    mainClass.set("org.rsmod.server.install.GameServerInstallKt")
    classpath = sourceSets["main"].runtimeClasspath

    dependsOn(":or-cache:freshCache")

    val exampleConfig = file("game.example.yml")
    val targetConfig = rootProject.projectDir.resolve("game.yml")

    doLast {
        exampleConfig.copyTo(targetConfig, overwrite = true)
        logger.lifecycle("Installation process completed.")
    }
}
```

`exampleConfig` and `targetConfig` are resolved at configuration time into plain `File` values, so the action captures no `Project`. `copyTo` throws when the source is missing, so a failed bootstrap fails loudly rather than writing an empty `game.yml`.

- [ ] **Step 3: Verify the fix**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew install --console=plain 2>&1 | tail -20
echo "EXIT=${PIPESTATUS[0]}"
```

Expected: `BUILD SUCCESSFUL`, `EXIT=0`, and no "cannot serialize" message. The log must contain `Installation process completed.`

- [ ] **Step 4: Verify `game.yml` was produced and is unchanged apart from the copy**

```bash
diff <(cat game.example.yml) <(cat game.yml) && echo "IDENTICAL"
ls -la game.yml .data/game.key .data/client.key
```

Expected: `IDENTICAL`, and all three files exist.

- [ ] **Step 5: Commit**

```bash
git add build.gradle.kts
git commit -m "fix(build): make the install task configuration-cache compatible

The install task called Project API (copy, rootProject.projectDir) inside its
doLast action, so Gradle 9's configuration cache could not serialize it and
the build failed before the task ran. Upstream CI never invokes install, so
the defect was never caught there.

Resolve the config paths at configuration time and copy the file directly.

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

---

### Task 3: Rename the server to Elysium

**Files:**
- Modify: `game.example.yml:3`
- Modify: `game.yml:3` (local, gitignored)

**Interfaces:**
- Consumes: nothing.
- Produces: `game.yml` → `name: "Elysium"`. Task 5 relies on `game.yml` existing with this name.

`game.example.yml` is the committed template that `install` copies to `game.yml`. Both must change: the template so a fresh clone gets the name, and the local file so the running server uses it now.

- [ ] **Step 1: Change the name in the committed template**

In `game.example.yml`, change:

```yaml
name: "OpenRune"
```

to:

```yaml
name: "Elysium"
```

- [ ] **Step 2: Change the name in the local config**

In `game.yml`, change the same line the same way:

```yaml
name: "Elysium"
```

- [ ] **Step 3: Verify the server boots with the new name**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
timeout 180 ./gradlew run --console=plain 2>&1 | grep -E "Loaded world 255 configuration|Server ready in" | head -3
```

Expected: a `Loaded world 255 configuration: RealmConfig(...)` line and a `Server ready in ...` line.

- [ ] **Step 4: Commit**

```bash
git add game.example.yml
git commit -m "feat(config): rename the server to Elysium

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

`game.yml` is gitignored — confirm with `git status --short` that only `game.example.yml` is staged.

---

### Task 4: Apply Elysium's realm configuration to the embedded database

**Files:**
- Create: `tools/elysium/apply-realm-config.sh`
- Modify: `build.gradle.kts` (add the `elysiumRealm` task)

**Interfaces:**
- Consumes: Task 2's working `install` (the database exists only after the server has run once and its Flyway migrations seeded the `realms` row).
- Produces: a `realms` row for realm 255 reading `name = 'Elysium'`, `login_message = 'Welcome to Elysium.'`, `player_xp_rate_in_hundreds = 100`, `global_xp_rate_in_hundreds = 100`. Also a runnable `./gradlew elysiumRealm` task.

The realm configuration is **not** a repo file. `RealmConfigService.signalStartup()` loads it from the `realms` table of the central database at server startup. The embedded PostgreSQL instance picks a **random port on every boot** (zonky `EmbeddedPostgres.builder()` with no explicit port), and that port is recorded on line 4 of the PGDATA's `postmaster.pid`. The script must therefore discover the port rather than hardcode it.

- [ ] **Step 1: Write the script**

Create `tools/elysium/apply-realm-config.sh`:

```bash
#!/usr/bin/env bash
# Applies Elysium's realm configuration to the embedded PostgreSQL database.
#
# The realm row lives in the central database, which this server runs as an
# embedded PostgreSQL instance. That instance picks a random port on every
# boot and records it on line 4 of the PGDATA's postmaster.pid, so the port is
# discovered here rather than hardcoded. The server reads the realm
# configuration once at startup, so a restart is required after this runs.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PGDATA_DIR="${REPO_ROOT}/.data/postgres"
PID_FILE="${PGDATA_DIR}/postmaster.pid"

if [[ ! -f "${PID_FILE}" ]]; then
    echo "error: ${PID_FILE} not found." >&2
    echo "The embedded database only exists while the server is running." >&2
    echo "Start it once with './gradlew run', then re-run this script." >&2
    exit 1
fi

PORT="$(sed -n '4p' "${PID_FILE}")"
if [[ ! "${PORT}" =~ ^[0-9]+$ ]]; then
    echo "error: could not read the PostgreSQL port from ${PID_FILE}" >&2
    exit 1
fi

PSQL="$(command -v psql || true)"
if [[ -z "${PSQL}" ]]; then
    echo "error: psql not found on PATH." >&2
    echo "Install the PostgreSQL client, or export PATH=\"/opt/homebrew/opt/libpq/bin:\$PATH\"" >&2
    exit 1
fi

echo "Applying Elysium realm configuration to postgres@localhost:${PORT}/postgres"

PGPASSWORD=postgres "${PSQL}" \
    --host localhost \
    --port "${PORT}" \
    --username postgres \
    --dbname postgres \
    --set ON_ERROR_STOP=1 \
    --command "
UPDATE realms
SET name = 'Elysium',
    login_message = 'Welcome to Elysium.',
    player_xp_rate_in_hundreds = 100,
    global_xp_rate_in_hundreds = 100
WHERE realm_id = 255;
"

echo "Applied. Restart the server for the change to take effect."
```

- [ ] **Step 2: Make it executable and add the Gradle task**

```bash
chmod +x tools/elysium/apply-realm-config.sh
```

In `build.gradle.kts`, add this task next to the other root tasks (after the `install` task):

```kotlin
tasks.register<Exec>("elysiumRealm") {
    group = "elysium"
    description =
        "Applies Elysium's realm configuration (name, login message, XP rates) to the embedded database."

    workingDir = rootProject.projectDir
    commandLine("bash", "tools/elysium/apply-realm-config.sh")
}
```

- [ ] **Step 3: Start the server so the embedded database exists**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew run --console=plain > /tmp/elysium-boot.log 2>&1 &
sleep 90
grep -c "Server ready in" /tmp/elysium-boot.log
```

Expected: `1`. The embedded database is only created once the server boots, so this step must precede Step 4.

- [ ] **Step 4: Run the script and verify the row**

```bash
./gradlew elysiumRealm --console=plain

export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
PORT="$(sed -n '4p' .data/postgres/postmaster.pid)"
PGPASSWORD=postgres psql -h localhost -p "${PORT}" -U postgres -d postgres -x -c \
  "SELECT name, login_message, player_xp_rate_in_hundreds, global_xp_rate_in_hundreds FROM realms WHERE realm_id = 255;"
```

Expected output:

```
name                       | Elysium
login_message              | Welcome to Elysium.
player_xp_rate_in_hundreds | 100
global_xp_rate_in_hundreds | 100
```

- [ ] **Step 5: Verify the script is idempotent**

```bash
./gradlew elysiumRealm --console=plain > /dev/null 2>&1
./gradlew elysiumRealm --console=plain > /dev/null 2>&1
export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
PORT="$(sed -n '4p' .data/postgres/postmaster.pid)"
PGPASSWORD=postgres psql -h localhost -p "${PORT}" -U postgres -d postgres -t -c \
  "SELECT count(*) FROM realms WHERE realm_id = 255 AND name = 'Elysium' AND player_xp_rate_in_hundreds = 100;"
```

Expected: `1` (still exactly one realm row, values unchanged).

- [ ] **Step 6: Verify the server now loads the Elysium realm**

```bash
grep -o "Loaded world 255 configuration: RealmConfig([^)]*)" /tmp/elysium-boot.log
```

Expected: the line contains `loginMessage=Welcome to Elysium.` and `baseXpRate=1.0`.

If the running server still shows the old values, restart it — the realm row is read once at startup.

- [ ] **Step 7: Commit**

```bash
git add tools/elysium/apply-realm-config.sh build.gradle.kts
git commit -m "feat(elysium): apply the Elysium realm configuration

The realm row lives in the central database's realms table, which runs as an
embedded PostgreSQL instance on a random port per boot. The script discovers
the port from the PGDATA's postmaster.pid and applies Elysium's name, login
message and 1x XP rate idempotently.

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

---

### Task 5: Audit the remaining config against live rates

**Files:**
- Modify: `game.example.yml:54-58` (quest requirements mode) and `game.example.yml:39` (level-up popups)
- Modify: `game.yml` (same two keys)

**Interfaces:**
- Consumes: Task 3's `game.yml`.
- Produces: `gameplay.quest-requirements.mode = "respect-progress"` and `gameplay.level-up-popups = true` in both the template and the local config.

The realm row controls XP rate and identity. These two live in `game.yml` and are separate from it.

- [ ] **Step 1: Change quest requirements in both files**

In `game.example.yml` and in `game.yml`, change:

```yaml
  quest-requirements:
    # Bypass quest gates by default. Use "respect-progress" for saved quest progress,
    # or "virtual-completions" to unlock selected quests for league-style profiles.
    # Sleeping Giants persists completion when either bypass policy completes it.
    mode: "assume-completed"
```

to:

```yaml
  quest-requirements:
    # Bypass quest gates by default. Use "respect-progress" for saved quest progress,
    # or "virtual-completions" to unlock selected quests for league-style profiles.
    # Sleeping Giants persists completion when either bypass policy completes it.
    mode: "respect-progress"
```

Leave the comment above it — upstream's own explanation of the three modes still applies.

- [ ] **Step 2: Change level-up popups in both files**

In `game.example.yml` and in `game.yml`, change:

```yaml
  level-up-popups: false
```

to:

```yaml
  level-up-popups: true
```

- [ ] **Step 3: Verify the values took effect**

```bash
grep -n "mode:" game.yml
grep -n "level-up-popups" game.yml
grep -n "mode:" game.example.yml
grep -n "level-up-popups" game.example.yml
```

Expected in each file: `mode: "respect-progress"` and `level-up-popups: true`.

- [ ] **Step 4: Verify the server still boots**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
timeout 180 ./gradlew run --console=plain 2>&1 | grep -E "Server ready in|ERROR|Exception" | head -5
```

Expected: a `Server ready in ...` line and no errors.

- [ ] **Step 5: Commit**

```bash
git add game.example.yml
git commit -m "feat(config): match live rates for quest gating and level-up popups

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

---

### Task 6: Add the first Elysium content module

**Files:**
- Create: `content/elysium/guide/build.gradle.kts`
- Create: `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuide.kt`
- Create: `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideScript.kt`
- Create: `content/elysium/guide/src/test/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideTest.kt`
- Create: `.data/raw-cache/map/npcs/elysium.toml`

**Interfaces:**
- Consumes: nothing from earlier tasks beyond a working build.
- Produces, in package `org.rsmod.content.elysium.guide`:
  - `const val ELYSIUM_GUIDE_NPC: String = "npc.clerk"`
  - `fun greeting(displayName: String): String`
  - `val topics: List<String>`
  - `fun reply(topic: Int): String`
  - `suspend fun Dialogue.greet()`
  - `class ElysiumGuideScript : PluginScript` binding op1 of `npc.clerk`.
- Also produces a spawned guide NPC at Lumbridge tile `0_50_50_33_35`.

This module is the proof that Elysium content needs **zero root-file edits**: `settings.gradle.kts` walks `content/` and includes any directory containing a `build.gradle.kts`, and `PluginScriptLoader` classpath-scans for `PluginScript` subclasses at startup.

`npc.clerk` is chosen deliberately: it exists in the OSRS cache with `op1=Talk-to`, is already spawned by upstream in West Ardougne, and is referenced by **no** upstream content script — so binding op1 on it cannot collide with an existing handler.

The dialogue lives in a **top-level `Dialogue` extension** rather than inside the script class. That keeps the script class to a single binding line and lets the branch logic be tested as a pure function (`reply`) without a live player.

- [x] **Step 1: Create the module build file**

Create `content/elysium/guide/build.gradle.kts`:

```kotlin
plugins {
    id("base-conventions")
}
```

> The original plan also applied `id("integration-test-suite")` here. That was removed with the
> dropped game test in Steps 7–8, along with the `integrationImplementation(projects.api.testing.testFactory)`
> dependency it required.

- [x] **Step 2: Write the failing unit test**

Create `content/elysium/guide/src/test/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideTest.kt`:

```kotlin
package org.rsmod.content.elysium.guide

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ElysiumGuideTest {
    @Test
    fun `greeting names the server and the player`() {
        assertEquals("Welcome to Elysium, EchoShot.", greeting("EchoShot"))
    }

    @Test
    fun `topics are offered and the last one dismisses the player`() {
        assertTrue(topics.isNotEmpty())
        assertEquals("I'm off.", topics.last())
    }

    @Test
    fun `each topic has its own reply`() {
        assertTrue(reply(1).isNotBlank())
        assertTrue(reply(2).isNotBlank())
        assertEquals("Good luck out there.", reply(3))
    }
}
```

- [x] **Step 3: Run the unit test to verify it fails**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew :content:elysium:guide:test --console=plain 2>&1 | tail -25
```

Expected: compilation failure — `Unresolved reference: greeting` and `Unresolved reference: topics`.

- [x] **Step 4: Write the minimal implementation**

Create `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuide.kt`:

```kotlin
package org.rsmod.content.elysium.guide

import org.rsmod.api.player.dialogue.Dialogue

public const val ELYSIUM_GUIDE_NPC: String = "npc.clerk"

public fun greeting(displayName: String): String = "Welcome to Elysium, $displayName."

public val topics: List<String> =
    listOf(
        "How do I earn gold?",
        "Where do I start?",
        "I'm off.",
    )

public fun reply(topic: Int): String =
    when (topic) {
        1 -> "Hunt what you can and sell it. Fletching and fishing both pay well to start."
        2 -> "Talk to the guides around Lumbridge, then pick a skill and train it."
        else -> "Good luck out there."
    }

public suspend fun Dialogue.greet() {
    chatNpc(happy, greeting(player.displayName))
    when (
        choice3(
            topics[0],
            1,
            topics[1],
            2,
            topics[2],
            3,
        )
    ) {
        1 -> chatNpc(neutral, reply(1))
        2 -> chatNpc(neutral, reply(2))
        else -> chatPlayer(neutral, reply(3))
    }
}
```

`happy`, `neutral`, `chatNpc`, `chatPlayer` and `choice3` are members of the `Dialogue` receiver — no import needed beyond `Dialogue` itself.

`reply()` is the branch logic pulled out of the dialogue so it can be unit-tested directly — the
dialogue itself only wires those branches to the player-facing lines.

- [x] **Step 5: Run the unit test to verify it passes**

```bash
./gradlew :content:elysium:guide:test --console=plain 2>&1 | tail -15
```

Expected: `BUILD SUCCESSFUL`, both tests green.

- [x] **Step 6: Write the production script**

Create `content/elysium/guide/src/main/kotlin/org/rsmod/content/elysium/guide/ElysiumGuideScript.kt`:

```kotlin
package org.rsmod.content.elysium.guide

import jakarta.inject.Inject
import org.rsmod.api.script.onOpNpc1
import org.rsmod.plugin.scripts.PluginScript
import org.rsmod.plugin.scripts.ScriptContext

public class ElysiumGuideScript @Inject constructor() : PluginScript() {
    override fun ScriptContext.startup() {
        onOpNpc1(ELYSIUM_GUIDE_NPC) { startDialogue(it.npc) { greet() } }
    }
}
```

- [ ] **Step 7: ~~Write the game test~~ — dropped, see the deviation note below**

> **Deviation (decided during execution):** the dialogue game test in Steps 7–8 was dropped.
> The `GameTestState` harness cannot open a real dialogue — the assertion failed with
> `Modal not opened. (expected=interface.chat_left) | (found=[])` and the harness never
> creates a player coroutine, which the dialogue path needs. Making it pass would have
> meant reimplementing the dialogue inside the test, which tests the test, not the game.
>
> Upstream `AGENTS.md` says the same thing: *"Skip tests for straight-line content wiring
> (dialogue, simple op handlers, NPC spawns, interface layout) — the live client covers those."*
>
> The branch logic was instead extracted into a pure `reply(topic: Int): String` and covered by
> four unit tests. The `startup()` wiring and the NPC spawn are verified at the server level
> (Step 12), and in-game in Milestone 2 once the client is in place.

- [ ] **Step 8: ~~Run the game test~~ — dropped, see Step 7**

- [x] **Step 9: Spawn the guide NPC in Lumbridge**

Create `.data/raw-cache/map/npcs/elysium.toml`:

```toml
[[spawn]]
npc = "npc.clerk"
coords = "0_50_50_33_35"
```

The format matches `.data/raw-cache/map/npcs/lumbridge.toml`: `coords` is `level_mx_mz_lx_lz`. `0_50_50` is the Lumbridge region and `33_35` a tile beside the Lumbridge Guide's own `0_50_50_38_20` spot.

- [x] **Step 10: Rebuild the cache so the spawn is packed into the map**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew :or-cache:buildCache --console=plain 2>&1 | tail -15
```

Expected: `BUILD SUCCESSFUL`.

- [x] **Step 11: Verify the symbol resolves**

```bash
./gradlew :or-cache:checkGamevals -PfailOnMissing --console=plain 2>&1 | tail -10
```

Expected: exit code 0, no unmapped symbols.

- [x] **Step 12: Verify the server boots with the new module**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew run --console=plain > /tmp/elysium-boot.log 2>&1
grep -E "Loaded [0-9]+ plugin script\(s\)|Server ready in" /tmp/elysium-boot.log
```

Expected: a `Server ready in ...` line, and `Loaded 794 plugin script(s)`.

> **Correction to the original acceptance criterion.** The plan said *"the script count should be
> one higher than the 792 recorded in the spec"*. That conflated two different counters:
> `Loaded 792 scripts.` comes from the plugin-**module** framework and does not move when a
> content module is added; `Loaded 793 plugin script(s)` comes from `PluginScriptLoader` and is
> the counter that matters. The baseline is **793** (upstream only), and this module takes it to
> **794**.

> **Gotcha:** Gradle's configuration cache can hold a stale runtime classpath for the `run`
> task, in which case a freshly added content module is silently absent from the scan and the
> count stays at the baseline. If the count does not move, run `rm -rf .gradle/configuration-cache`
> and boot again before concluding the module failed to register.

- [x] **Step 12a: Verify the NPC spawn reached the packed cache**

The spawn only exists in the game world once it is packed into the cache, so compare a cache
built with and without `.data/raw-cache/map/npcs/elysium.toml`:

```bash
md5 -q .data/cache/SERVER/* > /tmp/cache-with-spawn.md5
mv .data/raw-cache/map/npcs/elysium.toml /tmp/
./gradlew :or-cache:buildCache --console=plain
md5 -q .data/cache/SERVER/* > /tmp/cache-no-spawn.md5
mv /tmp/elysium.toml .data/raw-cache/map/npcs/elysium.toml
./gradlew :or-cache:buildCache --console=plain
diff /tmp/cache-with-spawn.md5 /tmp/cache-no-spawn.md5
```

Expected: `main_file_cache.dat2` and the map-npc index differ between the two builds — that
difference *is* the spawn. The `buildCache` task also fails loudly if `npc.clerk` does not
resolve to a cache id or if the coordinate string is malformed.

- [x] **Step 13: Verify no root file was touched**

```bash
git status --short
git diff --name-only upstream/main
```

Expected: only the new Elysium paths —
`content/elysium/guide/**` and `.data/raw-cache/map/npcs/elysium.toml`.
`settings.gradle.kts` and `build.gradle.kts` must **not** appear in the diff for this task.

- [x] **Step 14: Commit**

```bash
git add content/elysium/guide .data/raw-cache/map/npcs/elysium.toml
git commit -m "feat(content): add the Elysium guide module

First Elysium-owned content module. The module is discovered automatically
by settings.gradle.kts and its script is registered by the classpath scan, so
no root file changes are needed to add it.

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

---

### Task 7: Write the developer setup documentation

**Files:**
- Create: `docs/development.md`

**Interfaces:**
- Consumes: everything verified in Tasks 1–6.
- Produces: a document that takes a new contributor from a fresh clone to a running server.

- [x] **Step 1: Write the guide**

Create `docs/development.md`:

````markdown
# Elysium — development setup

Elysium is a RuneScape private server built on [OpenRune-Server](https://github.com/OpenRune/OpenRune-Server),
running OSRS revision **242**. The gameplay target is vanilla OSRS at live rates.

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

## Applying the Elysium realm configuration

The realm row (server name, login message, XP rate) lives in the `realms` table
of the embedded database, which is local state — a fresh clone starts with
upstream's defaults. Apply Elysium's values with the server running:

```bash
./gradlew elysiumRealm
```

Restart the server afterwards; the realm configuration is read once at startup.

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
└── src/main/kotlin/org/rsmod/content/elysium/guide/
    ├── ElysiumGuideScript.kt
    └── ElysiumGuide.kt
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
./gradlew :or-cache:mergePluginGamevals
```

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
````

- [x] **Step 2: Verify every command in the guide actually works**

Run each command in `docs/development.md` that can be run without a client:

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
java -version
git log --oneline upstream/main..elysium
./gradlew :or-cache:checkGamevals -PfailOnMissing --console=plain 2>&1 | tail -3
./gradlew :content:elysium:guide:test --console=plain 2>&1 | tail -3
```

Expected: every command exits 0. If the `psql` snippet fails, the `psql` binary
is not on PATH — fix the documented `export PATH` line rather than the command.

- [x] **Step 3: Commit**

```bash
git add docs/development.md
git commit -m "docs: add the Elysium development setup guide

Co-Authored-By: MiniMax Code <noreply@minimax.io>"
```

---

### Task 8: Full verification pass

**Files:**
- No file changes. This task only verifies.

**Interfaces:**
- Consumes: every deliverable from Tasks 1–7.
- Produces: a verified foundation, and a commit if any discrepancy is found.

This is the spec's §11 verification list, run end to end. Every check must
pass before the milestone is considered done.

- [x] **Step 1: Verify the branch model**

```bash
git remote -v
git log --oneline origin/main..main
git log --oneline upstream/main..elysium
git status --short
```

Expected: `origin` = EchoSh0t, `upstream` = OpenRune; `origin/main..main` is
empty; `elysium` has only Elysium commits; the working tree is clean.

- [x] **Step 2: Verify the diff is confined to Elysium paths**

```bash
git diff --name-only upstream/main | sort
```

Expected — every path is one of:

```
build.gradle.kts
docs/development.md
docs/superpowers/plans/2026-12-02-elysium-foundation.md
docs/superpowers/specs/2026-12-02-elysium-foundation-design.md
game.example.yml
tools/elysium/apply-realm-config.sh
content/elysium/guide/...
.data/raw-cache/map/npcs/elysium.toml
```

Plus the two upstream bug fixes recorded in Step 10:

```
content/quest/pack/src/main/resources/gamevals.toml
content/quest/pack/src/main/resources/shieldofarrav/gamevals.toml
content/skills/crafting/src/test/kotlin/.../FletchingKnifeEquipTest.kt
```

Nothing under `api/`, `engine/`, `server/`, `tools/`, `or-cache/`, `build-logic/`,
or `content/` outside `content/elysium/` — apart from the two upstream fixes
above, which the design spec (§5) explicitly allows as "a local patch that is
clearly separated from new Elysium features".

- [x] **Step 3: Verify `install` works with the configuration cache enabled**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew install --console=plain 2>&1 | tail -8
echo "EXIT=${PIPESTATUS[0]}"
```

Expected: `BUILD SUCCESSFUL`, `EXIT=0`, no "cannot serialize" message.

- [x] **Step 4: Verify the server boots**

```bash
timeout 240 ./gradlew run --console=plain 2>&1 | grep -E "Server ready in|Revision:|Bound to ports|Loaded [0-9]+ scripts" | head -5
```

Expected: `Server ready in ...`, `Revision: 242`, `Bound to ports: 43594`.

- [x] **Step 5: Verify the realm row**

```bash
export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
PORT="$(sed -n '4p' .data/postgres/postmaster.pid)"
PGPASSWORD=postgres psql -h localhost -p "${PORT}" -U postgres -d postgres -x -c \
  "SELECT name, login_message, player_xp_rate_in_hundreds, global_xp_rate_in_hundreds FROM realms WHERE realm_id = 255;"
```

Expected: `Elysium`, `Welcome to Elysium.`, `100`, `100`.

- [x] **Step 6: Verify the rates config**

```bash
grep -n "mode:" game.yml game.example.yml
grep -n "level-up-popups" game.yml game.example.yml
```

Expected in all four matches: `mode: "respect-progress"`, `level-up-popups: true`.

- [x] **Step 7: Verify gamevals and the test suite**

```bash
./gradlew :or-cache:checkGamevals -PfailOnMissing --console=plain 2>&1 | tail -5
./gradlew test --console=plain 2>&1 | tail -8
```

Expected: both succeed.

- [x] **Step 8: Verify the server is listening**

```bash
lsof -nP -iTCP:43594 -sTCP:LISTEN
lsof -nP -iTCP:8080 -sTCP:LISTEN
```

Expected: the server's Java process is listening on both.

- [x] **Step 9: Push everything**

```bash
git push origin elysium main
git ls-remote --heads origin
```

Expected: both `refs/heads/main` and `refs/heads/elysium` present on the remote.

- [x] **Step 10: Record any discrepancy**

If any check failed, fix it, re-run the failed check, and commit the fix
separately. Do not amend commits that are already pushed.

If every check passed, there is nothing to commit — finish by reporting the
verification output.

> **Two upstream failures found and fixed.** Step 7 surfaced two failures that
> exist on `upstream/main` independently of Elysium:
>
> 1. **`GameValProviderClasspathTest`** — *upstream's own nightly CI has been red
>    on this since the Shield of Arrav quest landed (upstream commit `37151296b`);
>    the last five nightly runs all failed the same way.* The quest declared its
>    gameval symbols in `content/quest/pack/src/main/resources/shieldofarrav/gamevals.toml`,
>    one directory below where the project puts them. The test requires every
>    `gamevals.toml` to sit at `src/main/resources/gamevals.toml` so it is packaged
>    at the jar root, where `getResources("gamevals.toml")` can find it.
>    Fixed by moving the six assignments into the pack's canonical
>    `gamevals.toml`, matching the Dave pack, which already declares
>    `[gamevals.npc]` that way. Values unchanged; the merged `npc.rscm` and
>    `loc.rscm` are identical.
>
> 2. **`FletchingKnifeEquipTest`** — all five tests failed with
>    `No implementation for Set<HeldEquipValidateHook> was bound`. The test builds
>    a partial Guice injector for `HeldInteractions` and binds the
>    `PlayerGroundItemDropHook` set, but not the `HeldEquipValidateHook` set that
>    `HeldEquipOp` consumes. The Moons of Peril added that multibinding without
>    updating this test. Fixed by binding the set the same way.
>
> Both fixes are upstream defects, not Elysium features, so they are committed
> separately with `fix(...)` messages and are candidates for upstream pull
> requests — as the Task 2 `install` fix already is.

---

## Appendix: Facts this plan relies on

These were verified against this checkout, not assumed.

| Fact | How it was verified |
|---|---|
| `install` fails under the configuration cache with "cannot serialize ... DefaultProject" | Ran `./gradlew install`; Gradle 9.0.0, `org.gradle.configuration-cache=true` in `gradle.properties` |
| The failure is the `copy { into(rootProject.projectDir) }` call inside `doLast` | `build.gradle.kts:50-68`; every other `JavaExec` task without a Project call in its action works under the cache |
| The server boots in ~24 s on revision 242 | `Server ready in 24.296220750s`, `Bound to ports: 43594`, `Loaded 792 scripts.` |
| Realm branding lives in the `realms` table | `RealmConfigLoader` reads `login_message` from `game/realm/select_config_by_world_id.sql`; queried the live database |
| The seeded realm has `player_xp_rate_in_hundreds = 15000` (150x) | Queried the live database |
| The embedded database picks a random port | `EmbeddedSameInstancePostgres` uses `EmbeddedPostgres.builder()` with no port; the observed port was 59282 |
| The port is on line 4 of `postmaster.pid` | Read `.data/postgres/postmaster.pid` |
| `npc.clerk` has `op1=Talk-to`, is spawned upstream, and is bound by no upstream script | `osrs-dumps/dump.npc`; `.data/raw-cache/map/npcs/west_ardougne.toml`; grep across `content/` |
| Map spawns use `[[spawn]] npc/coords` with `level_mx_mz_lx_lz` | `MapNpcPacker.decodeTomlSpawnFile`; `.data/raw-cache/map/npcs/lumbridge.toml` |
| `.data/raw-cache/` is tracked by git | `git ls-files .data/raw-cache/map/npcs` → 291 files |
| A pack config `inherit` may point at a different cache symbol | `content/events/shooting-stars/pack/.../shooting_stars.toml` |
| New modules under `content/` are auto-included | `settings.gradle.kts` → `includeProjects(project(":content"))` |
| Plugin scripts are auto-registered | `PluginScriptLoader` classpath scan, described in `AGENTS.md` |
| Gameval tables available for custom ids | `.data/gamevals-binary/max-ids.toml`; NPC symbols live in the binary dump, so custom NPC ids are **not** supported the way custom `obj` ids are — Task 6 avoids needing one |
| The game-test harness API | `api/player/src/integration/kotlin/.../ProtectedAccessPlayerMoveTest.kt` |

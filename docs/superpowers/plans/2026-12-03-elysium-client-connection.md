# Elysium Client Connection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Get a real OSRS client connected to the Elysium server at `127.0.0.1:43594` on revision 242, with the OpenRune-Developer-Tools MCP plugin loaded, so that in-game verification of Elysium content is automatable instead of manual.

**Architecture:** The client is **not** patched by us. RSProx sits between the client and the server: it serves a rewritten `jav_config.ws` whose `server=` line points at the local game port, and it patches the client's RSA modulus so the client trusts Elysium's key (`.data/client.key`). That is exactly the arrangement upstream's `README.md` documents. Elysium supplies three things to it: the proxy target (`revision: 242`, the modulus, `game_server_port: 43594`), a macOS loopback-address whitelist (macOS only allows `127.0.0.1` by default, and RSProx binds a distinct loopback address per world), and the launch procedure.

**Tech Stack:** RSProx v1.0 (cross-platform Java launcher), RuneLite 1.13.6 (the build that ships OSRS revision 242), OpenRune-Developer-Tools 0.2.0 (MCP over HTTP), macOS app network entitlements.

## Global Constraints

- Game revision is **242**. Game port is **43594**. Never change `game.yml` → `revision`.
- The Elysium modulus is the `Modulus:` line of `.data/client.key`. **Never** copy `.data/game.key` (the private key) anywhere.
- `proxy-targets.yaml` lives at `~/.rsprox/proxy-targets.yaml`. It is machine state, not a repo file — but the *generator* that produces it is a repo file (see Task 2).
- RSProx's own README states private-server targets "only work with Windows and Linux, not macOS", while also listing its RuneLite patch path as working on all operating systems. macOS also needs the loopback whitelist. **Task 1's first job is to settle this empirically** — it is the single largest risk in this milestone.
- `~/.rsprox/` already exists on this machine, populated by the previous project (a revision-241 target, `latest-runelite-*.jar` from October 2026, and binary protocol captures under `binary/OpenRune Server/`). Treat it as machine state to update, not as code to port.
- The OpenRune-Developer-Tools plugin is already built from `main` (120 tools; the published `releases/latest` jar is the stale 54-tool build and must not be used) and copied to `~/.runelite/sideloaded-plugins/` and `~/.rsprox/sideloaded-plugins/`.
- The `openrune` MCP server is already registered in MCode at `http://127.0.0.1:7780/mcp` (HTTP transport, enabled, no credentials).

---

## Task 1: Settle RSProx on macOS

**Files:** None — this task only establishes what works.

**Interfaces:**
- Consumes: `rsprox-launcher.jar` from the `blurite/rsprox` v1.0 release (cross-platform Java; the release ships only `RSProxSetup.exe` and `RSProx.AppImage` for the GUI builds, so the jar is the macOS route).
- Produces: a recorded answer to "does RSProx's RuneLite path reach a custom proxy target on macOS?"

- [x] **Step 1: Download the launcher**

```bash
mkdir -p ~/tools/rsprox && cd ~/tools/rsprox
curl -L -o rsprox-launcher.jar \
  https://github.com/blurite/rsprox/releases/download/v1.0/rsprox-launcher.jar
```

- [x] **Step 2: Read the macOS loopback whitelist script from the RSProx README**

It is the `macOS Support (OSRS)` section. It whitelists loopback addresses for a group id — group `2` is Oldschool, **`3` is the first custom target**.

The mapping is exact, from `blurite/rsprox` `proxy/src/main/kotlin/net/rsprox/proxy/worlds/`:

- `LocalHostAddress.fromWorldId(worldId, config)` → `127.<worldId >> 8>.<worldId & 0xFF>.<suffix>`
- `LocalAddressRanges.osrsSuffix(targetId)` → `2 + targetId`, so target id `1` → suffix **`3`**

So the alias for world `w` in the Elysium target is `127.$((w / 256)).$((w % 256)).3`. `tools/elysium/client/whitelist-loopback.sh` implements exactly this and defaults to `GROUP_ID=3`, worlds 300–650.

- [ ] **Step 3: Run the whitelist script for group 3** — *needs the user's `sudo` password*

```bash
# exact commands from the RSProx README, GROUP_ID=3, MODE=+
```

- [ ] **Step 4: Start the proxy and read its log**

```bash
cd ~/tools/rsprox && export JAVA_HOME=$(/usr/libexec/java_home -v 21)
java -jar rsprox-launcher.jar > /tmp/rsprox.log 2>&1 &
```

Expected in the log: `Proxy launched on MAC` (this exact line is in the previous project's log from 2026-11-16, so the proxy itself does start on macOS).

- [ ] **Step 5: Record the outcome**

Three outcomes, and what each means:

| Outcome | Meaning | Next |
|---|---|---|
| Proxy starts, RuneLite downloads, connects to the custom target | The documented route works | Continue to Task 2 |
| Proxy starts but the client cannot connect | macOS is genuinely unsupported for custom targets | Fall back to Task 2's alternative: a standalone client patch script (see the "Fallback" note below) |
| Proxy starts but cannot fetch a revision-242 RuneLite | RSProx v1.0 is too old for rev 242 | Pin RuneLite via the target's `runelite_bootstrap_url` / `runelite_bootstrap_commit_hash` fields, or fetch the rev-242 RuneLite ourselves |

> **Fallback if RSProx cannot do custom targets on macOS:** write the patch script the foundation spec §8 already anticipated
> (*"The client's RSA modulus is patched into the client jar and `jav_config.ws` is rewritten to point at the local
> server … this needs a small local script"*). The two inputs are known and local: the modulus from `.data/client.key`
> and a `jav_config.ws` whose `server=` line is `127.0.0.1:43594`. `OpenRune/Launcher` (OpenRune's RuneLite-launcher
> fork, with `build-osx-aarch64.sh`) and `OpenRune/OpenRune-Injector` (`com.openosrs.injector`) are the upstream
> building blocks for it.

---

## Task 2: Generate the Elysium proxy target

**Files:**
- Create: `tools/elysium/client/write-proxy-target.sh`

**Interfaces:**
- Consumes: `.data/client.key` (the modulus), `game.yml` (the revision and port).
- Produces: `~/.rsprox/proxy-targets.yaml` with one Elysium target.

- [x] **Step 1: Write the generator**

The script reads the modulus out of `.data/client.key` and writes the target file. It must not print the modulus to stdout.

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MODULUS="$(sed -n 's/^Modulus: //p' "$ROOT/.data/client.key")"
REVISION="$(sed -n 's/^revision: *//p' "$ROOT/game.yml")"
PORT="$(sed -n 's/^game-port: *//p' "$ROOT/game.yml")"

test -n "$MODULUS" || { echo "no modulus in .data/client.key" >&2; exit 1; }
test -n "$REVISION" || { echo "no revision in game.yml" >&2; exit 1; }

cat > "$HOME/.rsprox/proxy-targets.yaml" <<YAML
config:
  - id: 1
    name: Elysium
    jav_config_url: https://client.blurite.io/jav_local_242.ws
    varp_count: 15000
    revision: $REVISION
    game_server_port: $PORT
    modulus: $MODULUS
YAML

echo "Wrote $HOME/.rsprox/proxy-targets.yaml (revision $REVISION, port $PORT)."
```

> `jav_config_url` points at the upstream-hosted `jav_local_242.ws` because RSProx fetches it to learn the client's
> jar URLs and then rewrites the `server=` line to `127.0.0.1:<game_server_port>`. RSProx's `ProxyTargetConfig`
> carries `gameServerPort` with a default of `43594` — the same port Elysium uses — which is the mechanism that
> makes a *remote* jav_config usable against a *local* server. If Task 1 shows the rewrite does not happen, this
> becomes a locally-served `jav_config.ws` instead; that is the one-line difference between the two routes.

- [x] **Step 2: Run it and verify the file**

```bash
bash tools/elysium/client/write-proxy-target.sh
```

Expected: the file exists, and its `modulus:` value matches the `Modulus:` line of `.data/client.key`. Verify
without printing the modulus:

```bash
diff <(sed -n 's/^Modulus: //p' .data/client.key) \
     <(sed -n 's/^    modulus: //p' "$HOME/.rsprox/proxy-targets.yaml") && echo MATCH
```

---

## Task 3: Get a revision-242 client through the proxy

**Files:** None — verification only.

- [ ] **Step 1: Start the Elysium server**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew run --console=plain > /tmp/elysium-boot.log 2>&1 &
grep -q "Server ready in" /tmp/elysium-boot.log && echo "server up"
```

- [ ] **Step 2: Start the proxy against the Elysium target**

- [ ] **Step 3: Launch the client and log in**

Expected: the client reaches the login screen for the Elysium realm, not Jagex's.

- [ ] **Step 4: Confirm the wire protocol reached our server**

The server log must show a login handshake. If the client authenticates, `Server ready` is followed by a session
in the server log.

---

## Task 4: Wire the Developer-Tools plugin into the proxied client

**Files:** None — configuration only.

- [ ] **Step 1: Put the plugin where the proxied RuneLite looks for it**

RSProx's own RuneLite home is `~/.rsprox/runelite/`, so the sideload folder is
`~/.rsprox/runelite/sideloaded-plugins/`. The jar currently sits in `~/.rsprox/sideloaded-plugins/`, which is the
wrong depth. Copy it to the right place and keep the build from `main`:

```bash
mkdir -p ~/.rsprox/runelite/sideloaded-plugins
cp ~/Documents/MiniMax/OpenRune-Developer-Tools/build/libs/OpenRune-Developer-Tools.jar \
   ~/.rsprox/runelite/sideloaded-plugins/
```

- [ ] **Step 2: Start the client with `--developer-mode`**

Sideloaded plugins only load in developer mode. The plugin must then be enabled once in the RuneLite sidebar
(the setting persists).

- [ ] **Step 3: Confirm the MCP endpoint answers**

```bash
curl -s -X POST http://127.0.0.1:7780/mcp \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"probe","version":"1"}}}'
```

Expected: a JSON-RPC result naming `openrune-devtools` and its tool count.

---

## Task 5: End-to-end verification over MCP

**Files:** None — verification only.

The foundation spec's Milestone 2 acceptance criteria: *"verified by logging in, spawning an item via `::item`,
and reading back game state over MCP."*

- [ ] **Step 1: `get_status`** — confirms plugin version, tool count, game state, tick, position.

- [ ] **Step 2: Spawn an item** — `type_chat` with `::item <id>` (or the server's own command), then confirm it
  appears via `list_ground_items` / `get_inventory`.

- [ ] **Step 3: Read game state back** — `observe` and `get_skills`, confirming the server is driving the client.

- [ ] **Step 4: Verify the Elysium guide NPC in-game**

This is the check that closes the Task 6 gap: walk to the guide NPC at Lumbridge `0_50_50_33_35`, `interact_npc`
with Talk-to, and assert `get_dialogue` shows *"Welcome to Elysium, <name>."* with the three topics.

---

## Task 6: Document the client setup

**Files:**
- Create: `docs/client.md`

**Interfaces:**
- Consumes: everything Tasks 1–5 established.
- Produces: a guide that takes a new contributor from a fresh clone to a logged-in client, and records the
  macOS loopback-whitelist commands verbatim.

- [ ] **Step 1: Write the guide** — requirements, the whitelist script, the proxy target generator, the launch
  sequence, the `--developer-mode` requirement, the MCP registration, and the troubleshooting table (proxy not
  starting, client on Jagex's login screen, MCP port closed, plugin not loading).

- [ ] **Step 2: Cross-link it** from `docs/development.md`, and add the proxy-target generator to that document's
  "Adding content" section so contributors know a content change may need a cache rebuild.

- [ ] **Step 3: Commit** — `docs: add the Elysium client setup guide`.

---

## Appendix: Facts this plan relies on

| Fact | How it was verified |
|---|---|
| Upstream connects clients through RSProx with a `proxy-targets.yaml`, not by patching the client | `OpenRune-Server/README.md` § *Client Setup* |
| The target needs `revision`, `modulus` and `jav_config_url` | `OpenRune-Server/README.md`; `blurite/rsprox` `docs/examples/proxy-targets.sample.yaml` |
| RSProx's `ProxyTargetConfig.gameServerPort` defaults to `43594` | `blurite/rsprox` `proxy/src/main/kotlin/net/rsprox/proxy/target/ProxyTargetConfig.kt` |
| The modulus is the `Modulus:` line of `.data/client.key`; `game.key` is the private key | `server/install/.../GameNetworkRsaGenerator.kt`; `.data/client.key` content |
| RSProx can start on macOS | `~/.rsprox/logs/all.log` (2026-11-16): `Proxy launched on MAC`, `RSA key loaded from /Users/snail/.rsprox/key.rsa` |
| The previous project used RSProx against an OpenRune server on this machine | `~/.rsprox/binary/OpenRune Server/*.bin` (20+ captures, Oct 2026); `~/.rsprox/credentials/jagex-accounts.properties` |
| macOS needs a loopback-address whitelist; group id `3` is the first custom target | `blurite/rsprox` README § *macOS Support (OSRS)* |
| RSProx's native client patching is Windows/Linux only; its RuneLite path is "All Operating systems" | `blurite/rsprox` README § *Old School RuneScape* → *Patch Tool* |
| RSProx v1.0 ships only `RSProxSetup.exe`, `RSProx.AppImage` and a cross-platform `rsprox-launcher.jar` | `blurite/rsprox` release v1.0 assets |
| The loopback alias for a world in a custom target is `127.<w>>8>.<w&0xFF>.<2+targetId>` | `blurite/rsprox` `LocalHostAddress.kt` + `LocalAddressRanges.kt` |
| The installed RuneLite is 1.13.4, but revision 242 requires 1.13.6 | `~/.runelite/repository2/client-1.13.4.jar`; `MRobertEvers/oldschool-clientc` toolchain notes |
| The Developer-Tools plugin builds clean from `main` with 120 tools and 38 passing tests | `./gradlew build` in `/Users/snail/Documents/MiniMax/OpenRune-Developer-Tools` |
| Upstream's published Developer-Tools release is the stale 54-tool build | `releases/latest` = `v0.1.0-3` (2026-09-12) built from `prod`; `main` = `de754c19` with the 120-tool `McpTools.java` |

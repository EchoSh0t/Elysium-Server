# Elysium Client Connection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Get a real OSRS client connected to the Elysium server at `127.0.0.1:43594` on revision 242, with the OpenRune-Developer-Tools MCP plugin loaded, so that in-game verification of Elysium content is automatable instead of manual.

**Architecture:** The client talks **directly** to the server — no proxy in the path. Three things make that work:

1. **RSA.** The client's login key is two `BigInteger` constants built from hex strings in one obfuscated class (`ay` in revision 241): the exponent `10001` and a 256-hex-char modulus. The class is patched in place with Elysium's modulus from `.data/client.key`; the exponent is already 65537, which is what the server's key generator produces.
2. **Configuration.** The client is launched with `--jav_config <url>`, fetching a private-server `jav_config.ws` that points the game at `127.0.0.1:43594`.
3. **Tooling.** OpenRune-Developer-Tools runs inside the client as an MCP server, which is what makes in-game verification automatable.

This replaces the proxy route (RSProx), which put a protocol-translating hop between client and server, needed a macOS loopback-address whitelist (and therefore `sudo`), and is documented by its own authors as unsupported for custom targets on macOS.

**Tech Stack:** RuneLite 1.13.6 (the build that ships OSRS revision 242), the OSRS client jar with a patched RSA modulus, Python 3 for the patch and the local config server, OpenRune-Developer-Tools 0.2.0 (MCP over HTTP), macOS.

## Global Constraints

- Game revision is **242**. Game port is **43594**. Never change `game.yml` → `revision`.
- The Elysium modulus is the `Modulus:` line of `.data/client.key`. **Never** copy `.data/game.key` (the private key) anywhere.
- The patch script must find the RSA class by scanning for the unique 256-character hex constant, not by hardcoding an obfuscated class name — that name changes every revision.
- The patch is an in-place constant swap of equal length, so the class file needs no structural fixups.
- The `openrune` MCP server is already registered in MCode at `http://127.0.0.1:7780/mcp` (HTTP transport, enabled, no credentials).
- The OpenRune-Developer-Tools plugin is already built from `main` (120 tools; the published `releases/latest` jar is the stale 54-tool build and must not be used).
- A distributable launcher is a **separate project** from the server repo and from the website (foundation spec §9). This plan builds the *development* client; the distributable launcher is Task 6.
- Comments: default to none. Only explain a non-obvious constraint.

---

## Task 1: Produce a patched revision-242 client

**Files:**
- Create: `tools/elysium/client/patch_client_rsa.py` *(done — verified against the installed revision-241 client)*

**Interfaces:**
- Consumes: a client jar, the modulus from `.data/client.key`.
- Produces: a client jar whose login RSA modulus is Elysium's.

- [x] **Step 1: Locate the login RSA in a client jar**

The RSA lives in one obfuscated class. In the revision-241 client it is `ay.class`:

```
an = new BigInteger("10001", 16)          // public exponent
az = new BigInteger("c27552bf…", 16)      // modulus, 256 hex chars
```

Scanning all 726 classes for a 256-character lowercase-hex string constant finds exactly one — `ay.class`. That makes the lookup revision-agnostic.

- [x] **Step 2: Write the patch script**

`tools/elysium/client/patch_client_rsa.py` scans the jar for that constant, asserts there is exactly one match, replaces its 256 bytes, and rewrites the jar.

- [x] **Step 3: Verify the patch against the installed client**

```bash
MODULUS="$(sed -n 's/^Modulus: //p' .data/client.key)"
python3 tools/elysium/client/patch_client_rsa.py \
  ~/.runelite/repository2/injected-client-1.13.4.jar "$MODULUS" -o /tmp/patched-client.jar
unzip -t /tmp/patched-client.jar
```

Result: the jar passes `unzip -t`, and the patched class decompiles to
`az = new BigInteger("cc50b920d87c5760…", 16)` — Elysium's modulus — with the exponent untouched.

- [ ] **Step 4: Obtain a revision-242 client jar**

The installed RuneLite is 1.13.4, which ships an older revision. Revision 242 needs RuneLite **1.13.6**. Fetch that build's `injected-client` jar and point the patch script at it.

- [ ] **Step 5: Patch the revision-242 client**

The script must report exactly one match — if it reports zero or more, the revision changed the layout and the lookup needs revisiting.

---

## Task 2: Serve the private-server configuration

**Files:**
- Create: `tools/elysium/client/serve-config.py`
- Create: `tools/elysium/client/jav_config.ws`

**Interfaces:**
- Consumes: the revision, the game port, the modulus, and the world list.
- Produces: an HTTP endpoint serving `jav_config.ws` (and a world list) on `127.0.0.1`.

- [ ] **Step 1: Determine the exact configuration surface**

Compare Jagex's live `jav_config.ws` with a private server's and change only what has to change:

| Field | Live | Private server | Elysium |
|---|---|---|---|
| `param=9` | Jagex's 512-bit key, base64 | a different value | Elysium's modulus |
| `param=25` | `243` | `242` | `242` |
| `param=17` | `slr.ws?order=LPWM` | a `world_list.ws` URL | our local world list |
| `download` | `331498` | `331499` | the revision-242 cache id |
| `codebase` | `http://oldschool209.runescape.com/` | `http://127.0.0.1/` | where the gamepack comes from |
| `initial_jar` | `gamepack_809770.jar` | `gamepack_7595717.jar` | the gamepack to fetch |

> **Open question, resolved in Task 2:** the client holds a 1024-bit login key in the jar (patched in Task 1) while `param=9` carries a 512-bit value. Which one the login block is actually encrypted with is not yet settled. The safe move is to change **both**: the jar constant (Task 1) and `param=9` in our jav_config. The encoding for `param=9` needs to be determined — a live server's value is base64 of 64 bytes, while a private server's value is 54 characters that are not valid base64, so it is a different encoding of the key.

- [ ] **Step 2: Decide where the gamepack comes from**

The client downloads `initial_jar` from `codebase`. Two options:

- **(a) Keep Jagex's codebase.** Point `codebase` at Jagex's real gamepack host so the client downloads the genuine revision-242 gamepack. The gamepack is identical for live and a private server — only the address and the key differ.
- **(b) Serve our own.** Point `codebase` at the server's own cache via the JS5 tooling (`dev.or2:filesystem` / OpenRune-FileStore's `js5server`).

Start with (a); it removes a moving part. Fall back to (b) only if the client will not accept Jagex's gamepack.

- [ ] **Step 3: Write the config server**

A small HTTP server on `127.0.0.1` serving `jav_config.ws` and the world list. It must not bind anything but loopback.

- [ ] **Step 4: Verify the config is fetchable**

```bash
curl -s http://127.0.0.1:<port>/jav_config.ws | grep -E "^param=9|^param=25|^initial_jar"
```

---

## Task 3: Launch the client against the server

**Files:** None — verification only.

- [ ] **Step 1: Start the Elysium server**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew run --console=plain > /tmp/elysium-boot.log 2>&1 &
grep -q "Server ready in" /tmp/elysium-boot.log && echo "server up"
```

- [ ] **Step 2: Launch the patched client**

RuneLite's launcher passes `--jav_config` straight through to the client, and OpenRune's launcher fork accepts `runelite-jav://host:port/jav_config.ws` and rewrites it to `--jav_config http://host:port/jav_config.ws`.

- [ ] **Step 3: Confirm the handshake reached our server**

The server log must show a session. A failed handshake surfaces there, not in the client.

---

## Task 4: Wire the Developer-Tools plugin into the client

**Files:** None — configuration only.

- [ ] **Step 1: Put the plugin in the client's sideload folder**

```bash
mkdir -p ~/.runelite/sideloaded-plugins
cp ~/Documents/MiniMax/OpenRune-Developer-Tools/build/libs/OpenRune-Developer-Tools.jar \
   ~/.runelite/sideloaded-plugins/
```

- [ ] **Step 2: Start the client with `--developer-mode`**

Sideloaded plugins only load in developer mode. The plugin must then be enabled once in the RuneLite sidebar (the setting persists).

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

The foundation spec's Milestone 2 acceptance criteria: *"verified by logging in, spawning an item via `::item`, and reading back game state over MCP."*

- [ ] **Step 1: `get_status`** — confirms plugin version, tool count, game state, tick, position.

- [ ] **Step 2: Spawn an item** — `type_chat` with `::item <id>`, then confirm it appears via `list_ground_items` / `get_inventory`.

- [ ] **Step 3: Read game state back** — `observe` and `get_skills`, confirming the server is driving the client.

- [ ] **Step 4: Verify the Elysium guide NPC in-game**

This is the check that closes the Task 6 gap from the foundation milestone: walk to the guide NPC at Lumbridge `0_50_50_33_35`, `interact_npc` with Talk-to, and assert `get_dialogue` shows *"Welcome to Elysium, <name>."* with the three topics.

---

## Task 6: Build the distributable launcher

**Files:**
- New repository: `EchoSh0t/Elysium-Client`

**Interfaces:**
- Consumes: the patch script's logic, the jav_config generation, and a RuneLite launcher.
- Produces: an installable client that connects to a public Elysium server.

- [ ] **Step 1: Decide the repository shape**

The launcher is its own project (foundation spec §9: *"The launcher is a separate project from the website"*). It must not live in the server repo — `git diff upstream/main` has to stay legible.

- [ ] **Step 2: Base it on OpenRune's launcher fork**

`OpenRune/Launcher` is a RuneLite-launcher fork that already ships `build-osx-aarch64.sh` and accepts `runelite-jav://host:port/jav_config.ws`. Forking it gives the macOS build for free.

- [ ] **Step 3: Add the patch step to the build**

The launcher applies the RSA patch to the client jar it downloads, using the same scan-for-the-constant approach, and serves the generated jav_config.

- [ ] **Step 4: Defer the signing and distribution work**

Not needed for development. Relevant only when Elysium ships a public client.

---

## Task 7: Document the client setup

**Files:**
- Create: `docs/client.md`

- [ ] **Step 1: Write the guide** — requirements, the patch step, the config server, the launch sequence, the `--developer-mode` requirement, the MCP registration, and a troubleshooting table (client on Jagex's login screen, handshake failure, MCP port closed, plugin not loading).

- [ ] **Step 2: Cross-link it** from `docs/development.md`.

---

## Fallback: the RSProx route

If the direct connection stalls, the proxy route is documented and its scripts are already in the repo:

- `tools/elysium/client/write-proxy-target.sh` — generates `~/.rsprox/proxy-targets.yaml`
- `tools/elysium/client/whitelist-loopback.sh` — adds the macOS loopback aliases RSProx needs

RSProx puts a protocol-translating hop between client and server, needs `sudo` for the loopback whitelist, and its own README says custom targets work on Windows and Linux but not macOS. It is a fallback, not the plan.

---

## Appendix: Facts this plan relies on

| Fact | How it was verified |
|---|---|
| The client's login RSA is a hex constant pair in one obfuscated class | `javap -c ay` on the installed revision-241 client: `an = BigInteger("10001",16)`, `az = BigInteger("c27552bf…",16)` |
| Exactly one class in the client contains a 256-character hex constant | Scanned all 726 extracted classes; one match |
| The public exponent is already 65537, matching the server's generator | `ay.an` is `"10001"`; `GameNetworkRsaGenerator` uses `KeyPairGenerator` defaults |
| The modulus is the `Modulus:` line of `.data/client.key`; `game.key` is the private key | `server/install/.../GameNetworkRsaGenerator.kt`; `.data/client.key` content |
| Patching the constant in place leaves the jar valid | `unzip -t` on the patched jar; the patched class decompiles correctly |
| The launcher accepts `--jav_config <url>` | `OpenRune/Launcher` `Launcher.java`: `runelite-jav://…` → `--jav_config http://…` |
| RuneLite passes the jav_config URL to the client | `runelite/runelite` `ClientLoader.downloadConfig()` reads `javConfigUrl` and fetches the config |
| A private server's jav_config differs from live in a small, known set of fields | `diff` of Jagex's live `jav_config.ws` against `client.blurite.io/jav_local_242.ws` |
| The installed RuneLite is 1.13.4, but revision 242 requires 1.13.6 | `~/.runelite/repository2/client-1.13.4.jar`; `MRobertEvers/oldschool-clientc` toolchain notes |
| The Developer-Tools plugin builds clean from `main` with 120 tools and 38 passing tests | `./gradlew build` in `/Users/snail/Documents/MiniMax/OpenRune-Developer-Tools` |
| Upstream's published Developer-Tools release is the stale 54-tool build | `releases/latest` = `v0.1.0-3` (2026-09-12) built from `prod`; `main` = `de754c19` with the 120-tool `McpTools.java` |

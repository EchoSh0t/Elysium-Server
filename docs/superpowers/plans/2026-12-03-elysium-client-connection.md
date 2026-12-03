# Elysium Client Connection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Get a real OSRS client connected to the Elysium server at `127.0.0.1:43594` on revision 242, with the OpenRune-Developer-Tools MCP plugin loaded, so that in-game verification of Elysium content is automatable instead of manual.

**Architecture:** The client talks **directly** to the server — no proxy in the path. Three things make that work:

1. **RSA.** The client's login key is two `BigInteger` constants built from hex strings in one obfuscated class (`ar` in revision 242, `ay` in revision 241): the exponent `10001` and a 256-hex-char modulus. Both fields are `static final` and are assigned only in that class's static initializer, so the key cannot be supplied at runtime — it has to be patched in place with Elysium's modulus from `.data/client.key`. The exponent is already 65537, which is what the server's key generator produces.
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
- Create: `tools/elysium/client/fetch-client.sh` *(done — fetches and patches a RuneLite build in one step)*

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

- [x] **Step 4: Obtain a revision-242 client jar**

RuneLite publishes no GitHub releases. Its maven repo carries two artifacts per build, and the OSRS game classes live in the second one:

```
https://repo.runelite.net/net/runelite/client/1.13.6/client-1.13.6.jar
https://repo.runelite.net/net/runelite/injected-client/1.13.6/injected-client-1.13.6.jar
```

`client-1.13.6.jar` is RuneLite's own fat jar (1723 classes, all under `net/runelite`) and carries no obfuscated game classes, so it has no RSA to patch. `injected-client-1.13.6.jar` (4,346,521 bytes, 767 entries) holds the obfuscated game classes — 740 at the jar root — and is the jar the patch applies to.

`tools/elysium/client/fetch-client.sh` does the whole step: download, `unzip -t`, patch.

- [x] **Step 5: Patch the revision-242 client**

```bash
./tools/elysium/client/fetch-client.sh
```

Result: the patcher reports exactly one 256-char hex constant, in `ar.class` (revision 241 used `ay.class` — the class name moves with every revision, which is why the lookup is by content). Only `ar.class` differs between the input and output jars, the entry count is unchanged, and `unzip -t` passes.

- [x] **Step 6: Verify the jar is revision 242**

`client.getRevision()` returns `jg.ai * 505332543`, and `jg.ai` is written as `arg3 * 849521855` by `ud.ym(Lud;IIIII)V`. Since `849521855 * 505332543 ≡ 1 (mod 2^32)`, the value pushed as that third argument is the revision. All three call sites push `sipush 242`.

---

## Task 2: Serve the private-server configuration

**Files:**
- Create: `tools/elysium/client/serve-config.py`
- Create: `tools/elysium/client/jav_config.ws`

**Interfaces:**
- Consumes: the revision, the game port, the modulus, and the world list.
- Produces: an HTTP endpoint serving `jav_config.ws` (and a world list) on `127.0.0.1`.

- [ ] **Step 1: Determine the exact configuration surface**

What revision 242 actually reads from the config, established by disassembling the patched client and RuneLite's `ClientConfigLoader`:

| Field | Live | Private server | Elysium |
|---|---|---|---|
| `codebase` | `http://oldschool209.runescape.com/` | `http://127.0.0.1/` | `http://127.0.0.1/` — the game takes the **host** from here and always dials port **43594**, which is hardcoded in the client |
| `initial_jar` | `gamepack_809770.jar` | `gamepack_7595717.jar` | the revision-242 gamepack |
| `initial_class` | `client.class` | `client.class` | `client.class` |
| `param=25` | `243` | `242` | `242` |
| `download` | `331498` | `331499` | the revision-242 cache id |
| `param=17` | `slr.ws?order=LPWM` | a `world_list.ws` URL | our local world list |
| `param=9` | Jagex's services key | a different value | **omit** — revision 242 never reads it |
| `runelite.worldparam` | absent | present | the world param name, for RuneLite's fallback path |

> **Resolved: the login key is the jar constant, not `param=9`.** In revision 242 the key lives in class `ar`: `ar.ax = new BigInteger("10001", 16)` and `ar.ao = new BigInteger("<256 hex chars>", 16)`. Both are `static final` and are written only in that class's static initializer, from string literals — no other class writes them. All four RSA call sites in `client` (`aes`, `hl`, `aez`, `aen`) read those two fields directly.
>
> No applet parameter can reach them. The game calls `ClientConfiguration.getParameter` from exactly one method, `client.mf(String)`, and nothing in the game calls it; `getCodeBase` and `onError` are the only other configuration calls. `param=NN=VALUE` lines are parsed into applet properties by RuneLite's `ClientConfigLoader`, but revision 242 reads none of them, so `param=9` is inert legacy that private-server configs happen to carry.
>
> The codebase host is checked before the client connects. `ud.ajx()` accepts `jagex.com`, `*.jagex.com`, `runescape.com`, `*.runescape.com`, `127.0.0.1`, `192.168.1.*` and any numeric IPv4 literal; anything else fails with `invalidhost`. `127.0.0.1` is therefore allowed outright. `ud.ahv(int)` is the Jagex-services guard and throws `IllegalStateException` for a loopback host when the caller passes a high service id — it only matters if the client tries to reach Jagex's account services, which a private-server login does not.

- [ ] **Step 2: Decide where the gamepack comes from**

`codebase` does double duty: the client takes the **game host** from its host and downloads the gamepack from the same URL. Jagex's codebase is therefore not an option — pointing `codebase` at Jagex points the game at Jagex's live server on port 43594.

The gamepack has to be served from our own loopback origin, and that origin must be the one `codebase` names. Open question: which component serves the JS5 gamepack files — the packed `main_file_cache.idx5`/`main_file_cache.dat2` that `:or-cache:buildCache` produces — and on which port. Neither `dev.or2:filesystem` nor `dev.or2:filestore` ships an HTTP server.

- [ ] **Step 3: Configure the server's own client config**

No new config server is needed. The embedded OpenRune-Central already serves the client-facing endpoints:

| Route | Purpose |
|---|---|
| `/jav_config.ws` | the client config |
| `/worldslist.ws` | the world list |
| `/worlds.js` | the same world list as JSON |
| `/health` | health check |

They come from `CentralHttpRoutes`, and the body is built by `JavConfigCache` from `JavConfigSettings` — `revision`, `configProps`, `remoteUrlTemplate`, `refreshMinutes`, `httpTimeoutSeconds` — in the central config's `javConfig` section. Point `configProps` at the Elysium revision, host and gamepack, and make sure `codebase` names the origin that serves the gamepack.

The HTTP port must stay on loopback.

- [ ] **Step 4: Verify the config is fetchable**

```bash
curl -s http://127.0.0.1:8080/jav_config.ws | grep -E "^param=25|^initial_jar|^codebase"
curl -s http://127.0.0.1:8080/worldslist.ws | head -c 64 | xxd | head -2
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
| The client's login RSA is a hex constant pair in one obfuscated class | `javap -c ay` on the installed revision-241 client: `an = BigInteger("10001",16)`, `az = BigInteger("c27552bf…",16)`; revision 242 is the same shape in `ar` |
| Exactly one class in the client contains a 256-character hex constant | Scanned all 726 extracted classes (revision 241) and all 767 entries (revision 242); one match each |
| The public exponent is already 65537, matching the server's generator | `ay.an` is `"10001"`; `GameNetworkRsaGenerator` uses `KeyPairGenerator` defaults |
| The modulus is the `Modulus:` line of `.data/client.key`; `game.key` is the private key | `server/install/.../GameNetworkRsaGenerator.kt`; `.data/client.key` content |
| Patching the constant in place leaves the jar valid | `unzip -t` on the patched jar; the patched class decompiles correctly; only `ar.class` differs between input and output |
| RuneLite publishes the client on its maven repo, not as a GitHub release | `repo.runelite.net/net/runelite/client/1.13.6/client-1.13.6.jar` and `…/net/runelite/injected-client/1.13.6/injected-client-1.13.6.jar`; `gh api repos/runelite/runelite/releases` returns an empty list |
| The OSRS game classes are in `injected-client`, not in `client` | `client-1.13.6.jar` holds 1723 classes, all under `net/runelite`; `injected-client-1.13.6.jar` holds the 740 obfuscated game classes at the jar root |
| RuneLite 1.13.6 ships revision 242 | `client.getRevision()` = `jg.ai * 505332543`; `jg.ai` = `arg3 * 849521855`; all three `ud.ym(Lud;IIIII)V` call sites push `sipush 242`, and `849521855 * 505332543 ≡ 1 (mod 2^32)` |
| The login key is the jar constant, not jav_config `param=9` | `ar.ax`/`ar.ao` are `static final`, written only in `ar`'s static initializer; all four RSA sites in `client` read them; the only `getParameter` call site in the jar is `client.mf(String)`, which has no callers |
| The game always dials port 43594 and takes the host from `codebase` | `ldc 43594` at six sites in the revision-242 game code; `client.init()` does `xd.if = tt().getHost()` where `tt()` returns `ClientConfiguration.getCodeBase()` |
| `127.0.0.1` passes the client's host policy | `ud.ajx()` accepts `jagex.com`, `*.jagex.com`, `runescape.com`, `*.runescape.com`, `127.0.0.1`, `192.168.1.*` and any numeric IPv4 literal; everything else fails with `invalidhost` |
| The codebase host is also the game host, so Jagex's codebase cannot be used | `client.init()` does `xd.if = tt().getHost()`, and `tt()` returns `ClientConfiguration.getCodeBase()`; the gamepack is fetched from the same URL |
| The server already serves the client config and world list | OpenRune-Central `CentralHttpRoutes` exposes `/jav_config.ws`, `/worldslist.ws`, `/worlds.js` and `/health`; `JavConfigCache` builds the body from `JavConfigSettings` (`revision`, `configProps`, `remoteUrlTemplate`, `refreshMinutes`, `httpTimeoutSeconds`) |
| `param=NN=VALUE` lines become applet properties | RuneLite `ClientConfigLoader.fetch`: `param` lines are split at the second `=` and put into `RSConfig.getAppletProperties()` |
| The launcher accepts `--jav_config <url>` | `OpenRune/Launcher` `Launcher.java`: `runelite-jav://…` → `--jav_config http://…` |
| RuneLite passes the jav_config URL to the client | `runelite/runelite` `ClientLoader.downloadConfig()` reads `javConfigUrl` and fetches the config |
| A private server's jav_config differs from live in a small, known set of fields | `diff` of Jagex's live `jav_config.ws` against `client.blurite.io/jav_local_242.ws` |
| The installed RuneLite is 1.13.4, but revision 242 requires 1.13.6 | `~/.runelite/repository2/client-1.13.4.jar`; `MRobertEvers/oldschool-clientc` toolchain notes |
| The Developer-Tools plugin builds clean from `main` with 120 tools and 38 passing tests | `./gradlew build` in `/Users/snail/Documents/MiniMax/OpenRune-Developer-Tools` |
| Upstream's published Developer-Tools release is the stale 54-tool build | `releases/latest` = `v0.1.0-3` (2026-09-12) built from `prod`; `main` = `de754c19` with the 120-tool `McpTools.java` |

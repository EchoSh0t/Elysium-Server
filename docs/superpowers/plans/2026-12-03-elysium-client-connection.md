# Elysium Client Connection Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Get a real OSRS client connected to the Elysium server at `127.0.0.1:43594` on revision 242, with the OpenRune-Developer-Tools MCP plugin loaded, so that in-game verification of Elysium content is automatable instead of manual.

**Architecture:** The client talks **directly** to the server — no proxy in the path. Three things make that work:

1. **RSA.** The client's login key is two `BigInteger` constants built from hex strings in one obfuscated class (`ar` in revision 242, `ay` in revision 241): the exponent `10001` and a 256-hex-char modulus. Both fields are `static final` and are assigned only in that class's static initializer, so the key cannot be supplied at runtime — it has to be patched in place with Elysium's modulus from `.data/client.key`. The exponent is already 65537, which is what the server's key generator produces.
2. **Configuration.** The client is launched with `--jav_config <url>`, fetching a private-server `jav_config.ws` that points the game at `127.0.0.1:43594`.
3. **Tooling.** OpenRune-Developer-Tools runs inside the client as an MCP server, which is what makes in-game verification automatable.

This replaces the proxy route (RSProx), which put a protocol-translating hop between client and server, needed a macOS loopback-address whitelist (and therefore `sudo`), and is documented by its own authors as unsupported for custom targets on macOS.

**Tech Stack:** RuneLite 1.13.6 (the build that ships OSRS revision 242), the OSRS client jar with a patched RSA modulus, Python 3 for the patch, OpenRune-Developer-Tools 0.2.0 (MCP over HTTP), macOS.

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
- Modify: `api/server-config/src/main/kotlin/org/rsmod/api/server/config/ServerConfig.kt` *(done)*
- Modify: `api/net/src/main/kotlin/org/rsmod/api/net/central/embed/CentralEmbeddedLifecycle.kt` *(done)*
- Modify: `game.example.yml`, `game.yml` *(done)*

**Interfaces:**
- Consumes: the revision, the game host, the world-list URL.
- Produces: `/jav_config.ws`, `/worldslist.ws` and `/worlds.js` served by the embedded central on `http://8080`.

- [x] **Step 1: Determine the exact configuration surface**

The central already serves the client-facing endpoints — no separate config server is needed:

| Route | Purpose |
|---|---|
| `/jav_config.ws` | the client config |
| `/worldslist.ws` | the world list (binary) |
| `/worlds.js` | the same world list as JSON |
| `/health` | health check |

The body is built by `JavConfigCache` from `JavConfigSettings` — `revision`, `configProps`, `remoteUrlTemplate`, `refreshMinutes`, `httpTimeoutSeconds` — which upstream reads from the central config's `javConfig` section. Upstream had no way to set it, so `OpenRuneCentralGameConfig` gained a `jav-config` block (`JavConfigYaml`) and `CentralEmbeddedLifecycle` now passes the five values into `centralRuntimeConfigFromJdbc`.

`JavConfigCache.fetchAndMerge()` fetches `String.format(remoteUrlTemplate, revision)` and then overlays `configProps` onto it. An override key is the line key up to the first `=`, so `param`/`msg` lines are indexed: **`param=25`**, not `param`.

- [x] **Step 2: Point the jav_config at Elysium**

`game.yml` / `game.example.yml`:

```yaml
central:
  jav-config:
    revision: 242
    remote-url-template: "https://client.blurite.io/jav_local_%d.ws"
    props:
      title: "Elysium"
      codebase: "http://127.0.0.1:8080/"
      cachedir: "elysium"
      "param=12": "255"
      "param=17": "http://127.0.0.1:8080/worldslist.ws"
      "param=25": "242"
      "param=30": "true"
```

The remote template is Blurite's revision-242 private-server config — upstream's default mechanism, and a third-party dependency worth recording.

- [x] **Step 3: Record what revision 242 actually reads**

`client.init()` loops `i` 0..31, calls `mf(Integer.toString(i))` (= `ClientConfiguration.getParameter`) and stores each result in a field. The `tableswitch` in `client.init()` maps them:

| param | field | meaning |
|---|---|---|
| 3 | `ck.ax` | region/language string (compared with `equalsIgnoreCase`) |
| 5, 7, 10, 14, 15, 21 | `gg`, `gd`, `cx`, `if.gn`, … | ints |
| 9 | `ew.gv` | the Jagex **site key** |
| 11 | `gx.ig` | Jagex services host (`https://auth.jagex.com/`) |
| 12 | int | world id |
| 17 | `uw.gq` | world-list URL |
| 22 | `fs.ic` | auth host (`https://auth.runescape.com/`) |
| 25 | — | revision |
| 30 | `client.gx.Z` | **login stage selector** (boolean) |
| 31 | `px` | display-name URL |

13, 16, 18, 19, 20, 23, 24, 26, 27, 28 and 29 fall through to the switch default and are ignored.

> **Corrected: `param=9` *is* read.** It is the Jagex site key — it is written into the login packet as `LoginBlock.siteSettings` (the OpenRune server ignores it) and appended as `/p=<value>` to Jagex service URLs. It is *not* the login encryption key: that remains the jar constant in `ar` (`ar.ax`/`ar.ao`), which is `static final` and written only by `ar`'s static initializer.

> **`param=30` selects the login stage.** `client.gx.Z` is `Boolean.parseBoolean(param 30)`. When it is **false** the client routes to the "You now need to play via the Jagex Launcher" migration screen; when it is **true** it offers the legacy username/password form (with a "Login" button next to "Download Launcher"). Blurite's template ships `param=30=true`; overriding it to `false` breaks login.

- [x] **Step 4: Decide where the gamepack comes from**

**The codebase is only the game host — Elysium does not serve the JS5 gamepack.**

`client.init()` does `xd.if = getCodeBase().getHost()` and the game always dials port **43594** (six `ldc 43594` sites), so `codebase=http://127.0.0.1:8080/` sends the game socket to `127.0.0.1:43594`. Verified with an HTTP CONNECT proxy: the only outbound request the client made was `CONNECT static.runelite.net:443` — RuneLite's own CDN — and the client wrote a complete ~262 MB `main_file_cache.dat2` plus `main_file_cache.idx*` into `~/.runelite/jagexcache/oldschool/LIVE/`.

The server's job is the jav_config, the world list and the game protocol.

- [x] **Step 5: Verify the config is fetchable**

```bash
curl -s http://127.0.0.1:8080/jav_config.ws | grep -E '^(title|codebase|cachedir)=|^param=(12|17|25|30)='
curl -s http://127.0.0.1:8080/worlds.js
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8080/worldslist.ws
```

Result: `title=Elysium`, `codebase=http://127.0.0.1:8080/`, `cachedir=elysium`, `param=12=255`, `param=17=http://127.0.0.1:8080/worldslist.ws`, `param=25=242`, `param=30=true`; `/worldslist.ws` returns 34 bytes (id 255, `127.0.0.1`, `OpenRune`); `/worlds.js` returns the world as JSON.

---

## Task 3: Launch the client against the server

**Files:**
- Create: `tools/elysium/client/launch-client.sh` *(done)*

- [x] **Step 1: Start the Elysium server**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew run --console=plain > /tmp/elysium-boot.log 2>&1 &
grep -q "Server ready in" /tmp/elysium-boot.log && echo "server up"
```

- [x] **Step 2: Work around RuneLite's jav_config host policy**

The released RuneLite 1.13.6 `ClientLoader.downloadConfig` throws
`IllegalArgumentException: invalid jav_config host: 127.0.0.1` unless the host ends with `.jagex.com` or `.runescape.com`.

The JDK's own hosts file aliases a Jagex name to loopback, so no root and no `/etc/hosts` edit is needed:

```
-Djdk.net.hosts.file=~/.runelite/elysium/hosts
```

The file replaces `/etc/hosts` for the JVM, so RuneLite's own API hosts have to be resolved and pinned in it as well (`api.runelite.net`, `static.runelite.net`).

> Note: `curl` and the system resolver do not see this alias — use `http://127.0.0.1:8080/` for shell checks.

- [x] **Step 3: Enable developer mode — and enable assertions**

`--developer-mode` turns on RuneLite's built-in developer tools, but RuneLite's `main()` checks for JVM assertions and, when they are off, pops

> `Developers should enable assertions; Add `-ea` to your JVM arguments`

and returns **before** the client starts. The launch script must pass `-ea`.

- [x] **Step 4: Put the full API jar on the classpath**

`runelite-api` publishes a `runtime` classifier that strips `net.runelite.api.gameval` (the `runtime` jar has 244 classes; the full jar has 2369 and is a byte-identical superset for the 244 it shares). The built-in developer tools read `net.runelite.api.gameval.VarbitID`, so with the runtime jar the client logs:

```
PluginInstantiationException: NoClassDefFoundError: net/runelite/api/gameval/VarbitID
```

and the Var/Script/Widget inspectors never open. `fetch-client.sh` therefore fetches the **full** `runelite-api-1.13.6.jar`.

- [x] **Step 5: Confirm the handshake reached our server**

The client fetched Elysium's jav_config, opened `127.0.0.1:<ephemeral> → 127.0.0.1:43594`, and the title screen showed **World 255** — an id that only exists in Elysium's own world list.

- [x] **Step 6: Log in**

With `param=30=true` the client offers the legacy login form. `Existing User` → `Login` → username/password → the client encrypts the login block with Elysium's (patched) modulus and the server accepts it:

```json
{"gameState":"LOGGED_IN","tick":11,"fps":60,"loggedIn":true,"worldX":3221,"worldY":3218,"plane":0,"regionId":12850}
```

The spawn point is `CoordGrid(0_50_50_21_18)` = world (3221, 3218).

---

## Task 4: Wire the Developer-Tools plugin into the client

**Files:** None — configuration only.

- [x] **Step 1: Put the plugin in the client's sideload folder**

```bash
mkdir -p ~/.runelite/sideloaded-plugins
cp ~/Documents/MiniMax/OpenRune-Developer-Tools/build/libs/OpenRune-Developer-Tools.jar \
   ~/.runelite/sideloaded-plugins/
```

The client logs `Side-loading plugin …/OpenRune-Developer-Tools.jar`.

- [x] **Step 2: Enable the plugin**

Sideloaded plugins are only loaded in developer mode, and this one declares `enabledByDefault = false`, so it stays disabled until it is switched on.

RuneLite persists plugin enablement in the profile properties file under `runelite.<configName>.toLowerCase()`, where the name is the plugin's `@Plugin(configName)` or, when that is empty, the **simple class name** lowercased. For `com.openrune.devtools.OpenRuneDevToolsPlugin` that is:

```
~/.runelite/profiles2/<profile>-<id>.properties
runelite.openrunedevtoolsplugin=true
```

Equivalently, tick the plugin in the RuneLite sidebar once. The setting persists — after the first successful start the key is written back by RuneLite itself.

- [x] **Step 3: Confirm the MCP endpoint answers**

```bash
curl -s -X POST http://127.0.0.1:7780/mcp \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"probe","version":"1"}}}'
```

Result: `serverInfo` = `openrune-devtools` `0.2.0-local`, and `tools/list` returns **120 tools**.

---

## Task 5: End-to-end verification over MCP

**Files:** None — verification only.

The foundation spec's Milestone 2 acceptance criteria: *"verified by logging in, spawning an item via `::item`, and reading back game state over MCP."*

- [x] **Step 1: `get_status`** — `{"gameState":"LOGGED_IN","loggedIn":true,"toolCount":120}`.

- [x] **Step 2: Spawn an item** — `type_chat` with `::item 4151` → the server replies `Spawned inv obj `Abyssal whip` x 1` and `get_inventory {"inventoryId":93}` shows both whips in slots 0 and 1.

- [x] **Step 3: Read game state back** — `observe` returns vitals, the combat state, nearby NPCs, objects and ground items; `get_skills` returns the skill table (Hitpoints 10, total level 33).

- [x] **Step 4: Verify the Elysium guide NPC in-game**

The guide is `npc.clerk` spawned at `0_50_50_33_35` = world (3233, 3235). `walk_to` → `interact_npc {"option":"Talk-to"}` gives:

```
{"type":"npc","speaker":"Clerk","text":"Welcome to Elysium, elysiumtest.","canContinue":true}
```

`continue_dialogue` offers the three topics — *"How do I earn gold?"*, *"Where do I start?"*, *"I'm off."* — and option 1 answers *"Hunt what you can and sell it. Fletching and fishing both pay well to start."* Option 3 dismisses the player.

---

## Task 6: Build the distributable launcher

**Files:**
- New repository: `EchoSh0t/Elysium-Client`

**Interfaces:**
- Consumes: the patch script's logic, the jav_config generation, and a RuneLite launcher.
- Produces: an installable client that connects to a public Elysium server.

- [x] **Step 1: Decide the repository shape**

The launcher is its own project (foundation spec §9: *"The launcher is a separate project from the website"*). It must not live in the server repo — `git diff upstream/main` has to stay legible.

- [x] **Step 2: Base it on OpenRune's launcher fork**

`OpenRune/Launcher` is a RuneLite-launcher fork that already ships `build-osx-aarch64.sh` and accepts `runelite-jav://host:port/jav_config.ws`. Forking it gives the macOS build for free.

- [x] **Step 3: Add the patch step to the build**

The launcher applies the RSA patch to the client jar it downloads, using the same scan-for-the-constant approach, and serves the generated jav_config.

Two host policies have to go as well, or a server on its own domain never starts: the game's codebase host guard (`ud.ahv(int)`, reached from `client.init()`, `client.aco()` and `client.acn()`) and RuneLite's jav_config host policy (`ClientLoader.downloadConfig()`). The launcher finds the game guard by the `invalidhost` constant rather than by name, and neutralises each call by replacing it with a sequence of the same stack effect that always yields "the host is allowed".

The launcher's own reasoning is in `EchoSh0t/Elysium-Client`'s `docs/design.md`.

- [x] **Step 4: Package and distribute**

The launcher is packaged with packr for macOS, Windows and Linux, and GitHub Actions builds all three. The macOS app was built and run locally; the Windows and Linux builds are produced by the CI runners.

Signing and notarisation are still to do — the macOS build is unsigned and the Windows installer is unsigned.

---

## Task 7: Document the client setup

**Files:**
- Create: `docs/client.md`

- [ ] **Step 1: Write the guide** — requirements, the patch step, the launch sequence, the `-ea` requirement, the full API jar, the jav_config parameter table (`param=30` in particular), the host-policy workaround, the plugin enablement key, the MCP registration, and a troubleshooting table (client on Jagex's login screen, "play via the Jagex Launcher" screen, handshake failure, MCP port closed, plugin not loading).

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
| The login key is the jar constant, not jav_config `param=9` | `ar.ax`/`ar.ao` are `static final`, written only in `ar`'s static initializer; all four RSA sites in `client` read them |
| `param=9` is read, but it is the Jagex site key | `client.init()`'s `tableswitch` maps 9 → `ew.gv`; the value is written into `LoginBlock.siteSettings` and appended to Jagex service URLs |
| The game always dials port 43594 and takes the host from `codebase` | `ldc 43594` at six sites in the revision-242 game code; `client.init()` does `xd.if = getCodeBase().getHost()` |
| `127.0.0.1` passes the client's host policy | `ud.ajx()` accepts `jagex.com`, `*.jagex.com`, `runescape.com`, `*.runescape.com`, `127.0.0.1`, `192.168.1.*` and any numeric IPv4 literal; everything else fails with `invalidhost` |
| The gamepack comes from RuneLite's CDN, not from the codebase | HTTP CONNECT proxy log shows only `CONNECT static.runelite.net:443`; the client wrote a complete 262 MB `main_file_cache.dat2` into `~/.runelite/jagexcache/oldschool/LIVE/` |
| RuneLite refuses a non-Jagex jav_config host | `ClientLoader.downloadConfig` throws `IllegalArgumentException: invalid jav_config host: 127.0.0.1` unless the host ends in `.jagex.com` / `.runescape.com`; bypassed with `-Djdk.net.hosts.file` |
| `--developer-mode` requires assertions | `RuneLite.main` pops `FatalErrorDialog("Developers should enable assertions; Add `-ea` to your JVM arguments")` and returns before startup when assertions are off |
| The built-in developer tools need the non-runtime API jar | `runelite-api-1.13.6-runtime.jar` has 244 classes and an empty `net/runelite/api/gameval/`; the full jar has 2369, and all 244 shared classes are byte-identical. Without the gameval classes `VarInspector.<clinit>` throws `NoClassDefFoundError` |
| Plugin enablement lives in the profile properties file | `PluginManager.setPluginEnabled` calls `ConfigManager.setConfiguration("runelite", <configName or simple class name>.toLowerCase(), "true"/"false")` |
| `param=30` selects the login stage | `client.init()` case 30 → `Boolean.parseBoolean` → `client.gx.Z`; `ak.java` routes `false` to the launcher-migration screen and `true` to the username/password form |
| The server already serves the client config and world list | OpenRune-Central `CentralHttpRoutes` exposes `/jav_config.ws`, `/worldslist.ws`, `/worlds.js` and `/health`; `JavConfigCache` merges the remote template with `configProps` |
| The launcher accepts `--jav_config <url>` | `OpenRune/Launcher` `Launcher.java`: `runelite-jav://…` → `--jav_config http://…` |
| The Developer-Tools plugin builds clean from `main` with 120 tools | `./gradlew build` in `/Users/snail/Documents/MiniMax/OpenRune-Developer-Tools`; the running MCP server reports `toolCount: 120` |
| Upstream's published Developer-Tools release is the stale 54-tool build | `releases/latest` = `v0.1.0-3` (2026-09-12) built from `prod`; `main` = `de754c19` with the 120-tool `McpTools.java` |

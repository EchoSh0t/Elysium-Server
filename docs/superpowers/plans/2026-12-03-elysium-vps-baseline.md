# Elysium VPS Baseline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stand up a publicly reachable Elysium server on a VPS — game server, database, TLS, firewall, backups and monitoring — that a player on a second machine can reach with the existing launcher.

**Architecture:** The server runs on the box as a systemd unit, built by CI and delivered by rsync so the small VPS never compiles the cache. PostgreSQL 16 runs as a service and holds the game database; Caddy terminates TLS in front of the central's HTTP port and proxies the jav_config so the launcher can use `https://`. The game port 43594 is the only game-facing socket and it bypasses the proxy entirely.

**Tech Stack:** Ubuntu 24.04 LTS, OpenJDK 21, PostgreSQL 16, Caddy 2, systemd, rsync, ufw, fail2ban.

## Global Constraints

- Game revision is **242**. Game port is **43594**. Never change `game.yml` → `revision`.
- The Elysium modulus is the `Modulus:` line of `.data/client.key`. **Never** copy `.data/game.key` (the private key) anywhere — not into a release bundle, not into a backup, not into a repository.
- The public name is `PLAY_DOMAIN` and the host's address is `PLAY_IP`; the owner supplies both. Substitute the real values in every step that uses them.
- `PLAY_DOMAIN` is `play.elysiumrs.com` and `PLAY_IP` is `82.38.2.90`. `play.elysiumrs.com` is a **DNS-only** Cloudflare record: the game port 43594 is raw TCP and cannot pass through Cloudflare's HTTP proxy, so an orange-clouded record would break every login.
- The site host is `elysiumrs.com`, a **proxied** Cloudflare record for the same address. It serves the website and the downloads. The two names point at one box.
- The only thing deployed to the VPS is this repository's `elysium` branch. Nothing else is a source for the server, the website or the admin API.
- The game server binds **43594** (game), **8080** (central HTTP) and **9091** (world link). Only **43594**, **80** and **443** may be reachable from the internet.
- `game.yml` on the VPS is authoritative. A deploy writes `game.yml.default` and copies it only when `game.yml` is absent — the same rule `update-test-server.yml` already uses.
- The launcher reads the modulus from the server's jav_config, so a new key pair needs no launcher change. Run `tools/elysium/publish-client-key.sh` after any key regeneration and restart the server.
- The release bundle no longer ships a key pair, so the VPS generates **its own** on first boot and the private key never leaves the machine. Its modulus must be published into the VPS's own `game.yml` before any client connects: the launcher patches the client with the modulus it reads from the jav_config, so a stale modulus in `game.yml` means every login fails.
- The game takes its host from the jav_config `codebase` and always dials 43594, so `codebase` and `param=17` must carry the public name.
- `/etc/elysium/db.env` is the single source of truth for the database credentials. The `postgres` block of `game.yml` is rendered from it, never hand-edited.
- Multi-line scripts are written to a local file, copied with `scp`, run on the VPS and removed. Do not nest heredocs inside `ssh '...'`, where the quoting is easy to get wrong.
- Comments: default to none. Only explain a non-obvious constraint.
- One commit per task. Write the message to `/tmp/elysium-commit-msg.txt`, then `git commit -F /tmp/elysium-commit-msg.txt`.
- The deploy user is `deploy`. It holds sudo. Root login and password authentication are disabled.

---

## Task 0: Bring the advanced Elysium build into the canonical repository

**Files:**
- Modify in this repository: `.data/gamevals/models.rscm`, `.data/gamevals/param.rscm`,
  `.data/gamevals/queue.rscm`, `.data/gamevals/timer.rscm`, `.data/gamevals/varbit.rscm`,
  `.data/gamevals/varn.rscm`, `.data/gamevals/varp.rscm`, `README.md`,
  `api/net/src/main/kotlin/org/rsmod/api/net/rsprot/ConnectionHandler.kt`,
  `api/net/src/main/kotlin/org/rsmod/api/net/rsprot/player/AccountLoadResponseHook.kt`
- Add from the advanced branch: `content/other/website-api/`, `content/other/web-panel/`,
  `website/`, `engine/game/src/main/kotlin/org/rsmod/game/LoginRestrictions.kt`

**Interfaces:**
- Consumes: the advanced build's branch `elysium-advanced` in `EchoSh0t/OpenRune-Server`.
- Produces: an `elysium` branch carrying the upstream revision-242 work, the Elysium
  foundation work **and** the advanced build's website, staff admin panel, account API and
  agility content. This branch is the only source the VPS deploys from.

The box runs the advanced build today. None of it is in this repository: `origin/main` was
force-updated to an upstream revision-242 sync and the Elysium commits were left behind. They
survive only on `elysium-advanced` in `EchoSh0t/OpenRune-Server`, so they are merged in here
before anything is deployed. Deploying this branch without that merge would silently drop
the website, the admin panel and the agility content.

- [ ] **Step 1: Merge the advanced branch**

```bash
git fetch https://github.com/EchoSh0t/OpenRune-Server.git elysium-advanced:refs/remotes/advanced/elysium-advanced
git merge --no-ff refs/remotes/advanced/elysium-advanced
```

Eleven files conflict. Resolve each one by the rule that owns it:

- The seven `.data/gamevals/*.rscm` files are plain text, one `key=value` per line. Resolve
  them as a **union**: every key from this branch is kept, every key the advanced branch has
  that this branch does not is added, and where both define a key **this branch's value
  wins** — it is the revision-242 sync, the advanced branch is from the revision-241 base.
  Keep the files sorted by key with a trailing newline, as they are now.
- `.data/gamevals/synth.rscm` stays **deleted**. Upstream removed it in revision 242
  (`7f6142539`, "242 (#471)"), so the advanced branch's copy is stale and is not restored.
- `ConnectionHandler.kt` and `AccountLoadResponseHook.kt` each gained a constructor
  dependency from one side only. Keep **both**: import `org.rsmod.game.MapClock` and
  `org.rsmod.game.LoginRestrictions`, take both as constructor parameters and pass both at
  the construction site. `MapClock` is upstream revision 242's; `LoginRestrictions` is new in
  the advanced branch and is bound in `server/app/.../modules/GameModule.kt`. Both bindings
  must resolve after the merge.
- `README.md` is merged by hand: keep this branch's Elysium README and add the website,
  admin panel and account-registration sections from the advanced branch's README. Neither
  side's sections may be lost.

- [ ] **Step 2: Prove the merged tree builds**

```bash
export JAVA_HOME=$(/usr/libexec/java_home -v 21)
./gradlew :server:app:shadowJar
```

Expected: `server/app/build/libs/server.jar` is produced. The build must include the merged
`content/other/website-api` and `content/other/web-panel` modules, so a compile failure in
either is a failed merge, not a pre-existing problem.

Do not run the `install` task: it is finalised by `elysiumPublishClientKey`, which writes the
client key's modulus into `game.yml`. Do not commit `.data/game.key` or `.data/client.key`.

---

## Task 1: Keep the RSA keys out of the release bundle

`tools/scripts/package_server_release.sh` copies all of `.data/` except `raw-cache` into the
bundle, which includes `.data/game.key` and `.data/client.key`. The bundle is uploaded to a
GitHub release, so those keys would be published. The VPS deploy consumes this same bundle,
so the exclusion has to land first.

**Files:**
- Modify: `tools/scripts/package_server_release.sh`
- Modify: `.github/workflows/release-server.yml` (the release body lists the bundle contents)

**Interfaces:**
- Consumes: nothing.
- Produces: `openrune-server-release.zip` that contains `server.jar`, `game.yml` and `.data/`
  without `game.key` or `client.key`. Every later task depends on this bundle being safe to
  move between machines.

- [ ] **Step 1: Confirm the keys are currently included**

```bash
cd /Users/snail/Documents/MiniMax/ElysiumRSPS
./gradlew :server:app:shadowJar --no-daemon
bash tools/scripts/package_server_release.sh
unzip -l openrune-server-release.zip | grep -E '\.key$'
```

Expected: two lines, `.data/game.key` and `.data/client.key`.

- [ ] **Step 2: Exclude the key files from the bundle**

In `tools/scripts/package_server_release.sh`, replace:

```bash
rsync -a --exclude 'raw-cache' .data/ release-bundle/.data/
```

with:

```bash
rsync -a --exclude 'raw-cache' --exclude '*.key' .data/ release-bundle/.data/
```

- [ ] **Step 3: Also strip them from the bundle directory itself**

Add after the `cd release-bundle` line, so the archive cannot carry a key even if one is
added to the bundle later:

```bash
rm -f release-bundle/.data/game.key release-bundle/.data/client.key
```

- [ ] **Step 4: Verify the bundle no longer carries the keys**

```bash
rm -f openrune-server-release.zip
bash tools/scripts/package_server_release.sh
if unzip -l openrune-server-release.zip | grep -qE '\.key$'; then
  echo "FAIL: a key is still in the bundle"
else
  echo "OK: no keys in the bundle"
fi
unzip -l openrune-server-release.zip | grep -E 'server.jar|game.yml|\.data/cache' | head -5
```

Expected: `OK: no keys in the bundle`, with the server jar, the config and the cache still
present.

- [ ] **Step 5: Correct the release description**

In `.github/workflows/release-server.yml`, change the release body line that reads
`` `.data/` - compiled cache, gamevals, and RSA keys (raw-cache sources omitted)`` to
`` `.data/` - compiled cache and gamevals (raw-cache sources and RSA keys omitted)``.

- [ ] **Step 6: Commit**

```bash
git add tools/scripts/package_server_release.sh .github/workflows/release-server.yml
git commit -F /tmp/elysium-commit-msg.txt
```

Message:

```
fix(release): keep the RSA keys out of the server bundle

The bundle copies all of .data except raw-cache, which put the private
game key and the client key into a published release. Exclude them and say
so in the release notes.
```

---

## Task 2: Provision the VPS and the public name

**Files:**
- Create on the VPS: `/home/deploy/.ssh/authorized_keys`
- Create in DNS: the A record for `PLAY_DOMAIN`

**Interfaces:**
- Consumes: nothing.
- Produces: a reachable Ubuntu 24.04 host at `PLAY_IP` with `deploy` access over SSH, and
  `PLAY_DOMAIN` resolving to `PLAY_IP`. Every later task uses both.

- [ ] **Step 1: Choose the host**

Any provider works; the requirements are Ubuntu 24.04 LTS, 2 vCPU, 4 GB RAM, 60 GB SSD and a
public IPv4. Hetzner CX22, DigitalOcean 2 vCPU/4 GB and Linode 4 GB are all in this range.

- [ ] **Step 2: Add the SSH key**

Create the key if the owner has none, then install the public key as `root` first:

```bash
ssh-keygen -t ed25519 -C elysium-deploy
ssh-copy-id -i ~/.ssh/id_ed25519.pub root@PLAY_IP
```

- [ ] **Step 3: Create the deploy user and copy the key**

```bash
ssh root@PLAY_IP 'adduser --disabled-password --gecos "" deploy && usermod -aG sudo deploy'
ssh-copy-id -i ~/.ssh/id_ed25519.pub deploy@PLAY_IP
```

- [ ] **Step 4: Point the name at the host**

Create an A record for `PLAY_DOMAIN` → `PLAY_IP` and wait for it to resolve:

```bash
dig +short PLAY_DOMAIN
```

Expected: the host's public IPv4.

---

## Task 3: Harden the host

**Files:**
- Create on the VPS: `/etc/ssh/sshd_config.d/10-elysium.conf`

**Interfaces:**
- Consumes: `deploy` access to `PLAY_IP`.
- Produces: key-only SSH, a firewall that exposes only 22/80/443/43594, fail2ban, and
  unattended security patches. Every later task assumes `deploy` can still reach the box.

- [ ] **Step 1: Disable password and root authentication**

Write the file locally and copy it, so the quoting stays readable:

```bash
cat > /tmp/10-elysium.conf <<'EOF'
PasswordAuthentication no
PermitRootLogin no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
EOF
scp /tmp/10-elysium.conf deploy@PLAY_IP:/tmp/10-elysium.conf
ssh deploy@PLAY_IP 'sudo install -m 644 /tmp/10-elysium.conf /etc/ssh/sshd_config.d/10-elysium.conf && rm -f /tmp/10-elysium.conf && sudo sshd -t && sudo systemctl reload ssh'
```

Expected: `sshd -t` prints nothing, so the config parses.

- [ ] **Step 2: Confirm key-only access still works, in a new session**

```bash
ssh deploy@PLAY_IP 'echo "connected as $(id -un)"'
```

Expected: `connected as deploy`. Close any earlier root session; do not lock yourself out.

- [ ] **Step 3: Set the firewall**

```bash
ssh deploy@PLAY_IP 'sudo ufw default deny incoming && sudo ufw default allow outgoing && sudo ufw allow 22/tcp && sudo ufw allow 80/tcp && sudo ufw allow 443/tcp && sudo ufw allow 43594/tcp && sudo ufw --force enable && sudo ufw status verbose'
```

Expected: 22, 80, 443 and 43594 allowed, nothing else.

- [ ] **Step 4: Install fail2ban and unattended upgrades**

```bash
ssh deploy@PLAY_IP 'sudo apt-get update && sudo apt-get install -y fail2ban unattended-upgrades && sudo systemctl enable --now fail2ban && sudo dpkg-reconfigure --priority=low unattended-upgrades'
```

- [ ] **Step 5: Confirm the ports that must stay closed are closed**

```bash
ssh deploy@PLAY_IP 'if ss -ltnH "sport = :5432" | grep -q .; then echo "FAIL: postgres is public"; else echo "OK: 5432 closed"; fi'
```

---

## Task 4: Install the runtime and the database

**Files:**
- Create on the VPS: `/etc/elysium/db.env` (mode 0600), the `elysium` role, the
  `elysium_game` database

**Interfaces:**
- Consumes: `deploy` access.
- Produces: OpenJDK 21 on the box, PostgreSQL 16 running as a service, and
  `/etc/elysium/db.env` holding `ELYSIUM_DB_URL`, `ELYSIUM_DB_USER` and
  `ELYSIUM_DB_PASSWORD`. Task 5 points the game at it and Task 6 renders `game.yml` from it.

- [ ] **Step 1: Install the runtime**

```bash
ssh deploy@PLAY_IP 'sudo apt-get install -y openjdk-21-jdk-headless postgresql postgresql-client'
```

Expected: `java -version` reports 21 and `psql --version` reports 16.

- [ ] **Step 2: Let PostgreSQL listen only on loopback**

```bash
ssh deploy@PLAY_IP "sudo sed -i \"s/^#\\?listen_addresses.*/listen_addresses = 'localhost'/\" /etc/postgresql/16/main/postgresql.conf && sudo systemctl restart postgresql"
```

- [ ] **Step 3: Create the role, the database and the credentials file**

```bash
cat > /tmp/setup-db.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
DB_PASSWORD="$(openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 32)"
sudo mkdir -p /etc/elysium
sudo tee /etc/elysium/db.env > /dev/null <<EOF
ELYSIUM_DB_URL=jdbc:postgresql://127.0.0.1:5432/elysium_game
ELYSIUM_DB_USER=elysium
ELYSIUM_DB_PASSWORD=${DB_PASSWORD}
EOF
sudo chmod 600 /etc/elysium/db.env
set -a
. /etc/elysium/db.env
set +a
sudo -u postgres psql -v ON_ERROR_STOP=1 -c "CREATE ROLE elysium LOGIN PASSWORD '${ELYSIUM_DB_PASSWORD}';"
sudo -u postgres psql -v ON_ERROR_STOP=1 -c "CREATE DATABASE elysium_game OWNER elysium;"
EOS
scp /tmp/setup-db.sh deploy@PLAY_IP:/tmp/setup-db.sh
ssh deploy@PLAY_IP 'bash /tmp/setup-db.sh && rm -f /tmp/setup-db.sh'
```

The password is generated on the VPS and never leaves it in plain text: it is written to
`/etc/elysium/db.env` with mode 0600 and used from there.

- [ ] **Step 4: Verify the database answers**

```bash
cat > /tmp/check-db.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
set -a
. /etc/elysium/db.env
set +a
PGPASSWORD="${ELYSIUM_DB_PASSWORD}" psql -h 127.0.0.1 -U "${ELYSIUM_DB_USER}" \
  -d elysium_game -c "select 1"
EOS
scp /tmp/check-db.sh deploy@PLAY_IP:/tmp/check-db.sh
ssh deploy@PLAY_IP 'bash /tmp/check-db.sh && rm -f /tmp/check-db.sh'
```

Expected: a single row with `1`. From the owner's machine, `nc -vz PLAY_IP 5432` must fail.

---

## Task 5: Run the game server as a service

**Files:**
- Create on the VPS: `/opt/elysium/` (the release), `/etc/systemd/system/elysium-server.service`,
  `/home/deploy/bin/deploy-elysium.sh`
- Modify in the repo: `.github/workflows/release-server.yml` (the branch trigger)

**Interfaces:**
- Consumes: the safe bundle from Task 1, `PLAY_DOMAIN`, `PLAY_IP`.
- Produces: `elysium-server.service`, running `java -jar server.jar` from `/opt/elysium`,
  listening on 43594, 8080 and 9091. Task 6 configures it, Task 10 proves it reachable.

- [ ] **Step 1: Let the release workflow build for this repository**

In `.github/workflows/release-server.yml`, change the `push` trigger:

```yaml
on:
  push:
    branches:
      - elysium
```

- [ ] **Step 2: Create the systemd unit on the VPS**

```bash
cat > /tmp/elysium-server.service <<'EOF'
[Unit]
Description=Elysium game server
After=network-online.target postgresql.service
Wants=network-online.target
Requires=postgresql.service

[Service]
Type=simple
User=deploy
WorkingDirectory=/opt/elysium
ExecStart=/usr/bin/java -Xms512m -Xmx2g -jar /opt/elysium/server.jar
Restart=always
RestartSec=10
TimeoutStopSec=60
KillSignal=SIGTERM

[Install]
WantedBy=multi-user.target
EOF
scp /tmp/elysium-server.service deploy@PLAY_IP:/tmp/elysium-server.service
ssh deploy@PLAY_IP 'sudo install -m 644 /tmp/elysium-server.service /etc/systemd/system/elysium-server.service && rm -f /tmp/elysium-server.service && sudo systemctl daemon-reload'
```

The unit carries no `EnvironmentFile`: the game reads its database credentials from the
`postgres` block of `game.yml`, which Task 6 renders from `/etc/elysium/db.env`.

- [ ] **Step 3: Write the deploy script on the VPS**

```bash
cat > /tmp/deploy-elysium.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
REMOTE_DIR=/opt/elysium
TAG="${1:?usage: deploy-elysium.sh <release-tag>}"
WORK="$(mktemp -d)"
cd "$WORK"
gh release download "$TAG" --repo EchoSh0t/Elysium-Server \
  --pattern openrune-server-release.zip --dir .
unzip -q openrune-server-release.zip -d deploy
for path in server.jar game.yml .data/cache .data/gamevals .data/gamevals-binary; do
  [ -e "deploy/$path" ] || { echo "release $TAG is missing $path"; exit 1; }
done
if unzip -l openrune-server-release.zip | grep -qE '\.key$'; then
  echo "release $TAG contains an RSA key; refusing to deploy"
  exit 1
fi
sudo systemctl stop elysium-server
sudo mkdir -p "$REMOTE_DIR/.data"
for dir in cache gamevals gamevals-binary; do
  rsync -az --delete "deploy/.data/$dir/" "$REMOTE_DIR/.data/$dir/"
done
rsync -az deploy/server.jar "$REMOTE_DIR/"
rsync -az deploy/game.yml "$REMOTE_DIR/game.yml.default"
[ -f "$REMOTE_DIR/game.yml" ] || sudo cp "$REMOTE_DIR/game.yml.default" "$REMOTE_DIR/game.yml"
sudo chown -R deploy:deploy "$REMOTE_DIR"
sudo systemctl start elysium-server
EOF
scp /tmp/deploy-elysium.sh deploy@PLAY_IP:/tmp/deploy-elysium.sh
ssh deploy@PLAY_IP 'mkdir -p ~/bin && install -m 755 /tmp/deploy-elysium.sh ~/bin/deploy-elysium.sh && rm -f /tmp/deploy-elysium.sh'
```

The refusal on `.key` is deliberate: the deploy must never move a private key between
machines, even by accident.

- [ ] **Step 4: Authenticate `gh` on the VPS**

```bash
ssh deploy@PLAY_IP 'gh auth login --hostname github.com --git-protocol https'
```

The owner completes the browser step with a token that can read `EchoSh0t/Elysium-Server`.

- [ ] **Step 5: Build and publish a bundle**

```bash
cd /Users/snail/Documents/MiniMax/ElysiumRSPS
git push origin elysium
gh workflow run release-server.yml --ref elysium -R EchoSh0t/Elysium-Server
```

Wait for the run to finish and note the tag it printed.

- [ ] **Step 6: Deploy it**

```bash
ssh deploy@PLAY_IP '~/bin/deploy-elysium.sh TAG_FROM_STEP_5'
```

- [ ] **Step 7: Confirm the service is up and listening**

```bash
ssh deploy@PLAY_IP 'sudo systemctl is-active elysium-server && if ss -ltnH "sport = :43594" | grep -q .; then echo "OK: 43594 is listening"; else echo "FAIL: 43594 is not listening"; fi'
```

Expected: `active` and `OK: 43594 is listening`.

---

## Task 6: Point the server at the public name

**Files:**
- Modify on the VPS: `/opt/elysium/game.yml`

**Interfaces:**
- Consumes: the running service from Task 5, `PLAY_DOMAIN`, `/etc/elysium/db.env`.
- Produces: a jav_config that hands clients the public host and the public world list, a
  game that talks to the external database, and an `elysium_modulus` that is the VPS's own
  key pair rather than the one that rode in on the bundle. Task 10 and every later phase
  depend on this.

- [ ] **Step 1: Render the public host and the database block into game.yml**

```bash
cat > /tmp/configure-game.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
PLAY_DOMAIN="${1:?usage: configure-game.sh <play-domain>}"
CONFIG=/opt/elysium/game.yml
set -a
. /etc/elysium/db.env
set +a
sudo python3 - "$PLAY_DOMAIN" "$CONFIG" "$ELYSIUM_DB_URL" "$ELYSIUM_DB_USER" "$ELYSIUM_DB_PASSWORD" <<'PY'
import re, sys
domain, path, url, user, password = sys.argv[1:6]
text = open(path).read()
text = re.sub(r'^(\s*)codebase: .*$', rf'\1codebase: "http://{domain}/"', text, count=1, flags=re.M)
text = re.sub(r'^(\s*)"param=17": .*$', rf'\1"param=17": "http://{domain}/worldslist.ws"', text, count=1, flags=re.M)
block = (
    '  postgres:\n'
    f'    jdbc-url: "{url}"\n'
    f'    user: "{user}"\n'
    f'    password: "{password}"\n'
    '    pool-size: 10\n'
)
text = re.sub(r'  postgres:\n(?:    .*\n)*', block, text, count=1)
open(path, 'w').write(text)
PY
sudo grep -nE 'codebase|param=17|jdbc-url|^  postgres:' "$CONFIG"
EOS
scp /tmp/configure-game.sh deploy@PLAY_IP:/tmp/configure-game.sh
ssh deploy@PLAY_IP 'bash /tmp/configure-game.sh PLAY_DOMAIN && rm -f /tmp/configure-game.sh'
```

The port inside `codebase` is not significant to the game — it only reads the host and
always dials 43594 — but keeping the shape matches the local configuration.

- [ ] **Step 2: Restart and confirm the server still boots**

```bash
ssh deploy@PLAY_IP 'sudo systemctl restart elysium-server && sleep 30 && sudo systemctl is-active elysium-server && sudo journalctl -u elysium-server -n 40 --no-pager | grep -iE "Server ready|Bound to ports|error|exception" | head -10'
```

Expected: `Server ready`, `Bound to ports: 43594`, no errors.

- [ ] **Step 3: Publish the VPS's own modulus into game.yml**

The bundle no longer carries a key pair, so the server generated its own in
`/opt/elysium/.data/client.key` on its first boot. The jav_config must publish
*that* modulus, not the one that came in on the bundle.

```bash
cat > /tmp/publish-modulus.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
KEY=/opt/elysium/.data/client.key
CONFIG=/opt/elysium/game.yml
if [ ! -f "$KEY" ]; then
  echo "no $KEY; the server has not generated a key pair yet"
  exit 1
fi
MODULUS="$(sed -n 's/^Modulus: //p' "$KEY")"
if [ "${#MODULUS}" -ne 256 ]; then
  echo "$KEY does not hold a 256 character hex modulus"
  exit 1
fi
sudo python3 - "$MODULUS" "$CONFIG" <<'PY'
import re, sys
modulus, path = sys.argv[1:3]
text = open(path).read()
text = re.sub(r'^(\s*)"elysium_modulus": ".*"$', rf'\1"elysium_modulus": "{modulus}"', text, count=1, flags=re.M)
open(path, 'w').write(text)
PY
sudo grep -n 'elysium_modulus' "$CONFIG"
EOS
scp /tmp/publish-modulus.sh deploy@PLAY_IP:/tmp/publish-modulus.sh
ssh deploy@PLAY_IP 'bash /tmp/publish-modulus.sh && rm -f /tmp/publish-modulus.sh'
```

This mirrors `tools/elysium/publish-client-key.sh`, which does the same thing in the
repository. The server must be restarted afterwards so it serves the new modulus.

- [ ] **Step 4: Restart and confirm the jav_config advertises the public host and the VPS's own modulus**

```bash
ssh deploy@PLAY_IP 'sudo systemctl restart elysium-server && sleep 30 && sudo systemctl is-active elysium-server'
ssh deploy@PLAY_IP "curl -s http://127.0.0.1:8080/jav_config.ws | grep -E '^(title|codebase|cachedir)=|^param=(12|17)=|elysium_modulus'"
ssh deploy@PLAY_IP "sed -n 's/^Modulus: //p' /opt/elysium/.data/client.key"
```

Expected: `codebase=http://PLAY_DOMAIN/`, `param=17=http://PLAY_DOMAIN/worldslist.ws`,
`param=12=255`, and the `elysium_modulus` value matching the modulus in
`.data/client.key` character for character.

---

## Task 7: TLS in front of the central

**Files:**
- Create on the VPS: `/etc/caddy/Caddyfile`

**Interfaces:**
- Consumes: `PLAY_DOMAIN` resolving to `PLAY_IP`, ports 80 and 443 open.
- Produces: `https://PLAY_DOMAIN/jav_config.ws` and `https://PLAY_DOMAIN/worldslist.ws`,
  which is what the launcher uses. Task 10 proves it.

- [ ] **Step 1: Install Caddy**

```bash
cat > /tmp/install-caddy.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
sudo apt-get update
sudo apt-get install -y debian-keyring debian-archive-keyring apt-transport-https curl
curl -1sLf "https://dl.cloudsmith.io/public/caddy/stable/gpg.key" | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf "https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt" | sudo tee /etc/apt/sources.list.d/caddy-stable.list
sudo apt-get update
sudo apt-get install -y caddy
EOS
scp /tmp/install-caddy.sh deploy@PLAY_IP:/tmp/install-caddy.sh
ssh deploy@PLAY_IP 'bash /tmp/install-caddy.sh && rm -f /tmp/install-caddy.sh'
```

- [ ] **Step 2: Write the Caddyfile**

```bash
cat > /tmp/Caddyfile <<'EOF'
PLAY_DOMAIN {
    encode gzip

    handle /jav_config.ws {
        reverse_proxy 127.0.0.1:8080
    }
    handle /worldslist.ws {
        reverse_proxy 127.0.0.1:8080
    }
    handle /worlds.js {
        reverse_proxy 127.0.0.1:8080
    }

    respond "Elysium" 200
}
EOF
scp /tmp/Caddyfile deploy@PLAY_IP:/tmp/Caddyfile
ssh deploy@PLAY_IP 'sudo install -m 644 /tmp/Caddyfile /etc/caddy/Caddyfile && rm -f /tmp/Caddyfile && sudo systemctl reload caddy'
```

- [ ] **Step 3: Confirm the certificate was issued and the proxy works**

```bash
ssh deploy@PLAY_IP "curl -sS -o /dev/null -w '%{http_code}\n' https://PLAY_DOMAIN/jav_config.ws"
curl -sS https://PLAY_DOMAIN/jav_config.ws | grep -E '^codebase='
```

Expected: `200` and `codebase=http://PLAY_DOMAIN/`.

---

## Task 8: Backups

**Files:**
- Create on the VPS: `/usr/local/bin/elysium-backup.sh`, `/etc/cron.d/elysium-backup`

**Interfaces:**
- Consumes: the `elysium_game` database and `/etc/elysium/db.env`.
- Produces: nightly compressed dumps under `/var/backups/elysium/`, 14 days of retention.

- [ ] **Step 1: Write the backup script**

```bash
cat > /tmp/elysium-backup.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
DEST=/var/backups/elysium
mkdir -p "$DEST"
umask 077
set -a
. /etc/elysium/db.env
set +a
LIBPQ_URL="${ELYSIUM_DB_URL#jdbc:}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
PGPASSWORD="$ELYSIUM_DB_PASSWORD" pg_dump --dbname="$LIBPQ_URL" --format=custom \
  --file="$DEST/elysium_game-$STAMP.dump"
find "$DEST" -name "elysium_game-*.dump" -mtime +14 -delete
EOS
scp /tmp/elysium-backup.sh deploy@PLAY_IP:/tmp/elysium-backup.sh
ssh deploy@PLAY_IP 'sudo install -m 750 /tmp/elysium-backup.sh /usr/local/bin/elysium-backup.sh && rm -f /tmp/elysium-backup.sh'
```

- [ ] **Step 2: Run it once by hand**

```bash
ssh deploy@PLAY_IP 'sudo /usr/local/bin/elysium-backup.sh && sudo ls -la /var/backups/elysium'
```

Expected: one `.dump` file.

- [ ] **Step 3: Schedule it nightly**

```bash
cat > /tmp/elysium-backup.cron <<'EOF'
30 3 * * * root /usr/local/bin/elysium-backup.sh
EOF
scp /tmp/elysium-backup.cron deploy@PLAY_IP:/tmp/elysium-backup.cron
ssh deploy@PLAY_IP 'sudo install -m 644 /tmp/elysium-backup.cron /etc/cron.d/elysium-backup && rm -f /tmp/elysium-backup.cron'
```

- [ ] **Step 4: Confirm the dump restores**

```bash
cat > /tmp/check-restore.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
sudo -u postgres createdb elysium_restore_test
sudo -u postgres pg_restore -d elysium_restore_test --no-owner /var/backups/elysium/*.dump
sudo -u postgres psql -d elysium_restore_test -c '\dt' | head -10
sudo -u postgres dropdb elysium_restore_test
EOS
scp /tmp/check-restore.sh deploy@PLAY_IP:/tmp/check-restore.sh
ssh deploy@PLAY_IP 'bash /tmp/check-restore.sh && rm -f /tmp/check-restore.sh'
```

Expected: the game's tables listed, and the test database dropped afterwards.

The RSA keys are **not** in this backup. Copying `.data/game.key` off the box needs the
owner's explicit agreement (spec §12) and, until then, the key stays where it is. Losing it
is recoverable — the launcher re-reads the modulus from the jav_config — but every player
would have to re-patch.

---

## Task 9: Monitor the server

**Files:**
- Create on the VPS: `/usr/local/bin/elysium-healthcheck.sh`, `/etc/cron.d/elysium-healthcheck`

**Interfaces:**
- Consumes: the running server.
- Produces: a health file the owner can poll, and a disk check that catches the growing
  cache and artifact mirror.

- [ ] **Step 1: Write the health check**

```bash
cat > /tmp/elysium-healthcheck.sh <<'EOS'
#!/usr/bin/env bash
set -euo pipefail
STATUS=down
if systemctl is-active --quiet elysium-server; then
  if ss -ltnH "sport = :43594" | grep -q .; then
    STATUS=up
  fi
fi
printf '{"status":"%s","checked_at":"%s"}\n' \
  "$STATUS" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > /var/run/elysium-health.json
DISK="$(df --output=pcent / | tail -1 | tr -d ' ')"
if [ "${DISK%\%}" -ge 85 ]; then
  echo "disk at ${DISK} on the Elysium host" >&2
fi
EOS
scp /tmp/elysium-healthcheck.sh deploy@PLAY_IP:/tmp/elysium-healthcheck.sh
ssh deploy@PLAY_IP 'sudo install -m 750 /tmp/elysium-healthcheck.sh /usr/local/bin/elysium-healthcheck.sh && rm -f /tmp/elysium-healthcheck.sh'
```

- [ ] **Step 2: Run it and read the result**

```bash
ssh deploy@PLAY_IP 'sudo /usr/local/bin/elysium-healthcheck.sh && sudo cat /var/run/elysium-health.json'
```

Expected: `{"status":"up", ...}`.

- [ ] **Step 3: Schedule it every five minutes**

```bash
cat > /tmp/elysium-healthcheck.cron <<'EOF'
*/5 * * * * root /usr/local/bin/elysium-healthcheck.sh
EOF
scp /tmp/elysium-healthcheck.cron deploy@PLAY_IP:/tmp/elysium-healthcheck.cron
ssh deploy@PLAY_IP 'sudo install -m 644 /tmp/elysium-healthcheck.cron /etc/cron.d/elysium-healthcheck && rm -f /tmp/elysium-healthcheck.cron'
```

---

## Task 10: Prove a second machine can play

**Files:**
- None. This task only verifies the nine before it.

**Interfaces:**
- Consumes: everything above.
- Produces: the evidence that the estate works end to end.

- [ ] **Step 1: From another machine, fetch the jav_config over TLS**

```bash
curl -sS https://PLAY_DOMAIN/jav_config.ws | grep -E '^(title|codebase)=|^param=(12|17)=|elysium_modulus'
```

Expected: the public `codebase`, `param=12=255`, and the modulus line — the launcher patches
the client with that modulus, so it has to be the VPS's own key pair.

- [ ] **Step 2: Confirm the game port is reachable from outside**

```bash
nc -vz PLAY_DOMAIN 43594
```

Expected: connected.

- [ ] **Step 3: Confirm the ports that must stay closed are closed from outside**

```bash
nc -vz PLAY_DOMAIN 5432 ; nc -vz PLAY_DOMAIN 8080 ; nc -vz PLAY_DOMAIN 9091
```

Expected: all three fail.

- [ ] **Step 4: Point the launcher at the public server and play**

```bash
cd /Users/snail/Documents/MiniMax/Elysium-Client
java -jar build/libs/Elysium.jar --play --server https://PLAY_DOMAIN
```

The client should download the jav_config, reach World 255 and log in.

- [ ] **Step 5: Record the result**

Note the outcome in this plan's task list, and carry the launcher's `--server` default to
`https://PLAY_DOMAIN` in the download-hosting phase.

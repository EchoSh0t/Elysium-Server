# Elysium host scripts

Scripts and configuration that run on the Elysium host (`82.38.2.90`), the Debian
box that serves the game and the site. Each file is installed at the path
listed below, so the host can be rebuilt from this repository rather than from
memory.

| File | Installed at | Run by |
|---|---|---|
| `deploy-elysium.sh` | `/home/deploy/bin/deploy-elysium.sh` | the deploy user, `~/bin/deploy-elysium.sh <release-tag>` |
| `render-game-yml.sh` | ships in the release bundle | the deploy script |
| `elysium-healthcheck.sh` | `/usr/local/bin/elysium-healthcheck.sh` | `/etc/cron.d/elysium-healthcheck`, every five minutes |
| `elysium-backup.sh` | `/usr/local/bin/elysium-backup.sh` | `/etc/cron.d/elysium-backup`, daily |
| `elysium-render-downloads-index.sh` | `/usr/local/bin/elysium-render-downloads-index.sh` | the deploy user, after a publish and on a timer |
| `downloads-index.html` | `/usr/local/share/elysium/downloads-index.html` | the index renderer |
| `../scripts/check_login_stage.sh` | `/usr/local/bin/elysium-check-login-stage.sh` | the health check |
| `Caddyfile` | `/etc/caddy/Caddyfile` | the Caddy service |
| `elysium-server.service` | `/etc/systemd/system/elysium-server.service` | systemd, at boot |
| `elysium-web.service` | `/etc/systemd/system/elysium-web.service` | systemd, at boot |

## The services

The host runs two systemd services. Their unit files carry no secrets, so they
are committed and installed with:

```bash
sudo install -m 644 tools/elysium/elysium-server.service \
  /etc/systemd/system/elysium-server.service
sudo install -m 644 tools/elysium/elysium-web.service \
  /etc/systemd/system/elysium-web.service
sudo systemctl daemon-reload
sudo systemctl enable --now elysium-server elysium-web
```

`elysium-server` runs the game server from `/opt/elysium/server.jar` and
requires PostgreSQL, so it starts and stops with the database. `elysium-web`
runs the Next.js site on `127.0.0.1:3000`, which Caddy fronts.

`elysium-web` reads its environment from `/opt/elysium/website/.env.local` and
the unit names that file directly, so systemd refuses to start the unit until
the file is there. A rebuild therefore has to put the site's environment file
in place before it enables the service.

The deploy script stops and starts `elysium-server`, but it does not install
the unit, so a host that has never run it needs the two installs above once.

## The web server

`Caddyfile` holds the whole of the host's web configuration. It carries no
secrets, so it is committed, and it is installed with:

```bash
sudo install -m 644 tools/elysium/Caddyfile /etc/caddy/Caddyfile
sudo systemctl reload caddy
```

It serves three things:

- `play.elysiumrs.com`, which Cloudflare never sees. The game client connects
  to it over raw TCP on port 43594, and the launcher reads the server's RSA
  modulus from `jav_config.ws`, so those two files are sent with
  `Cache-Control: no-store` and must never be cached.
- `elysiumrs.com`, which Cloudflare proxies. The site is the Next.js app on
  port 3000 and the installers are the files under `/srv/elysium/downloads`,
  which are replaced in place whenever a build is published, so they are sent
  with `Cache-Control: no-store` as well. The download folder has an index of
  its own, described below.
- `snailbyte.co.uk`, the old domain, which redirects to the new site.

Because the installers are replaced in place, a cached copy at the edge would
hand out the previous build, which is how the origin ends up sending
`Cache-Control: no-store` for them.

## The download index

The download folder has an index of its own, at `/downloads/`. It lists every
file that is actually in the folder with its platform, its size and its
SHA-256, so it cannot miss a published build and cannot name one that was
never published. The index is generated rather than written by hand:

```bash
sudo install -m 644 tools/elysium/downloads-index.html \
  /usr/local/share/elysium/downloads-index.html
sudo install -m 755 tools/elysium/elysium-render-downloads-index.sh \
  /usr/local/bin/elysium-render-downloads-index.sh
```

`elysium-render-downloads-index.sh` reads the download folder, writes
`index.html` from the template and writes `SHA256SUMS` beside it, which holds
the SHA-256 of every file and can be checked with `sha256sum -c`. It only
writes a file when its content has changed, so it is cheap enough to run after
every publish and on a timer:

```bash
/usr/local/bin/elysium-render-downloads-index.sh
```

A file that is in the folder but is not one of the known builds still appears
in the index, with its platform left as "Other", so a new build shows up
before anyone has labelled it.

The folder used to hold a hand written `README.txt`. The index replaced it,
and the copy in the website's `public/downloads` went with it, because Caddy
answers `/downloads/` before the site does.

## The host config

`game.host.yml` in the repository root is the host's game configuration. It
carries no secrets, so it is committed, and the deploy script renders it into
`/opt/elysium/game.yml` with the three values a host cannot publish:

| Placeholder | Filled from |
|---|---|
| `__ELYSIUM_MODULUS__` | `Modulus:` in `/opt/elysium/.data/client.key` |
| `__ELYSIUM_DB_JDBC_URL__` | `ELYSIUM_DB_URL` in `/etc/elysium/db.env` |
| `__ELYSIUM_DB_USER__` | `ELYSIUM_DB_USER` in `/etc/elysium/db.env` |
| `__ELYSIUM_DB_PASSWORD__` | `ELYSIUM_DB_PASSWORD` in `/etc/elysium/db.env` |

The rendered config is written to a temporary path and only moved into place
once it is complete, and a config that still holds a placeholder is never
written at all. The deploy script keeps the previous config as
`/opt/elysium/game.yml.bak`.

Because the deployed config is derived, a setting changed on the host is lost by
the next deploy. Change `game.host.yml` in the repository instead.

`game.example.yml` is the development config, used by CI and by a local server.
It points at `http://127.0.0.1:8080/` and registers accounts on first login.

## The login stage guard

`param=30` selects which login screen the game client shows, and it has to be
`true`. With `false` the client routes "Existing User" to the Jagex Launcher
migration modal, which has no way forward, so no player can log in at all.

The deploy script checks the deployed config before it stops the server, and
checks the rendered config before it starts the server, so a bad config aborts
the deploy rather than going live. The health check reports the same thing
separately as `login_stage`, because a server with a broken login stage still
looks healthy to a port check.

Install it for the health check:

```bash
sudo install -m 755 tools/scripts/check_login_stage.sh \
  /usr/local/bin/elysium-check-login-stage.sh
```

The deploy script uses the copy in the release bundle, so a host that has never
run it before can still be deployed to.

## Not in this repository

The rest of the host state is still only on the box, so a rebuild does not
reproduce it yet: `/etc/elysium/db.env`, the site's `.env.local` in
`/opt/elysium/website`, and the RSA key pair in `/opt/elysium/.data`. The
private key never leaves the host, and the public half is read from it at
deploy time.

# Elysium host scripts

Scripts that run on the Elysium host (`82.38.2.90`), the Debian box that serves
the game and the site. Each one is installed at the path listed below, so the
host can be rebuilt from this repository rather than from memory.

| Script | Installed at | Run by |
|---|---|---|
| `deploy-elysium.sh` | `/home/deploy/bin/deploy-elysium.sh` | the deploy user, `~/bin/deploy-elysium.sh <release-tag>` |
| `elysium-healthcheck.sh` | `/usr/local/bin/elysium-healthcheck.sh` | `/etc/cron.d/elysium-healthcheck`, every five minutes |
| `elysium-backup.sh` | `/usr/local/bin/elysium-backup.sh` | `/etc/cron.d/elysium-backup`, daily |
| `../scripts/check_login_stage.sh` | `/usr/local/bin/elysium-check-login-stage.sh` | the deploy script and the health check |

## The login stage guard

`param=30` selects which login screen the game client shows, and it has to be
`true`. With `false` the client routes "Existing User" to the Jagex Launcher
migration modal, which has no way forward, so no player can log in at all.

The deploy script checks the deployed config before it stops the server, so a
bad config aborts the deploy rather than going live. The health check reports
the same thing separately as `login_stage`, because a server with a broken
login stage still looks healthy to a port check.

Install it before either script:

```bash
sudo install -m 755 tools/scripts/check_login_stage.sh \
  /usr/local/bin/elysium-check-login-stage.sh
```

## Not in this repository

The rest of the host state is still only on the box, so a rebuild does not
reproduce it yet: the systemd units (`elysium-server`, `elysium-web`), the
Caddyfile in `/etc/caddy`, `/etc/elysium/db.env`, the site's `.env.local` in
`/opt/elysium/website`, and the host's own `game.yml` with its database
credentials and RSA modulus. The deploy script deliberately keeps the host's
`game.yml` rather than replacing it, because that file carries those secrets
and the host's own key pair.

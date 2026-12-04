#!/usr/bin/env bash
# Report whether the Elysium host is healthy.
#
# Installed on the host as /usr/local/bin/elysium-healthcheck.sh and run every
# five minutes from /etc/cron.d/elysium-healthcheck. It writes
# /var/run/elysium-health.json and warns on stderr.
#
# It needs the login stage guard from this repository on the host:
#   sudo install -m 755 tools/scripts/check_login_stage.sh \
#     /usr/local/bin/elysium-check-login-stage.sh
set -euo pipefail
STATUS=down
if systemctl is-active --quiet elysium-server; then
  if ss -ltnH "sport = :43594" | grep -q .; then
    STATUS=up
  fi
fi
# The client login stage is a one way door. A config that routes "Existing
# User" to the Jagex Launcher migration modal leaves nobody able to log in
# while the server still looks healthy, so it is reported separately.
LOGIN_STAGE=ok
if ! /usr/local/bin/elysium-check-login-stage.sh /opt/elysium/game.yml > /dev/null; then
  LOGIN_STAGE=broken
  echo "the deployed game.yml does not set param=30 to true; players cannot log in" >&2
fi
printf '{"status":"%s","login_stage":"%s","checked_at":"%s"}\n' \
  "$STATUS" "$LOGIN_STAGE" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > /var/run/elysium-health.json
DISK="$(df --output=pcent / | tail -1 | tr -d ' ')"
if [ "${DISK%\%}" -ge 85 ]; then
  echo "disk at ${DISK} on the Elysium host" >&2
fi

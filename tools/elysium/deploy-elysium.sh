#!/usr/bin/env bash
# Deploy a released server bundle to the Elysium host.
#
# Installed on the host as /home/deploy/bin/deploy-elysium.sh and run by the
# deploy user:
#   ~/bin/deploy-elysium.sh <release-tag>
#
# The release bundle is downloaded from a GitHub release of the server
# repository. A deploy replaces the jar and the cached game data, and keeps the
# deployed game.yml, because that file carries the host's own database
# credentials and RSA modulus. The bundle's game.yml is kept alongside it as
# game.yml.default, which is what a fresh install would run.
#
# It needs the login stage guard from this repository on the host:
#   sudo install -m 755 tools/scripts/check_login_stage.sh \
#     /usr/local/bin/elysium-check-login-stage.sh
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
# The client login stage is a one way door. A config that routes "Existing
# User" to the Jagex Launcher migration modal leaves nobody able to log in,
# and a deploy does not replace the deployed config, so it is checked here,
# before the server is stopped. A bad config aborts the deploy.
if [ -f "$REMOTE_DIR/game.yml" ]; then
  sudo /usr/local/bin/elysium-check-login-stage.sh "$REMOTE_DIR/game.yml"
fi
sudo systemctl stop elysium-server
sudo mkdir -p "$REMOTE_DIR/.data"
for dir in cache gamevals gamevals-binary; do
  rsync -az --delete "deploy/.data/$dir/" "$REMOTE_DIR/.data/$dir/"
done
rsync -az deploy/server.jar "$REMOTE_DIR/"
rsync -az deploy/game.yml "$REMOTE_DIR/game.yml.default"
# The default is what a fresh install would run, so it is checked too.
sudo /usr/local/bin/elysium-check-login-stage.sh "$REMOTE_DIR/game.yml.default"
[ -f "$REMOTE_DIR/game.yml" ] || sudo cp "$REMOTE_DIR/game.yml.default" "$REMOTE_DIR/game.yml"
sudo chown -R deploy:deploy "$REMOTE_DIR"
sudo systemctl start elysium-server

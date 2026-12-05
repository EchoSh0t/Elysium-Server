#!/usr/bin/env bash
# Deploy a released server bundle to the Elysium host.
#
# Installed on the host as /home/deploy/bin/deploy-elysium.sh and run by the
# deploy user:
#   ~/bin/deploy-elysium.sh <release-tag>
#
# The release bundle is downloaded from a GitHub release of the server
# repository. A deploy replaces the jar and the cached game data, and renders
# the host's game.yml from the committed default in the bundle, so the
# deployed config is derived from the repository rather than hand edited. A
# setting changed on the host is therefore lost by a deploy: change
# game.host.yml in the repository instead.
#
# The bundle carries the renderer and the login stage guard it needs, so a
# host that has never run this script before can still be deployed to.
set -euo pipefail
REMOTE_DIR=/opt/elysium
TAG="${1:?usage: deploy-elysium.sh <release-tag>}"
WORK="$(mktemp -d)"
cd "$WORK"
gh release download "$TAG" --repo EchoSh0t/Elysium-Server \
  --pattern openrune-server-release.zip --dir .
unzip -q openrune-server-release.zip -d deploy
for path in server.jar game.host.yml tools/elysium/render-game-yml.sh \
	tools/scripts/check_login_stage.sh .data/cache .data/gamevals .data/gamevals-binary; do
  [ -e "deploy/$path" ] || { echo "release $TAG is missing $path"; exit 1; }
done
if unzip -l openrune-server-release.zip | grep -qE '\.key$'; then
  echo "release $TAG contains an RSA key; refusing to deploy"
  exit 1
fi
# The client login stage is a one way door. A config that routes "Existing
# User" to the Jagex Launcher migration modal leaves nobody able to log in,
# so the deployed config is checked before the server is stopped. A bad config
# aborts the deploy.
if [ -f "$REMOTE_DIR/game.yml" ]; then
  bash deploy/tools/scripts/check_login_stage.sh "$REMOTE_DIR/game.yml"
fi
sudo systemctl stop elysium-server
sudo mkdir -p "$REMOTE_DIR/.data"
for dir in cache gamevals gamevals-binary; do
  rsync -az --delete "deploy/.data/$dir/" "$REMOTE_DIR/.data/$dir/"
done
rsync -az deploy/server.jar "$REMOTE_DIR/"
# The host config is rendered from the committed default, with the host's own
# modulus and database credentials filled in. The previous config is kept
# beside it so a bad render can be undone by hand.
if [ -f "$REMOTE_DIR/game.yml" ]; then
  sudo cp -p "$REMOTE_DIR/game.yml" "$REMOTE_DIR/game.yml.bak"
fi
sudo bash deploy/tools/elysium/render-game-yml.sh \
  deploy/game.host.yml "$REMOTE_DIR/game.yml"
# The rendered config has to offer the login form as well.
sudo bash deploy/tools/scripts/check_login_stage.sh "$REMOTE_DIR/game.yml"
sudo chown -R deploy:deploy "$REMOTE_DIR"
sudo systemctl start elysium-server

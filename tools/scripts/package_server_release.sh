#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

# The client login stage is a one way door. A bundle that ships
# "param=30": "false" leaves every player on the Jagex Launcher migration modal
# with no way to log in, so the config is checked before the build rather than
# after it.
bash tools/scripts/check_login_stage.sh

# The shaded server jar collapses every content module's gamevals.toml into one
# jar-root path, so only one of them survives in the artifact. The server reads
# the values from .data/gamevals/*.rscm, so the tables have to carry all of them
# before they are packaged.
./gradlew :or-cache:mergePluginGamevals

rm -rf release-bundle
mkdir -p release-bundle/.data
cp server/app/build/libs/server.jar game.yml release-bundle/
# The bundle is the contract with the box, so check the file that ships rather
# than the one it was copied from.
bash tools/scripts/check_login_stage.sh release-bundle/game.yml
rsync -a --exclude 'raw-cache' --exclude '*.key' --exclude 'postgres' .data/ release-bundle/.data/
cd release-bundle
rm -f .data/game.key .data/client.key
rm -rf .data/postgres
rm -f ../openrune-server-release.zip
zip -r ../openrune-server-release.zip .

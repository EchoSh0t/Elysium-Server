#!/usr/bin/env bash
set -euo pipefail

rm -rf release-bundle
mkdir -p release-bundle/.data
cp server/app/build/libs/server.jar game.yml release-bundle/
rsync -a --exclude 'raw-cache' --exclude '*.key' --exclude 'postgres' .data/ release-bundle/.data/
cd release-bundle
rm -f .data/game.key .data/client.key
rm -rf .data/postgres
rm -f ../openrune-server-release.zip
zip -r ../openrune-server-release.zip .

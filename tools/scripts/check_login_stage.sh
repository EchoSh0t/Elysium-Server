#!/usr/bin/env bash
# Fail when the client login stage is misconfigured.
#
# "param=30" selects which login screen the game client shows. client.gx.Z is
# Boolean.parseBoolean(param 30):
#
#   true  -> the account selection screen. "Existing User" opens "The move is
#            almost here", which carries a "Login" button, and that button opens
#            the username/password form.
#   false -> the same account selection screen, but "Existing User" opens the
#            "play via the Jagex Launcher" migration modal. That modal has no
#            way forward, so no player can log in at all.
#
# Upstream Blurite ships true for revision 242, and the revision 241 client
# had no param=30 at all, so the revision 242 client needs it and needs it
# true. Overriding it to false breaks login, which is why every config that can
# reach a client is checked rather than trusted.
#
# Usage: check_login_stage.sh [file ...]
#        With no arguments, checks game.yml, game.example.yml and
#        game.host.yml in the repository root.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

if [[ $# -gt 0 ]]; then
	FILES=("$@")
else
	FILES=(
		"${REPO_ROOT}/game.example.yml"
		"${REPO_ROOT}/game.host.yml"
		"${REPO_ROOT}/game.yml"
	)
fi

status=0
for file in "${FILES[@]}"; do
	if [[ ! -f "${file}" ]]; then
		echo "error: ${file} not found." >&2
		status=1
		continue
	fi
	if ! grep -q '"param=30":[[:space:]]*"true"' "${file}"; then
		echo "error: ${file} does not set \"param=30\": \"true\"." >&2
		echo "       The client would route \"Existing User\" to the Jagex Launcher" >&2
		echo "       migration modal and no player would be able to log in." >&2
		status=1
	fi
done

if [[ ${status} -ne 0 ]]; then
	exit 1
fi

echo "login stage check passed: ${FILES[*]}"

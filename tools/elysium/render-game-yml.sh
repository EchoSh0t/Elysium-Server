#!/usr/bin/env bash
# Render the Elysium host's game.yml from the committed default.
#
# The default in the repository carries no secrets. The host supplies the
# values it cannot publish: its RSA public modulus, which is generated per
# install, and its database credentials.
#
# The rendered config is written to a temporary path and only moved into place
# once it is complete, so a failed render cannot leave a half written config
# behind, and a config that still holds a placeholder is never written at all.
#
# Usage: render-game-yml.sh <template> <output>
#        render-game-yml.sh --check <template>
#
#   --check renders the template with placeholder values and checks the result
#   with the login stage guard. It needs no host and no secrets, so CI and the
#   release packaging can prove that the committed default still renders.
#
# Environment:
#   ELYSIUM_DB_ENV      the host's database env file (default /etc/elysium/db.env)
#   ELYSIUM_CLIENT_KEY  the host's client key file (default /opt/elysium/.data/client.key)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GUARD="${SCRIPT_DIR}/../scripts/check_login_stage.sh"

DB_ENV="${ELYSIUM_DB_ENV:-/etc/elysium/db.env}"
CLIENT_KEY="${ELYSIUM_CLIENT_KEY:-/opt/elysium/.data/client.key}"

CHECK_ONLY=false
if [[ "${1:-}" == "--check" ]]; then
	CHECK_ONLY=true
	shift
fi

if [[ ${CHECK_ONLY} == true ]]; then
	TEMPLATE="${1:?usage: render-game-yml.sh --check <template>}"
	OUTPUT=""
else
	TEMPLATE="${1:?usage: render-game-yml.sh <template> <output>}"
	OUTPUT="${2:?usage: render-game-yml.sh <template> <output>}"
fi

if [[ ! -f "${TEMPLATE}" ]]; then
	echo "error: template ${TEMPLATE} not found." >&2
	exit 1
fi

MODULUS=""
DB_URL=""
DB_USER=""
DB_PASSWORD=""

if [[ ${CHECK_ONLY} == true ]]; then
	# Placeholder values, so the check needs no host and no secrets.
	MODULUS="$(printf 'a%.0s' {1..256})"
	DB_URL="jdbc:postgresql://127.0.0.1:5432/elysium_game"
	DB_USER="elysium"
	DB_PASSWORD="placeholder"
else
	# The RSA public modulus. The launcher patches the game client with it, and
	# it is generated per install, so it is read from the host's own key file.
	# The private key never leaves the host. A missing key file is not an
	# error: a fresh install has no key pair until the server generates one on
	# its first boot, and the config is valid without the modulus.
	if [[ -f "${CLIENT_KEY}" ]]; then
		MODULUS="$(sed -n 's/^Modulus: //p' "${CLIENT_KEY}")"
		if [[ ${#MODULUS} -ne 256 ]] || [[ -n "$(printf '%s' "${MODULUS}" | tr -d '0-9a-f')" ]]; then
			echo "error: ${CLIENT_KEY} does not hold a 256 character hex modulus." >&2
			exit 1
		fi
	fi

	# The database credentials live in the host's own env file.
	if [[ ! -f "${DB_ENV}" ]]; then
		echo "error: ${DB_ENV} not found." >&2
		exit 1
	fi
	set -a
	# shellcheck disable=SC1090
	. "${DB_ENV}"
	set +a
	DB_URL="${ELYSIUM_DB_URL:?ELYSIUM_DB_URL is not set in ${DB_ENV}}"
	DB_USER="${ELYSIUM_DB_USER:?ELYSIUM_DB_USER is not set in ${DB_ENV}}"
	DB_PASSWORD="${ELYSIUM_DB_PASSWORD:?ELYSIUM_DB_PASSWORD is not set in ${DB_ENV}}"
fi

content="$(cat "${TEMPLATE}")"
content="${content//__ELYSIUM_MODULUS__/${MODULUS}}"
content="${content//__ELYSIUM_DB_JDBC_URL__/${DB_URL}}"
content="${content//__ELYSIUM_DB_USER__/${DB_USER}}"
content="${content//__ELYSIUM_DB_PASSWORD__/${DB_PASSWORD}}"

if [[ "${content}" == *"__ELYSIUM_"* ]]; then
	echo "error: the rendered config still holds a placeholder." >&2
	exit 1
fi

if [[ ${CHECK_ONLY} == true ]]; then
	if [[ ! -f "${GUARD}" ]]; then
		echo "error: the login stage guard ${GUARD} not found." >&2
		exit 1
	fi
	tmp="$(mktemp)"
	trap 'rm -f "${tmp}"' EXIT
	printf '%s\n' "${content}" > "${tmp}"
	bash "${GUARD}" "${tmp}"
	echo "host config check passed: ${TEMPLATE}"
	exit 0
fi

output_dir="$(dirname "${OUTPUT}")"
if [[ ! -d "${output_dir}" ]]; then
	echo "error: ${output_dir} does not exist." >&2
	exit 1
fi

tmp="$(mktemp "${OUTPUT}.XXXXXX")"
trap 'rm -f "${tmp}"' EXIT
printf '%s\n' "${content}" > "${tmp}"
chmod 640 "${tmp}"
mv "${tmp}" "${OUTPUT}"
trap - EXIT

echo "rendered ${OUTPUT} from ${TEMPLATE}"

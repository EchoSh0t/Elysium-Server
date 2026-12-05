#!/usr/bin/env bash
# Render the index for the Elysium download folder.
#
# Installed on the host as /usr/local/bin/elysium-render-downloads-index.sh and
# run by the deploy user:
#
#   elysium-render-downloads-index.sh
#
# It reads the files in the download folder, writes SHA256SUMS beside them and
# writes index.html from the template. The table is built from what is actually
# on disk, so the index cannot miss a published build and cannot name one that
# was never published. A file that is not on the known list still appears, with
# a placeholder platform, so a new build is visible before anyone has labelled
# it.
#
# The script only writes a file when its content has changed, so it is cheap
# enough to run on a timer.
#
# The index is served by Caddy from the download folder, so it is a standalone
# page rather than a page of the site.
set -euo pipefail

DOWNLOADS_DIR="${1:-/srv/elysium/downloads}"
TEMPLATE="${2:-/usr/local/share/elysium/downloads-index.html}"

# The published builds, in the order the site lists them.
ORDER="Elysium.jar ElysiumSetup.exe ElysiumSetup32.exe ElysiumSetupAArch64.exe Elysium-aarch64.dmg Elysium-x64.dmg Elysium.AppImage Elysium-aarch64.AppImage"

# The files the script writes itself, which are not downloads.
GENERATED="index.html SHA256SUMS"

die() {
	echo "$1" >&2
	exit 1
}

[ -d "$DOWNLOADS_DIR" ] || die "no download folder at $DOWNLOADS_DIR"
[ -f "$TEMPLATE" ] || die "no template at $TEMPLATE"

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

human_size() {
	awk -v bytes="$1" 'BEGIN {
		if (bytes < 1024) { printf "%d B", bytes }
		else if (bytes < 1048576) { printf "%.1f KB", bytes / 1024 }
		else { printf "%.1f MB", bytes / 1048576 }
	}'
}

html_escape() {
	printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g'
}

platform_of() {
	case "$1" in
	Elysium.jar) echo "Any platform (Java)" ;;
	ElysiumSetup.exe) echo "Windows (64-bit)" ;;
	ElysiumSetup32.exe) echo "Windows (32-bit)" ;;
	ElysiumSetupAArch64.exe) echo "Windows (ARM)" ;;
	Elysium-aarch64.dmg) echo "macOS (Apple Silicon)" ;;
	Elysium-x64.dmg) echo "macOS (Intel)" ;;
	Elysium.AppImage) echo "Linux (64-bit)" ;;
	Elysium-aarch64.AppImage) echo "Linux (ARM)" ;;
	*) echo "Other" ;;
	esac
}

# A generated file, or a leftover from a run that was interrupted.
is_generated() {
	case "$1" in
	.*) return 0 ;;
	esac
	case " $GENERATED " in
	*" $1 "*) return 0 ;;
	esac
	return 1
}

on_known_list() {
	case " $ORDER " in
	*" $1 "*) return 0 ;;
	esac
	return 1
}

WORK="$(mktemp -d)"
LIST_ALL="$WORK/all"

cleanup() {
	find "$WORK" -type f -delete 2>/dev/null || true
	rmdir "$WORK" 2>/dev/null || true
}
trap cleanup EXIT

list_downloads() {
	for name in $ORDER; do
		if [ -f "$DOWNLOADS_DIR/$name" ]; then
			echo "$name"
		fi
	done
	find "$DOWNLOADS_DIR" -maxdepth 1 -type f -exec basename {} \; | LC_ALL=C sort > "$LIST_ALL"
	while IFS= read -r name; do
		[ -n "$name" ] || continue
		is_generated "$name" && continue
		on_known_list "$name" && continue
		echo "$name"
	done < "$LIST_ALL"
}

ROWS=""
SUMS=""
COUNT=0
while IFS= read -r name; do
	[ -n "$name" ] || continue
	path="$DOWNLOADS_DIR/$name"
	bytes="$(wc -c < "$path" | tr -d ' ')"
	hash="$(sha256_of "$path")"
	platform="$(html_escape "$(platform_of "$name")")"
	file="$(html_escape "$name")"
	ROWS="$ROWS
        <tr>
          <td>$platform</td>
          <td class=\"file\"><a href=\"$file\" download>$file</a></td>
          <td class=\"size\">$(human_size "$bytes")</td>
          <td class=\"hash\" title=\"$hash\">${hash:0:16}…</td>
        </tr>"
	SUMS="$SUMS$hash  $name
"
	COUNT=$((COUNT + 1))
done < <(list_downloads)

[ "$COUNT" -gt 0 ] || die "no downloads found in $DOWNLOADS_DIR"

printf '%s' "$ROWS" > "$WORK/rows"
awk -v rowsfile="$WORK/rows" '
	/<!-- DOWNLOADS -->/ {
		while ((getline line < rowsfile) > 0) print line
		next
	}
	{ print }
' "$TEMPLATE" > "$WORK/index.html"

write_if_changed() {
	target="$1"
	source="$2"
	if [ -f "$target" ] && cmp -s "$source" "$target"; then
		echo "$target is unchanged"
		return 0
	fi
	cat "$source" > "$target.tmp"
	mv "$target.tmp" "$target"
	echo "$target updated"
}

printf '%s' "$SUMS" > "$WORK/SHA256SUMS"
write_if_changed "$DOWNLOADS_DIR/SHA256SUMS" "$WORK/SHA256SUMS"
write_if_changed "$DOWNLOADS_DIR/index.html" "$WORK/index.html"

echo "$COUNT files indexed"

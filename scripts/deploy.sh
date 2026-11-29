#!/usr/bin/env bash
# Deploy ConsolePort_BugFix from this repository to the WoW AddOns folder.
# Usage: scripts/deploy.sh [--force]
#   --force  deploy even when the luajit test run fails
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="ConsolePort_BugFix"
ADDONS="${WOW_ADDONS:-/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns}"
DEST="$ADDONS/$NAME"
FILES=(ConsolePort_BugFix.lua ConsolePort_BugFix.toc)

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

cd "$REPO"

echo "== syntax"
luajit -b ConsolePort_BugFix.lua /dev/null
echo "ok"

echo "== tests"
if luajit tests/bugfix.lua; then
	echo "tests ok"
elif [ "$FORCE" -eq 1 ]; then
	echo "tests failed, continuing because --force" >&2
else
	echo "tests failed, aborting (use --force to override)" >&2
	exit 1
fi

mkdir -p "$DEST"

backup() {
	local path="$1" dir f ext base
	dir="$(dirname "$path")"
	f="$(basename "$path")"
	ext="${f##*.}"
	base="${f%.*}"
	[ -f "$path" ] || return 0
	rm -f "$dir/.${base}_백업3.bak.${ext}"
	[ -f "$dir/.${base}_백업2.bak.${ext}" ] && mv -f "$dir/.${base}_백업2.bak.${ext}" "$dir/.${base}_백업3.bak.${ext}" || true
	[ -f "$dir/.${base}_백업1.bak.${ext}" ] && mv -f "$dir/.${base}_백업1.bak.${ext}" "$dir/.${base}_백업2.bak.${ext}" || true
	cp -p "$path" "$dir/.${base}_백업1.bak.${ext}"
}

echo "== backup"
for f in "${FILES[@]}"; do backup "$DEST/$f"; done

echo "== copy"
for f in "${FILES[@]}"; do cp -p "$REPO/$f" "$DEST/$f"; done

echo "== verify"
fail=0
for f in "${FILES[@]}"; do
	a=$(sha256sum "$REPO/$f" | cut -d' ' -f1)
	b=$(sha256sum "$DEST/$f" | cut -d' ' -f1)
	if [ "$a" = "$b" ]; then echo "ok  $f $a"; else
		echo "MISMATCH $f"
		fail=1
	fi
done
[ "$fail" -eq 0 ] || exit 1
echo "deployed to $DEST"

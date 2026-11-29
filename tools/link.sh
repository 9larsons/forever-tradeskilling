#!/usr/bin/env bash
# Symlinks the add-on folder into the WoW Forever AddOns folder so edits here show up after /reload.
# Usage: tools/link.sh ["/path/to/_forever_/Interface/AddOns"]
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
addons="${1:-/Applications/World of Warcraft/_forever_/Interface/AddOns}"
target="$addons/ForeverTradeskilling"

mkdir -p "$addons"
if [ -e "$target" ] && [ ! -L "$target" ]; then
	echo "$target exists and is not a symlink; move it away first" >&2
	exit 1
fi
ln -sfn "$repo/ForeverTradeskilling" "$target"
echo "linked $target -> $repo/ForeverTradeskilling"

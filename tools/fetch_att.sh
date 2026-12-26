#!/usr/bin/env bash
# Downloads AllTheThings' Forever ("Camelot") category data files as plain text, then regenerates SourceDB.lua.
# Needs the GitHub CLI (gh). The files are only parsed by tools/gen_sources.py, never executed.
# Usage: tools/fetch_att.sh [download-dir]
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
dir="${1:-$(mktemp -d)}"
mkdir -p "$dir"
api="repos/ATTWoWAddon/AllTheThings"

for f in Character Craftables ExpansionFeatures Holidays Instances Professions PVP Promotions Secrets Unsorted WorldDrops Zones; do
	gh api "$api/contents/db/Camelot/Categories/$f.lua" -H "Accept: application/vnd.github.raw" > "$dir/$f.lua"
done
sha="$(gh api "$api/commits?path=db/Camelot&per_page=1" -q '.[0].sha[0:7] + " " + .[0].commit.committer.date[0:10]')"

python3 -I "$repo/tools/gen_sources.py" "$dir" "AllTheThings db/Camelot @ $sha" > "$repo/ForeverTradeskilling/SourceDB.lua"
python3 -I "$repo/tools/gen_fish.py" "$dir" > "$repo/ForeverTradeskilling/FishDB.lua"
echo "wrote ForeverTradeskilling/SourceDB.lua and FishDB.lua from $dir"
echo "FavorDB.lua also needs CSVs from wago.tools: see tools/gen_favor.py"

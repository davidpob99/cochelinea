#!/usr/bin/env bash
# Collects Buscyl's timetables and publishes them in buscyl/ on the `data` branch.
# .github/workflows/buscyl.yml runs it every week; it can also be run locally. It only asks for
# the days it lacks or are old. The other folders of the branch are kept as they are, and
# neither your working copy nor other branches are touched.
#
# tool/publish_buscyl.sh [--no-collect] [remote URL]
#   --no-collect   publish again what build/buscyl already has
#   DAYS=3         collect three days at most
set -euo pipefail
cd "$(dirname "$0")/.."
collect=true
if [ "${1:-}" = --no-collect ]; then collect=false; shift; fi
remote=${1:-$(git remote get-url origin)}
name=$(git config user.name) email=$(git config user.email)
files=(data.json version.json state.json)
out=$PWD/build/buscyl
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # Leaves the published branch in $tmp/data, and its commit in $base.
  rm -rf "$tmp/data"
  git clone -q --depth 1 --single-branch --branch data "$remote" "$tmp/data"
  base=$(git -C "$tmp/data" rev-parse HEAD)
}

fetch
mkdir -p "$out"
# On another computer, go on from what is published.
if [ ! -f "$out/state.json" ] && [ -f "$tmp/data/buscyl/state.json" ]; then
  cp "$tmp/data/buscyl/state.json" "$out/"
fi
# If Buscyl stops answering, the days collected until then are still good.
status=0
if $collect; then dart run tool/build_buscyl.dart "$out" ${DAYS:+"$DAYS"} || status=$?; fi
for f in "${files[@]}"; do [ -s "$out/$f" ] || { echo "Missing $out/$f" >&2; exit 1; }; done

for attempt in 1 2 3; do
  fetch # Again: collecting takes long and the others may have been updated.
  mkdir -p "$tmp/data/buscyl"
  for f in "${files[@]}"; do cp "$out/$f" "$tmp/data/buscyl/"; done
  cd "$tmp/data"
  grep -q '`buscyl/`' README.md 2>/dev/null || echo '- `buscyl/`: Fuente: Junta de Castilla y León (https://www.buscyl.es/). Datos transformados. Generados por `.github/workflows/buscyl.yml`.' >> README.md
  git add -A
  if git diff --cached --quiet; then echo 'Already up to date'; exit $status; fi
  # One commit only: the branch keeps no history.
  git checkout -q --orphan publish
  git -c user.name="$name" -c user.email="$email" commit -qm "${PUBLISH_MESSAGE:-Update Buscyl timetables}"
  # Only if nobody has published in the meantime.
  if git push -q --force-with-lease="data:$base" "$remote" publish:data; then echo 'Published'; exit $status; fi
  echo "data changed while publishing; trying again ($attempt)" >&2
  cd - >/dev/null
done
exit 1

#!/usr/bin/env bash
# Collects Buscyl's timetables and catalog and publishes them in buscyl/ on the `data` branch.
# It is meant to run every night, always on the same machine: what has been collected stays there
# (state.json) and is not published. It only asks for what is due; see tool/build_buscyl.dart.
# The other folders of the branch are kept as they are, and neither your working copy nor other
# branches are touched.
#
# tool/publish_buscyl.sh [--no-collect | --no-publish] [remote URL]
#   --no-collect     publish again what has been collected
#   --no-publish     collect only
#   DAYS=3           collect three days at most
#   OUT=folder       where to keep what has been collected (build/buscyl)
#   COLLECTOR=file   compiled collector, to do without the Dart SDK
#   TAKE_OVER=true   publish though another machine was doing it
#   RATE, MAX_REQUESTS, BUSCYL_USER_AGENT: see tool/build_buscyl.dart
#
# Exit status: 0, all right; 2, published, but something needs attention; another, an error.
# After an error while collecting, what was collected until then is published.
set -euo pipefail
cd "$(dirname "$0")/.."
collect=true publish=true
case "${1:-}" in
  --no-collect) collect=false; shift ;;
  --no-publish) publish=false; shift ;;
esac
remote=${1:-$(git remote get-url origin)}
name=$(git config user.name) email=$(git config user.email)
files=(data.json version.json catalog.json.gz)
out=${OUT:-$PWD/build/buscyl}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fetch() { # Leaves the published branch in $tmp/data, and its commit in $base.
  rm -rf "$tmp/data"
  git clone -q --depth 1 --single-branch --branch data "$remote" "$tmp/data"
  base=$(git -C "$tmp/data" rev-parse HEAD)
}
published() { cat "$tmp/data/buscyl/version.json" 2>/dev/null || true; }

fetch
mkdir -p "$out"
# `published` is the version.json this machine published last, or went on from.
if [ "$(cat "$out/published" 2>/dev/null || true)" != "$(published)" ]; then
  if [ -f "$tmp/data/buscyl/state.json" ]; then
    # Until this script publishes for the first time, the branch has what was collected.
    cp "$tmp/data/buscyl/state.json" "$out/"
  elif [ "${TAKE_OVER:-}" != true ]; then
    echo 'Another machine has published Buscyl. Publishing from here would undo it, and collecting would' >&2
    echo 'repeat its requests. If this one is to take over, copy its state.json here and set TAKE_OVER=true.' >&2
    exit 1
  fi
  published > "$out/published"
fi

status=0
if $collect; then ${COLLECTOR:-dart run tool/build_buscyl.dart} "$out" ${DAYS:+"$DAYS"} || status=$?; fi
if ! $publish; then exit $status; fi
for f in data.json version.json; do [ -s "$out/$f" ] || { echo "Missing $out/$f" >&2; exit 1; }; done

for attempt in 1 2 3; do
  fetch # Again: collecting takes long and the others may have been updated.
  mkdir -p "$tmp/data/buscyl"
  for f in "${files[@]}"; do if [ -s "$out/$f" ]; then cp "$out/$f" "$tmp/data/buscyl/"; fi; done
  cd "$tmp/data"
  rm -f buscyl/state.json
  grep -q '`buscyl/`' README.md 2>/dev/null || echo '- `buscyl/`: Fuente: Junta de Castilla y León (https://www.buscyl.es/). Datos transformados. Generados por `tool/publish_buscyl.sh`.' >> README.md
  git add -A
  if git diff --cached --quiet; then echo 'Already up to date'; exit $status; fi
  # One commit only: the branch keeps no history.
  git checkout -q --orphan publish
  git -c user.name="$name" -c user.email="$email" commit -qm "${PUBLISH_MESSAGE:-Update Buscyl timetables}"
  # Only if nobody has published in the meantime.
  if git push -q --force-with-lease="data:$base" "$remote" publish:data; then
    cp buscyl/version.json "$out/published"
    echo 'Published'
    exit $status
  fi
  echo "data changed while publishing; trying again ($attempt)" >&2
  cd - >/dev/null
done
exit 1

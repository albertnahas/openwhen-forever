#!/usr/bin/env bash
# Copies every live forever letter and its pack from openwhen.cards into the
# `letters` branch, as one fresh commit, so whatever is taken down there leaves
# the branch too. It works on top of the last copy: a pack already there is
# neither downloaded nor pushed again. Nothing is pushed unless all of it is in
# order. Source of truth: openwhen docs/FOREVER.md.
#
#   SITE=https://www.openwhen.cards REMOTE=<git url> FORCE=false sync.sh
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

# Every item of a paged list, one JSON object a line. `run` gets past the site's
# short cache: a new one for every listing, or two would always look equal.
list() { # path, field, listing
  local after="" page
  while :; do
    page=$(curl -fsS --retry 3 "$SITE/api/forever/$1?after=$after&run=${GITHUB_RUN_ID:-$$}-$try-$3")
    jq -c ".$2[]" <<<"$page"
    after=$(jq -r '.next // empty' <<<"$page")
    [ -n "$after" ] || break
  done
}

# A letter names its pack where only its reader can see, so the two lists have to
# be from the same moment: take the letters between two equal lists of packs.
for try in 1 2 3; do
  list packs packs before > packs.json
  list export files letters > files.json
  list packs packs after > packs.after.json
  cmp -s packs.json packs.after.json && break
  [ "$try" -lt 3 ] || { echo "::error::Packs kept changing. The next run tries again."; exit 1; }
  sleep "${WAIT:-20}"
done

# Only a first run has no branch. If GitHub can't say, stop: what follows compares with the last copy.
refs=$(git ls-remote "$REMOTE" refs/heads/letters)
if [ -n "$refs" ]; then git clone -q --depth 1 --branch letters "$REMOTE" repo; else git init -q repo; fi
cd repo
mkdir -p l p
mv l ../l.was && mkdir l
ls p > ../packs.was

while read -r f; do
  id=$(jq -r .id <<<"$f")
  [[ "$id" =~ ^[A-Za-z0-9_-]{22}$ ]] || { echo "bad id $id"; exit 1; }
  jq -r .file <<<"$f" > "l/$id"
done < ../files.json

sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
mkdir ../p
fetched=0
while read -r f; do
  id=$(jq -r .id <<<"$f") want=$(jq -r .sha256 <<<"$f")
  [[ "$id" =~ ^[A-Za-z0-9_-]{22}$ ]] || { echo "bad id $id"; exit 1; }
  if [ -f "p/$id" ] && [ "$(sha "p/$id")" = "$want" ]; then
    mv "p/$id" "../p/$id"
  else
    curl -fsSL --retry 3 -o "../p/$id" "$SITE/api/forever/packs/$id"
    [ "$(sha "../p/$id")" = "$want" ] || { echo "::error::Pack $id didn't arrive whole."; exit 1; }
    fetched=$((fetched + 1))
  fi
done < ../packs.json
rm -rf p && mv ../p p

count() { find "$1" -type f | wc -l | tr -d ' '; }
letters=$(count l) packs=$(count p)
refuse() {
  [ "${FORCE:-false}" != "true" ] || return 0
  echo "::error::$1 Not replacing the backups; run with force if that is real."
  exit 1
}
# An empty or broken list must never wipe the backups.
prev=$(count ../l.was)
if [ "$prev" -gt 1 ] && [ $((letters * 2)) -lt "$prev" ]; then refuse "$letters letters, down from $prev."; fi
# A pack leaves only because its one letter left or got a new copy. More packs
# gone than letters gone or changed means the list of packs is wrong.
missing=0 changed=0
while read -r id; do [ -f "p/$id" ] || missing=$((missing + 1)); done < ../packs.was
for f in ../l.was/*; do [ ! -f "$f" ] || cmp -s "$f" "l/${f##*/}" || changed=$((changed + 1)); done
if [ "$missing" -gt "$changed" ]; then refuse "$missing packs gone, but only $changed letters changed."; fi

size() { find "$1" -type f -exec cat {} + | wc -c | tr -d ' '; }
printf '{"syncedAt":"%s","letters":%s,"packs":%s,"letterBytes":%s,"packBytes":%s}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$letters" "$packs" "$(size l)" "$(size p)" > synced.json
git config user.name "openwhen-forever"
git config user.email "forever@openwhen.cards"
git checkout -q --orphan next
git add -A
git commit -qm "Letters as of $(jq -r .syncedAt synced.json)"
git push -qf "$REMOTE" next:letters
echo "$letters letters, $packs packs ($fetched new)"

#!/usr/bin/env bash
set -euo pipefail
conf=/data/teamcity_agent/conf
stage() { ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$conf/stage_known_hosts" -i "$conf/stage_ed25519" nesterchuk@192.168.100.12 '~/lr8-release' "$@"; }
prod() { ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$conf/lr8_prod_hosts" -i "$conf/lr8_prod" nesterchuk@192.168.100.13 "$@"; }
case "$1" in
  dev) source_dump() { docker exec lr8-test-db pg_dump -s -U zachetka; }; target=stage ;;
  prod) source_dump() { stage dump; }; target=prod ;;
  deploy-prod) prod deploy; exit ;;
  *) exit 2 ;;
esac
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Исключаем служебный ключ psql и строки с версией клиента и сервера.
normalize() { sed -E '/^\\(un)?restrict /d; /^-- Dumped (from database|by pg_dump) version /d'; }
source_dump | normalize > "$work/source"
"$target" dump | normalize > "$work/target"
normalize < db/schema/current.sql > "$work/expected"
diff -u "$work/expected" "$work/source"
if cmp -s "$work/source" "$work/target"; then
  echo "Schemas already match"; exit 0
fi
echo "Schema differences before migration:"
diff -u "$work/target" "$work/source" || test "$?" = 1
if [[ $target == prod ]]; then prod backup; fi
"$target" migrate "$2"
"$target" dump | normalize > "$work/target"
source_dump | normalize > "$work/source"
diff -u "$work/expected" "$work/source"
diff -u "$work/source" "$work/target"
echo "Schemas match after migration"
sha256sum "$work/source" "$work/target"

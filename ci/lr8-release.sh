#!/usr/bin/env bash
set -euo pipefail
case "$(hostname -s)" in
  prod) branch=prod; engine=(sudo -n docker); folder="$HOME/zachetka-prod" ;;
  stage) branch=dev; engine=(docker); folder="$HOME/zachetka-stage" ;;
  *) exit 2 ;;
esac
cd "$folder"
dc=("${engine[@]}" compose)
db=$("${dc[@]}" ps -q zachetka_db)
test -n "$db"
read -r action revision extra <<< "${SSH_ORIGINAL_COMMAND:-${*:-}}"
test -z "$extra"
case "$action" in
  dump)
    "${engine[@]}" exec "$db" pg_dump -s -U zachetka -d zachetka ;;
  backup)
    test "$branch" = prod
    umask 077
    mkdir -p "$HOME/lr8-backups"
    tmp=$(mktemp "$HOME/lr8-backups/prod-$(date -u +%Y%m%d-%H%M%S)-XXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    "${engine[@]}" exec "$db" pg_dump -Fc -U zachetka -d zachetka > "$tmp"
    "${engine[@]}" exec -i "$db" pg_restore -l < "$tmp" >/dev/null
    mv "$tmp" "$tmp.dump"
    echo "BACKUP OK"; ls -lh "$tmp.dump"; sha256sum "$tmp.dump" ;;
  migrate)
    [[ "$revision" =~ ^[a-f0-9]{40}$ ]]
    work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
    git -C "$work" init -q
    git -C "$work" fetch -q --depth=1 https://github.com/NikitaElachev/zachetka.git "refs/heads/$branch"
    test "$(git -C "$work" rev-parse FETCH_HEAD)" = "$revision"
    git -C "$work" archive FETCH_HEAD db/migrations | tar -x -C "$work"
    pw=$("${engine[@]}" exec "$db" printenv POSTGRES_PASSWORD)
    escaped=$(printf '%s' "$pw" | python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.stdin.read(),safe=""))')
    DATABASE_URL="postgres://zachetka:$escaped@127.0.0.1/zachetka?sslmode=disable"
    "${engine[@]}" run --rm --network "container:$db" -e "DATABASE_URL=$DATABASE_URL" \
      -v "$work/db/migrations:/migrations:ro" ghcr.io/amacneil/dbmate:2.28.0 \
      --migrations-dir /migrations --no-dump-schema migrate ;;
  deploy)
    test "$branch" = prod
    "${dc[@]}" pull zachetka_api
    "${dc[@]}" up -d
    "${dc[@]}" ps ;;
  *) exit 2 ;;
esac

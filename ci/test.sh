#!/usr/bin/env bash
set -eu

suite=$1
build=$2
app="lr7-app:$build"
image="lr7-tests:$build"
project="lr7-$build"
runner="$project-$suite"
db="$project-db"
report="test-results/$suite.xml"

cleanup() {
    docker rm -fv "$runner" >/dev/null 2>&1 || true
    if [ "$suite" = integration ]; then
        docker rm -fv "$db" >/dev/null 2>&1 || true
        docker network rm "$project" >/dev/null 2>&1 || true
        docker image rm "$image" "$app" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT
mkdir -p test-results
case "$suite" in
    unit)
        docker build -t "$app" .
        docker build --build-arg APP_IMAGE="$app" -t "$image" tests
        tests=(tests/test_roles.py tests/test_gradebook.py::test_health)
        options=(--network none)
        ;;
    integration)
        docker network create "$project" >/dev/null
        password=$(cat /proc/sys/kernel/random/uuid)
        docker run -d --name "$db" --network "$project" --network-alias db \
            -e POSTGRES_PASSWORD="$password" -e POSTGRES_DB=lr7 postgres:18 >/dev/null
        for attempt in {1..60}; do
            if docker exec "$db" pg_isready -h 127.0.0.1 -U postgres -d lr7; then break; fi
            sleep 1
        done
        docker exec -i "$db" psql -v ON_ERROR_STOP=1 -U postgres -d lr7 < tests/legacy.sql
        options=(--network "$project" -e "DATABASE_URL=postgresql://postgres:$password@db/lr7")
        tests=(tests/test_gradebook.py -k "not test_health")
        ;;
    *) exit 2 ;;
esac

status=0
docker run --name "$runner" "${options[@]}" "$image" \
    python -m pytest -v "${tests[@]}" --junitxml=/tmp/result.xml || status=$?
docker cp "$runner:/tmp/result.xml" "$report"
echo "##teamcity[importData type='junit' path='$report']"
exit "$status"

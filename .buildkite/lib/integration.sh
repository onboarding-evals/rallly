#!/usr/bin/env bash
# Rank 4/5: the project's Playwright integration suite.
#
# Runs on the agent host (no docker plugin) and orchestrates the services the
# suite needs — postgres and mailpit — on a private docker network, then runs
# install + build + migrate + the suite inside a node:24-bookworm container on
# the same network. We use node:24-bookworm (not the Playwright image) so the
# repo-pinned Node 24 is guaranteed, and install chromium with its system deps,
# mirroring what the GitHub job does (it layers Node 24 onto the Playwright
# image and the suite only defines a chromium project).
set -euo pipefail

# Mirror the GitHub workflow: run the suite in shards, each with its own
# database and mailbox, because the suite's single-tenant assumptions only hold
# within a shard. Buildkite sets these for a step with `parallelism:`.
PJ="${BUILDKITE_PARALLEL_JOB:-0}"
PJT="${BUILDKITE_PARALLEL_JOB_COUNT:-1}"
SHARD="$((PJ + 1))/${PJT}"
echo "--- Running integration shard ${SHARD}"

NET="rallly-it-${BUILDKITE_BUILD_ID:-local}-${PJ}"
PG="${NET}-pg"
MAILPIT="${NET}-mailpit"

cleanup() {
  docker rm -f "$PG" "$MAILPIT" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

docker rm -f "$PG" "$MAILPIT" >/dev/null 2>&1 || true
docker network create "$NET" >/dev/null

docker run -d --name "$PG" --network "$NET" \
  -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=rallly \
  --health-cmd "pg_isready -U postgres" \
  --health-interval 5s --health-timeout 5s --health-retries 5 \
  postgres:18-alpine >/dev/null

docker run -d --name "$MAILPIT" --network "$NET" axllent/mailpit >/dev/null

echo "--- Waiting for postgres to become healthy"
for _ in $(seq 1 30); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$PG" 2>/dev/null || echo starting)
  echo "postgres: $status"
  [ "$status" = "healthy" ] && break
  sleep 2
done
[ "$(docker inspect -f '{{.State.Health.Status}}' "$PG")" = "healthy" ]

docker run --rm --network "$NET" \
  -v "$PWD":/workdir -w /workdir \
  -e CI=true \
  -e COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
  -e DATABASE_URL="postgresql://postgres:postgres@${PG}:5432/rallly" \
  -e DIRECT_DATABASE_URL="postgresql://postgres:postgres@${PG}:5432/rallly" \
  -e SMTP_HOST="$MAILPIT" \
  -e SMTP_PORT=1025 \
  -e MAILPIT_API_URL="http://${MAILPIT}:8025/api" \
  -e SHARD="$SHARD" \
  node:24-bookworm \
  bash -euo pipefail -c '
    corepack enable
    corepack prepare pnpm@12.14.0 --activate
    pnpm install --frozen-lockfile
    pnpm db:generate
    pnpm turbo build:test --filter=@rallly/web
    pnpm db:deploy
    pnpm --filter @rallly/web exec playwright install --with-deps chromium
    pnpm --filter @rallly/web test:integration --shard="$SHARD"
  '

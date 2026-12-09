#!/usr/bin/env bash
# Rank 5/7: build the self-hosted image via docker compose, boot the stack, and
# verify it actually serves — status endpoint reports the database connected,
# the login page renders, and a real browser loads it (catches a crashed client
# bundle that still returns 200). Mirrors the docker-smoke-test job in CI; no
# image is pushed. Runs on the agent host (no docker plugin).
set -euo pipefail

# compose only forwards DATABASE_URL to the container; the documented-required
# runtime vars come from the env_file (apps/web/.env).
cat > apps/web/.env <<'EOF'
SECRET_PASSWORD=0123456789abcdef0123456789abcdef
SUPPORT_EMAIL=support@example.com
NEXT_PUBLIC_BASE_URL=http://localhost:3000
EOF

cleanup() {
  docker compose logs || true
  docker compose down -v --remove-orphans || true
  rm -f apps/web/.env
}
trap cleanup EXIT

docker compose up -d --build --wait --wait-timeout 120

echo "--- Checking status endpoint and login page"
status=$(curl -fsS --connect-timeout 5 --max-time 15 http://localhost:3000/api/status)
echo "$status"
echo "$status" | grep -Eq '"database"[[:space:]]*:[[:space:]]*"connected"'
curl -fsSL --connect-timeout 5 --max-time 15 -o /dev/null http://localhost:3000/login

echo "--- Browser smoke test against the running image"
# The app is published on the host at :3000; --network host lets the browser
# container reach it at localhost. node:24-bookworm guarantees the pinned Node.
docker run --rm --network host \
  -v "$PWD":/workdir -w /workdir \
  -e CI=true \
  -e COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
  -e SMOKE_BASE_URL=http://localhost:3000 \
  node:24-bookworm \
  bash -euo pipefail -c '
    corepack enable
    corepack prepare pnpm@12.14.0 --activate
    pnpm install --frozen-lockfile
    pnpm --filter @rallly/web exec playwright install --with-deps chromium
    pnpm --filter @rallly/web exec playwright test --config playwright.smoke.config.ts
  '

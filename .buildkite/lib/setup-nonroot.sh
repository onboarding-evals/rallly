#!/usr/bin/env bash
# Non-root variant of setup.sh for the unit test step.
#
# The docker plugin runs the container as root, but part of the unit suite
# (packages/translations posts.test.ts) makes a file mode 0o444 and asserts the
# write fails — root ignores mode bits, so that test only passes as a normal
# user, which is how the project's GitHub runner executes it. We create an
# unprivileged user, hand it the checkout (and the mounted pnpm-store cache
# volume), then run install + tests as that user. corepack's shims are installed
# into a user-writable directory so corepack enable does not need /usr/local/bin.
set -euo pipefail

useradd -m -u 1001 ci 2>/dev/null || true
chown -R ci:ci "$PWD"

exec runuser -u ci -- bash -euo pipefail <<'EOF'
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
export HOME=/home/ci
mkdir -p "$HOME/.corepack-bin"
corepack enable --install-directory "$HOME/.corepack-bin"
export PATH="$HOME/.corepack-bin:$PATH"
corepack prepare pnpm@12.14.0 --activate

pnpm install --frozen-lockfile --store-dir "$PWD/.pnpm-store"
pnpm db:generate
pnpm test:unit
EOF

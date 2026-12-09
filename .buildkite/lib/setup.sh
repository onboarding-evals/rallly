#!/usr/bin/env bash
# Shared setup for Buildkite steps. Runs inside the node:24-bookworm container
# supplied by the docker plugin, so Node 24 is already present; this activates
# the repo-pinned pnpm and installs dependencies from the frozen lockfile.
#
# Usage: `bash .buildkite/lib/setup.sh <cmd> [args...]` runs setup then execs
# the command, so the command's exit code is the step's.
set -euo pipefail

export COREPACK_ENABLE_DOWNLOAD_PROMPT=0

corepack enable
corepack prepare pnpm@12.14.0 --activate

pnpm install --frozen-lockfile

exec "$@"

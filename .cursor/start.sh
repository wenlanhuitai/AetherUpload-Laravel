#!/usr/bin/env bash
#
# Per-boot startup for the AetherUpload dev environment.
# Ensures Redis is running (needed for the instant-upload / 秒传 feature).
# The Laravel dev server itself is run as a named terminal (see environment.json).

set -euo pipefail

# Start Redis if it is not already accepting connections.
if ! redis-cli ping >/dev/null 2>&1; then
  sudo service redis-server start || redis-server --daemonize yes
fi

# Wait briefly for readiness.
for _ in $(seq 1 10); do
  if redis-cli ping >/dev/null 2>&1; then
    echo "Redis is up."
    break
  fi
  sleep 1
done

#!/bin/bash
set -u
MOSS_ENTRY="${MOSS_ENTRY:-/opt/moss/bin/moss.js}"
node "$MOSS_ENTRY" /app/src/worker.moss &
worker=$!
node "$MOSS_ENTRY" /app/src/bot.moss &
bot=$!
trap 'kill -TERM $worker $bot 2>/dev/null || true' INT TERM
wait -n
kill -TERM $worker $bot 2>/dev/null || true
sleep 2
exit 1

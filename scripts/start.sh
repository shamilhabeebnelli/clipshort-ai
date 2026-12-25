#!/bin/bash
set -u
MOSS_ENTRY="${MOSS_ENTRY:-/opt/moss/bin/moss.js}"
if [ -n "${YT_COOKIES:-}" ]; then
  printf '%s\n' "$YT_COOKIES" > /data/yt-cookies.txt
  chmod 600 /data/yt-cookies.txt
fi
apiserver=""
if [ -n "${TELEGRAM_API_ID:-}" ] && [ -n "${TELEGRAM_API_HASH:-}" ]; then
  mkdir -p /data/botapi
  /opt/musl/ld-musl-x86_64.so.1 --library-path /opt/musl /opt/musl/telegram-bot-api --api-id="$TELEGRAM_API_ID" --api-hash="$TELEGRAM_API_HASH" --local --http-port=8081 --dir=/data/botapi --log=/data/botapi.log &
  apiserver=$!
  ready=0
  for i in $(seq 1 30); do
    if (echo > /dev/tcp/127.0.0.1/8081) >/dev/null 2>&1; then ready=1; break; fi
    sleep 1
  done
  if [ "$ready" = "1" ]; then
    export TELEGRAM_API_BASE="http://127.0.0.1:8081"
    find /data/botapi -type f -delete 2>/dev/null || true
    ( while true; do find /data/botapi -type f -mmin +120 -delete 2>/dev/null; sleep 900; done ) &
    ( while true; do
        limit=$(cat /sys/fs/cgroup/memory.max 2>/dev/null)
        cur=$(cat /sys/fs/cgroup/memory.current 2>/dev/null)
        rss=$(for p in $(pgrep -f 'moss.js|telegram-bot-api' 2>/dev/null); do awk '/VmRSS/{print $2}' /proc/$p/status 2>/dev/null; done | awk '{t+=$1} END{printf "%d", t/1024}')
        echo "usage: cgroup ${cur:-0} bytes of ${limit:-unknown}, our processes ${rss}MB"
        sleep 30
      done ) &
  else
    echo "the local bot api server did not open its port; using the public api"
    kill -TERM $apiserver 2>/dev/null || true
    apiserver=""
  fi
fi
node "$MOSS_ENTRY" /app/src/worker.moss &
worker=$!
node "$MOSS_ENTRY" /app/src/bot.moss &
bot=$!
trap 'kill -TERM $worker $bot $apiserver 2>/dev/null || true' INT TERM
wait -n
kill -TERM $worker $bot $apiserver 2>/dev/null || true
sleep 2
exit 1

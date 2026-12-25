FROM aiogram/telegram-bot-api:latest AS botapi

FROM node:22-bookworm-slim

COPY --from=botapi /usr/local/bin/telegram-bot-api /usr/local/bin/telegram-bot-api
COPY --from=botapi /lib/ld-musl-x86_64.so.1 /lib/ld-musl-x86_64.so.1
RUN /usr/local/bin/telegram-bot-api --version || echo "the local bot api server binary does not run here"

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg fonts-dejavu-core ca-certificates git yt-dlp \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --quiet https://github.com/shamilhabeebnelli/moss /opt/moss \
    && cd /opt/moss \
    && git checkout --quiet 5fbbc72e9d365d0bece3286607c530b742ac9adb

WORKDIR /app
COPY moss.manifest.moss ./
COPY src ./src
COPY scripts ./scripts

ENV DATA_DIR=/data
ENV NODE_ENV=production

CMD ["bash", "scripts/start.sh"]

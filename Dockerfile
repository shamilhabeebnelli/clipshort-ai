FROM aiogram/telegram-bot-api:latest AS botapi

FROM node:22-bookworm-slim

RUN mkdir -p /opt/musl
COPY --from=botapi /usr/local/bin/telegram-bot-api /opt/musl/telegram-bot-api
COPY --from=botapi /lib/ld-musl-x86_64.so.1 /opt/musl/ld-musl-x86_64.so.1
COPY --from=botapi /usr/lib/libstdc++.so.6 /opt/musl/libstdc++.so.6
COPY --from=botapi /usr/lib/libgcc_s.so.1 /opt/musl/libgcc_s.so.1
COPY --from=botapi /usr/lib/libssl.so.3 /opt/musl/libssl.so.3
COPY --from=botapi /usr/lib/libcrypto.so.3 /opt/musl/libcrypto.so.3
COPY --from=botapi /usr/lib/libz.so.1 /opt/musl/libz.so.1
RUN /opt/musl/ld-musl-x86_64.so.1 --library-path /opt/musl /opt/musl/telegram-bot-api --version || echo "the local bot api server binary does not run here"

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg fonts-dejavu-core ca-certificates curl git python3 \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://github.com/yt-dlp/yt-dlp-nightly-builds/releases/latest/download/yt-dlp -o /usr/local/bin/yt-dlp \
    && chmod 0755 /usr/local/bin/yt-dlp \
    && (python3 /usr/local/bin/yt-dlp --version || echo "yt-dlp did not run here")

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

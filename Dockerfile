FROM node:22-bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg fonts-dejavu-core ca-certificates git yt-dlp \
    && rm -rf /var/lib/apt/lists/*

RUN git clone --quiet https://github.com/shamilhabeebnelli/moss /opt/moss \
    && cd /opt/moss \
    && git checkout --quiet 3b1398be71c0cdbe2d4e62ce47a3d58bf470d716

WORKDIR /app
COPY moss.manifest.moss ./
COPY src ./src
COPY scripts ./scripts

ENV DATA_DIR=/data
ENV NODE_ENV=production

CMD ["bash", "scripts/start.sh"]

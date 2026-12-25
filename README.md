# ClipShort AI

A Telegram bot that takes a video, finds its strongest moments, and posts them back as 4K clips at
30 fps, vertical and horizontal, with the spoken words burned in as captions and your own watermark
where you want it.

Written in [moss](https://github.com/shamilhabeebnelli/moss), its own language. ffmpeg does the
encoding; everything else, from the Telegram client to the job queue to the scoring, is moss.

## What it does

- Send a video (up to 20 MB, which is Telegram's own limit for what a bot may download) or a link.
- Choose the shape: vertical 9:16, horizontal 16:9, or both.
- Choose 1, 3 or 5 clips of 15, 30, 45 or 60 seconds.
- Captions on or off, read by Groq's whisper-large-v3 or a local whisper.cpp build.
- A watermark that is either text (`/watermark text @you`) or a PNG you send, in one of five
  places, at any size and opacity.
- Every clip is 2160x3840 or 3840x2160, 30 fps, H.264 High, yuv420p, faststart, with the audio
  normalised to -14 LUFS.

## Commands

```
/settings                 the choices this chat will use next time
/format vertical|horizontal|both
/length 15|30|45|60
/clips 1|3|5
/captions on|off
/watermark text <words>   a text watermark
/watermark image          send a PNG or a photo with this caption to keep it
/watermark pos tl|tr|bl|br|center
/watermark size 0.05-0.4  share of the clip width
/watermark opacity 0.1-1
/watermark off             stop drawing it, keep the words for later
/watermark clear           drop the words and delete the saved picture
/jobs                     the last jobs and how they ended
/cancel <id>
/limits                   what the box can and cannot do
/help
```

Send a video and you get one card with buttons for the same choices and a Render button. The card
edits in place as you press; the job gets its own message, which is edited with a progress bar as it
runs and with a summary when it is done.

## How it works

```
telegram -> src/bot.moss        cards, commands, callbacks, drafts
                 | writes a job file and renames it into the queue
                 v
            /data/jobs/*.queued.json
                 | the worker renames it to claim it, so two workers cannot take one job
                 v
            src/worker.moss -> src/jobs/pipeline.moss
                                  1 fetch the source (telegram file, direct link, yt-dlp)
                                  2 ffprobe: duration, size, frame rate, audio
                                  3 audio envelope from ffmpeg's astats, one line per frame
                                  4 transcript, if a transcriber is configured
                                  5 score every window of the requested length and pick the best
                                  6 render each clip in each shape, burn captions and watermark
                                  7 upload with a thumbnail, delete the working files
```

The two processes share nothing but the volume: the bot never blocks on a render, and a restart of
either one loses no queued job. `docs/ARCHITECTURE.md` has the module map and the queue protocol.

### How a moment is chosen

`src/media/audio.moss` runs ffmpeg with `astats` over the audio resampled to 8 kHz and reads the RMS
level of every frame, which gives a loudness curve with no decoding in moss and no extra dependency.
`src/media/highlight.moss` turns each reading into a score between 0 and 1 (silence is 0, full scale
is 1), then scores every candidate window of the requested length as

```
0.7 x mean loudness + 0.3 x how much it moves - 0.35 x the share of it that is silence
```

and picks the best windows that do not overlap. A video with no audio, or with audio that never
leaves silence, falls back to clips spread evenly across it. All of that is pure moss and is covered
by tests that feed it synthetic curves.

### Captions

Captions are on by default. Two providers, chosen by environment: `GROQ_API_KEY` sends the audio to
Groq's whisper-large-v3 (free tier, returns segment timestamps), or `WHISPER_BIN` + `WHISPER_MODEL` run
whisper.cpp on the box. With neither set, the clips come back without captions and the bot says so in the job summary
instead of pretending. Captions are written as ASS with the clip's own resolution in `PlayResX/Y`,
so a 4K clip gets 4K text rather than a scaled-up 1080p overlay, and they sit above the band the phone
apps draw their buttons in: a bottom margin of 24% of the height on the vertical shape and 14% on the
horizontal one, with the watermark below them at 6%. The size is `CAPTION_SCALE` (0.028 of the height,
about 108 px on a 4K vertical clip) so it can be tuned without touching code.

## What it costs, measured

On one vCPU with 2 GB of RAM (the machine this was built and measured on), ffmpeg at
`-preset veryfast -crf 20`:

| clip | vertical 2160x3840 | horizontal 3840x2160 |
| --- | --- | --- |
| 2 s | 4.0 s | 4.1 s |
| 8 s | 15.0 s | 15.9 s |

So a 4K encode runs at about half of real time per shape on a single core, and a 30 second clip is
about a minute per shape there. A whole job on that box, one clip in both shapes, from a 40 second
source: 34 seconds end to end, including the download, the audio pass and both uploads.

On Railway's prices ($20 per vCPU-month, $10 per GB-month, $0.05 per GB of egress) a 30 second clip
in both shapes is roughly 4 vCPU-minutes and 1 GB-minute, which is about **$0.003**, plus a cent of
egress for the two files. Even at ten times that estimate it is inside the $4 the account is allowed,
so money is not the limit here. Wall clock is: the encode is the slow part, and a queue of jobs is
served one at a time by one worker.

The honest line on 4K: the encoder cannot invent detail. A 1080p source scaled to 4K is an upscale,
and it costs the same CPU as a native 4K one. What the bot guarantees is the output format, not
detail that was never in the source.

## Limits, stated plainly

- **20 MB per file sent to the bot.** That is Telegram's cap for `getFile`; a bot cannot download
  more without a local Bot API server. Longer sources have to arrive as a link.
- **40 MB per clip uploaded.** Telegram takes 50 MB, and moss holds a request body in memory, so the
  bot stops at 40 MB and re-encodes a clip that came out larger at a lower bitrate once before
  failing honestly.
- **15 minutes of source** by default (`MAX_INPUT_SECONDS`).
- **YouTube links usually fail from a datacenter IP.** Railway's addresses are blocked by YouTube
  the same way they blocked the Nelli AI bot; direct video links (mp4/mov/mkv/webm) and Telegram
  uploads are the reliable routes. `yt-dlp` is in the image for sites that do answer.
- **One worker.** Renders queue behind each other; the progress message says which stage is running.

## Running it

```
node /opt/moss/bin/moss.js src/worker.moss    # the renderer
node /opt/moss/bin/moss.js src/bot.moss       # the bot
```

or `bash scripts/start.sh`, which runs both and stops both when either dies.

Environment:

| name | what it does |
| --- | --- |
| `CLIPSHORT_TOKEN` | the bot token from @BotFather, required |
| `DATA_DIR` | where jobs, chats, drafts and work files live, default `/data` |
| `FFMPEG`, `FFPROBE`, `YTDLP` | the binaries, default the ones on `PATH` |
| `MAX_INPUT_SECONDS` | 900 by default |
| `MAX_INPUT_BYTES`, `MAX_UPLOAD_BYTES` | 20 MB and 40 MB by default |
| `OUTPUT_LONG_SIDE` | 3840 by default, the 4K long side |
| `OUTPUT_CRF`, `OUTPUT_MAXRATE` | 20 and 14M by default; `MAX_INPUT_BYTES` and `MAX_UPLOAD_BYTES` rise to 250 MB and 500 MB when the local bot API server is running |
| `GROQ_API_KEY`, `GROQ_MODEL` | captions from Groq |
| `WHISPER_BIN`, `WHISPER_MODEL` | captions from a local whisper.cpp |
| `CAPTION_SCALE` | caption size as a share of the clip height, 0.028 by default |
| `CAPTION_FAMILY`, `CAPTION_FONTS_DIR` | the caption face and where libass finds it |
| `TELEGRAM_API_BASE` | point it at a fake server to test without Telegram |

## Deploying

`Dockerfile` builds node 22 with ffmpeg, the DejaVu caption font, yt-dlp and moss at the commit this
bot was written against. `railway.json` builds that image and restarts it on failure. Create the
service from this repository, add `CLIPSHORT_TOKEN`, attach a volume at `/data`, deploy.

## Tests

```
DATA_DIR=/tmp/clipshort-test node /opt/moss/bin/moss.js test test
```

43 unit tests cover the timestamp and escaping helpers, the scoring and picking, caption wrapping and
the ASS file, watermark placement, the ffprobe and transcript parsers, the multipart body, chat
settings, and the queue's claim. Two more render a real clip with ffmpeg and check it comes out at
2160x3840 and 3840x2160 with captions burned in, which is what the `render` CI job runs.

## What moss needed

Two changes, both in the language itself:

- `list_dir`, `make_dir`, `remove_file`, `rename_file` and `file_size`. A bot that keeps state on a
  volume has to list a queue, make a work folder and delete 30 MB files afterwards, and `rename_file`
  is what lets two processes agree on who owns a job without a lock.
- `http_post` counted a request body in characters rather than bytes, so any message with a `·` or a
  `×` in it was cut short on the wire and the server saw half a request. It now counts bytes.
- The HTTP client had a fixed 65 second limit, and a 4K clip going up to Telegram from Railway took
  longer than that: the first real job died at `sendVideo` with a timeout. moss gained
  `http_post_bytes_for(url, headers, bytes, timeout_ms)` and `http_get_bytes_for`, and the upload uses
  a five minute budget.

Neither is a workaround in the bot; both are moss features with tests in the moss repository.

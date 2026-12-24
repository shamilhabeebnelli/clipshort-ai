# How ClipShort AI is put together

Two processes, one volume, no shared memory. Everything is a moss module under `src/`.

## Modules

```
src/bot.moss                 long polling, offset kept on the volume, hands each update to the router
src/worker.moss              claims a job from the queue and runs the pipeline
src/config.moss              every setting, read from the environment with a default

src/app/router.moss          a message, a video or a callback query becomes a draft or a job
src/app/commands.moss        /settings /format /length /clips /captions /watermark /jobs /cancel
src/app/ui.moss              every piece of text and every keyboard the bot sends
src/app/settings.moss        per-chat choices and the pending draft

src/telegram/client.moss     the Bot API over http_post: messages, edits, callbacks, files
src/telegram/media.moss      multipart uploads built byte by byte, sendVideo with a thumbnail
src/telegram/keyboards.moss  inline keyboards

src/jobs/model.moss          the job record and its file name
src/jobs/queue.moss          enqueue, claim, list, remove
src/jobs/pipeline.moss       the seven stages, the progress message and the failure path

src/media/source.moss        telegram download, direct link, yt-dlp
src/media/probe.moss         ffprobe json into duration, size, frame rate, audio
src/media/audio.moss         ffmpeg astats into a loudness curve
src/media/highlight.moss     scoring and picking, pure functions
src/media/transcript.moss    Groq or whisper.cpp into segments
src/media/captions.moss      segments into cues, cues into an ASS or SRT file
src/media/watermark.moss     where the mark goes and the filter that puts it there
src/media/render.moss        the ffmpeg command, its execution and a thumbnail

src/util/text.moss           timestamps, escaping, padding, slugs
src/util/files.moss          results instead of exceptions around the file builtins
src/util/log.moss            one line per event, with the server clock
```

## The queue

A job is a JSON file. The bot writes it to `/data/jobs/<id>.json` and immediately renames it to
`<id>.queued.json`. The worker lists the directory, and for every `.queued.json` it tries to rename
it to `<id>.json`: the rename either wins or fails because another process got there first, so a job
is claimed exactly once without a lock. The worker then rewrites `<id>.json` as it moves through the
stages, and the bot reads the same file for `/jobs`.

A job that is cancelled is marked `cancelled` in its file; the worker reads the file back between
stages and stops at the next boundary, because a running ffmpeg cannot be interrupted from moss.

## The pipeline

| stage | what it does | progress |
| --- | --- | --- |
| fetch | telegram `getFile` + download, or a link through yt-dlp or plain HTTP | 4 |
| probe | ffprobe, refuse anything longer than `MAX_INPUT_SECONDS` | 10 |
| listen | ffmpeg `astats` at 8 kHz, one RMS reading per frame | 18 |
| read | the transcriber, if one is configured | 28 |
| pick | score every window and choose the clips | 34 |
| render | one ffmpeg run per clip per shape, 4K, 30 fps, captions, watermark | 40 to 95 |
| upload | multipart `sendVideo` with a thumbnail, then delete the files | 92 |

Every stage writes the job file first and then edits the status message, at most every two seconds,
so Telegram's edit limits are never in play.

## The render command

One ffmpeg invocation per clip per shape:

```
ffmpeg -ss <start> -i <source> [-i <watermark.png>] \
  -filter_complex "[0:v]fps=30,scale=W:H:force_original_aspect_ratio=increase,crop=W:H,setsar=1,
                   ass=filename=<clip>.ass:fontsdir=<fonts>[base];
                   [base]drawtext=... or [base][wm]overlay=...[v];
                   [0:a]loudnorm=I=-14:TP=-1.5:LRA=11[a]" \
  -map [v] -map [a] -c:v libx264 -preset veryfast -crf 20 -maxrate 14M -bufsize 28M \
  -profile:v high -level 5.1 -pix_fmt yuv420p -r 30 -g 60 -c:a aac -b:a 192k -ar 48000 \
  -movflags +faststart -t <length> <out>.mp4
```

`scale` with `force_original_aspect_ratio=increase` followed by `crop` fills the frame and cuts the
overflow, which is what a 9:16 clip of a 16:9 source has to do. Text watermarks are drawn from a
file with `textfile=`, so nothing a user types can be read as a filter option. A clip that comes out
over `MAX_UPLOAD_BYTES` is rendered once more at CRF+8 and 7M before the job fails.

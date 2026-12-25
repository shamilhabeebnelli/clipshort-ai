# Deploying ClipShort AI on Railway

The image builds node 22 with ffmpeg, the DejaVu caption face, yt-dlp and moss at the commit the bot
was written against, and starts two processes: the worker that renders and the bot that talks.

## What the service needs

- A Railway service built from `shamilhabeebnelli/clipshort-ai` with the Dockerfile in this repo.
- One replica. The queue is safe with more, but each replica holds its own memory and a second one
  only adds to the bill.
- A volume mounted at `/data`. Jobs, chat settings, drafts, the watermark image and the work files
  live there; without it a redeploy loses the queue and the chat settings.
- No public port. Nothing listens on HTTP; Railway's health check is off in `railway.json`.

## Variables

| name | value |
| --- | --- |
| `CLIPSHORT_TOKEN` | the bot token from @BotFather |
| `GROQ_API_KEY` | his Groq key, from the vault entry "Groq API key (Nelli AI bot)" |
| `GROQ_MODEL` | `whisper-large-v3` (the default, only set it to change it) |
| `DATA_DIR` | `/data` (already set in the image) |
| `MAX_INPUT_SECONDS` | `900` |
| `MAX_INPUT_BYTES` | `20000000` |
| `MAX_UPLOAD_BYTES` | `40000000` |
| `OUTPUT_LONG_SIDE` | `3840` |
| `OUTPUT_CRF` | `20` |
| `OUTPUT_MAXRATE` | `14M` |
| `CAPTION_SCALE` | `0.028` |
| `CAPTION_FAMILY` | `DejaVu Sans` |
| `CAPTION_FONTS_DIR` | `/usr/share/fonts/truetype/dejavu` |

The two secrets are typed into Railway's variable fields with the vault fill, never pasted into a
message or a file.

## Order

1. Create the service from the GitHub repo, Dockerfile builder.
2. Add the volume at `/data`.
3. Add `CLIPSHORT_TOKEN`, then `GROQ_API_KEY`.
4. Deploy and read the log: `ClipShort AI is up as @<bot>` then `ClipShort worker is watching
   /data/jobs`, and nothing else until a job arrives.
5. Send the bot a short video with captions on, and check the job reaches `done` with clips whose
   captions are burned in.
6. Check the usage page against the $4 rule after the first real jobs, since the encode is the only
   thing here that costs CPU.

## Watermarks belong to the chat that set them

`/watermark text`, `/watermark image`, `/watermark pos`, `/watermark size`, `/watermark opacity` and
`/watermark clear` write `/data/chats/<chat_id>.json`, and an uploaded picture goes to
`/data/watermarks/<chat_id>.img`. Two people using the bot never share either file, and a third one
gets the defaults. Both live on the volume, so a redeploy keeps them; the deploy check below restarts
the service and sends `/settings` again to prove it.

## If it goes wrong

- `telegram refused the token`: the variable is wrong or the bot was deleted; the log prints the
  reason Telegram gave.
- A job stuck in `running` after a redeploy: the worker died mid-job. Mark it `failed` in
  `/data/jobs/<id>.json`, or delete the file; nothing else holds a lock.
- `ffmpeg failed:` in the job summary: the message carries ffmpeg's own reason, which is usually a
  source with no video track or a file that arrived truncated.

# talkshow-transcription

Overnight batch pipeline that transcribes and speaker-diarises a large collection of political talk-show MP4 files on a MacBook Air M4.

## What it does

For every MP4 found recursively under the source directory the pipeline:

1. Extracts mono 16 kHz WAV audio with **ffmpeg**
2. Runs **WhisperX** (large-v3, `int8`) with speaker diarisation via **pyannote.audio**
3. Writes a `.json` transcript (with speaker labels and word-level timestamps) next to the source MP4
4. Deletes the temporary WAV to conserve disk space
5. Logs each completed file with a timestamp to `~/whisperx_progress.log`
6. Skips any MP4 that already has a matching `.json` so the job is safely resumable
7. Wraps the entire run in `caffeinate` to prevent the Mac from sleeping

Files are processed **sequentially** to stay within the M4's memory and thermal limits.

## Output format

Each `.json` contains timestamped segments with speaker labels:

```json
{
  "segments": [
    {"start": 9.9, "end": 12.2, "text": "Guten Abend, meine Damen und Herren.", "speaker": "SPEAKER_04"},
    {"start": 12.2, "end": 14.7, "text": "Schön, dass Sie alle bei uns sind.", "speaker": "SPEAKER_04"}
  ]
}
```

Speaker labels (`SPEAKER_00`, `SPEAKER_01`, …) can be used to calculate per-speaker talking time by summing `end - start` per label.

## Prerequisites

### HuggingFace token and model access

The diarisation step uses gated pyannote models. Before running:

1. Create a [HuggingFace](https://huggingface.co) account and generate a token
2. Accept the terms of use for all three models:
   - [pyannote/speaker-diarization-3.1](https://huggingface.co/pyannote/speaker-diarization-3.1)
   - [pyannote/segmentation-3.0](https://huggingface.co/pyannote/segmentation-3.0)
   - [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1)
3. Set your token in `transcribe.sh`:
   ```bash
   HF_TOKEN="hf_..."
   ```

### Bash 4+

macOS ships with bash 3.2 which lacks `mapfile`. Install bash 5 via Homebrew:

```bash
brew install bash
```

Then run the pipeline with:

```bash
/opt/homebrew/bin/bash transcribe.sh
```

## Tools used

| Tool | Purpose |
|------|---------|
| [ffmpeg](https://ffmpeg.org) | Audio extraction (MP4 → WAV) |
| [Python 3](https://www.python.org) | Runtime for WhisperX |
| [WhisperX](https://github.com/m-bain/whisperX) | ASR (large-v3 model) + word alignment |
| [pyannote.audio](https://github.com/pyannote/pyannote-audio) | Speaker diarisation (via HuggingFace) |
| [Homebrew](https://brew.sh) | Package manager for ffmpeg and bash |
| `caffeinate` | Prevents macOS sleep during overnight runs |

## File structure

```
talkshow-transcription/
├── README.md          — this file
├── .gitignore         — excludes WAV, large MP4s, system files
└── transcribe.sh      — main processing script
```

Output files are written **in-place** alongside each source MP4:

```
Sendungen/
└── Sendung 2023-10/
    ├── episode.mp4        (source – not committed)
    └── episode.json       (transcript output)
```

Progress log: `~/whisperx_progress.log`
Raw output log: `~/whisperx_pipeline.log`

## Usage

```bash
# Run the pipeline (caffeinate is built in)
/opt/homebrew/bin/bash transcribe.sh
```

The script checks for and installs missing dependencies (ffmpeg, whisperx) automatically on first run.

## Resuming an interrupted run

Re-run at any time. Any MP4 that already has a `.json` alongside it will be skipped automatically. Safe to interrupt and resume across reboots or sleep cycles.

## Configuration

Edit the variables at the top of `transcribe.sh`:

| Variable | Default | Description |
|----------|---------|-------------|
| `SOURCE_DIR` | *(set in script)* | Root directory to search for MP4 files |
| `MODEL` | `large-v3` | WhisperX model size |
| `HF_TOKEN` | *(set in script)* | HuggingFace API token |
| `PROGRESS_INTERVAL` | `5` | Log a summary line every N completed files |

#!/usr/bin/env bash
# =============================================================================
# transcribe.sh — WhisperX batch transcription + speaker diarisation pipeline
#
# Processes all MP4 files found recursively under SOURCE_DIR.
# Outputs a .json transcript (with speaker labels) next to each MP4.
# Safe to interrupt and resume: files with an existing .json are skipped.
# =============================================================================

set -euo pipefail

# ── Self-wrap with caffeinate so the Mac never sleeps during the run ──────────
if [[ -z "${CAFFEINATED:-}" ]]; then
    export CAFFEINATED=1
    echo "Wrapping run in caffeinate (prevent sleep)..."
    exec caffeinate -i "$0" "$@"
fi

# ── Configuration ─────────────────────────────────────────────────────────────
SOURCE_DIR="/Users/chhoehne/Library/CloudStorage/Dropbox/Moral/Data/PolitShows/NDR/Anne Will/Sendungen"
LOG_FILE="/Users/chhoehne/whisperx_progress.log"
HF_TOKEN="INCLUDE_YOUR_TOKEN_HERE"
MODEL="large-v3"
PROGRESS_INTERVAL=5   # log a summary line every N completed files

# ── Helpers ───────────────────────────────────────────────────────────────────
log() {
    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
    echo "$msg" | tee -a "$LOG_FILE"
}

# ── 1. Dependency checks ──────────────────────────────────────────────────────
log "======================================================"
log "talkshow-transcription pipeline starting"
log "======================================================"
log "Checking dependencies..."

if ! command -v ffmpeg &>/dev/null; then
    log "ffmpeg not found — installing via Homebrew..."
    brew install ffmpeg
fi
log "ffmpeg: $(ffmpeg -version 2>&1 | head -1)"

if ! command -v python3 &>/dev/null; then
    log "ERROR: python3 not found. Please install Python 3 first."
    exit 1
fi
log "python3: $(python3 --version)"

PIP=""
if command -v pip3 &>/dev/null; then
    PIP="pip3"
elif command -v pip &>/dev/null; then
    PIP="pip"
else
    log "ERROR: pip not found. Please install pip first."
    exit 1
fi

if ! python3 -c "import whisperx" &>/dev/null 2>&1; then
    log "WhisperX not found — installing (this may take a few minutes)..."
    $PIP install whisperx
    if ! python3 -c "import whisperx" &>/dev/null 2>&1; then
        log "ERROR: WhisperX installation failed. Check pip output above."
        exit 1
    fi
fi
log "WhisperX: confirmed"
log "All dependencies OK."
log ""

# ── 2. Discover MP4 files ─────────────────────────────────────────────────────
if [[ ! -d "$SOURCE_DIR" ]]; then
    log "ERROR: Source directory not found: $SOURCE_DIR"
    exit 1
fi

mapfile -d '' MP4_FILES < <(find "$SOURCE_DIR" -type f \( -iname "*.mp4" \) -print0 | sort -z)
TOTAL=${#MP4_FILES[@]}

log "Source directory : $SOURCE_DIR"
log "MP4 files found  : $TOTAL"
log ""

if [[ $TOTAL -eq 0 ]]; then
    log "No MP4 files found. Exiting."
    exit 0
fi

# ── 3. Process each file sequentially ────────────────────────────────────────
PROCESSED=0
SKIPPED=0
FAILED=0

for MP4 in "${MP4_FILES[@]}"; do
    MP4_DIR="$(dirname "$MP4")"
    MP4_BASENAME="$(basename "$MP4")"
    STEM="${MP4_BASENAME%.*}"
    JSON_OUT="${MP4_DIR}/${STEM}.json"
    TEMP_WAV="${MP4_DIR}/${STEM}.wav"

    # ── Skip already-transcribed files ───────────────────────────────────────
    if [[ -f "$JSON_OUT" ]]; then
        log "SKIP  : $MP4_BASENAME  (json exists)"
        SKIPPED=$(( SKIPPED + 1 ))
        continue
    fi

    log "START : $MP4_BASENAME"

    # ── Step 1: Extract mono 16 kHz WAV ──────────────────────────────────────
    if ! ffmpeg -y -i "$MP4" -ac 1 -ar 16000 -vn "$TEMP_WAV" -loglevel error 2>>"$LOG_FILE"; then
        log "ERROR : ffmpeg failed for $MP4_BASENAME"
        rm -f "$TEMP_WAV"
        FAILED=$(( FAILED + 1 ))
        continue
    fi

    # ── Step 2: Run WhisperX ──────────────────────────────────────────────────
    if ! whisperx "$TEMP_WAV" \
        --model          "$MODEL"    \
        --compute_type   int8        \
        --diarize                    \
        --hf_token       "$HF_TOKEN" \
        --output_format  json        \
        --output_dir     "$MP4_DIR"  \
        2>>"$LOG_FILE"; then
        log "ERROR : whisperx failed for $MP4_BASENAME"
        rm -f "$TEMP_WAV"
        FAILED=$(( FAILED + 1 ))
        continue
    fi

    # ── Step 3: Remove temp WAV ───────────────────────────────────────────────
    rm -f "$TEMP_WAV"

    PROCESSED=$(( PROCESSED + 1 ))
    log "DONE  : $MP4_BASENAME"

    # ── Progress summary every N files ───────────────────────────────────────
    if (( PROCESSED % PROGRESS_INTERVAL == 0 )); then
        log "── Progress: ${PROCESSED} done / ${SKIPPED} skipped / ${FAILED} failed  (total: ${TOTAL}) ──"
    fi
done

# ── 4. Final summary ──────────────────────────────────────────────────────────
log ""
log "======================================================"
log "FINISHED"
log "  Transcribed : $PROCESSED"
log "  Skipped     : $SKIPPED  (already had .json)"
log "  Failed      : $FAILED"
log "  Total found : $TOTAL"
log "======================================================"

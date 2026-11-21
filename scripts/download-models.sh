#!/usr/bin/env bash
# ─────────────────────────────────────────────
# Downloads the Whisper speech-to-text models Who Knows uses.
#
#   ggml-base.en.bin              ~148 MB  fast live words while people talk
#   ggml-tiny.en.bin               ~78 MB  backup if base.en is missing
#   ggml-large-v3-turbo-q5_0.bin  ~574 MB  accurate final text (tech terms, quiet speech)
#
# Source: https://huggingface.co/ggerganov/whisper.cpp
#
# ISSUE: the installed app only found the models when this repo was cloned to
#        ~/GhostTeach. A clone anywhere else (e.g. ~/whoknows) ran with no transcription.
# CAUSE: the app looks for models inside its bundle, in ~/GhostTeach/Resources/models,
#        or in ~/Library/Application Support/WhoKnows/models, and this script only
#        filled the repo folder.
# FIX:   download into the repo's Resources/models (as before) and also link each model
#        into ~/Library/Application Support/WhoKnows/models, which the app always checks.
#        A hard link takes no extra disk space; it falls back to a copy across volumes.
# ─────────────────────────────────────────────
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)/Resources/models"
APP_DIR="$HOME/Library/Application Support/WhoKnows/models"
BASE_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main"
mkdir -p "$REPO_DIR" "$APP_DIR"

for model in ggml-base.en.bin ggml-tiny.en.bin ggml-large-v3-turbo-q5_0.bin; do
  if [ -f "$REPO_DIR/$model" ]; then
    echo "✓ $model already downloaded"
  else
    echo "↓ Downloading $model ..."
    curl -L --fail --progress-bar -o "$REPO_DIR/$model.part" "$BASE_URL/$model"
    mv "$REPO_DIR/$model.part" "$REPO_DIR/$model"
  fi
  if [ ! -f "$APP_DIR/$model" ]; then
    ln -f "$REPO_DIR/$model" "$APP_DIR/$model" 2>/dev/null || cp "$REPO_DIR/$model" "$APP_DIR/$model"
  fi
done

echo
echo "Models are ready:"
echo "  $REPO_DIR"
echo "  $APP_DIR   (the app reads these)"

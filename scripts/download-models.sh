#!/usr/bin/env bash
# Downloads the Whisper models Who Knows uses into Resources/models/.
set -euo pipefail

DIR="$(cd "$(dirname "$0")/.." && pwd)/Resources/models"
BASE_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main"
mkdir -p "$DIR"

for model in ggml-base.en.bin ggml-tiny.en.bin; do
  if [ -f "$DIR/$model" ]; then
    echo "✓ $model already present"
  else
    echo "↓ Downloading $model ..."
    curl -L --fail -o "$DIR/$model" "$BASE_URL/$model"
  fi
done

echo "Models are in $DIR"

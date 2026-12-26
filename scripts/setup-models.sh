#!/bin/zsh
# Puts the speech models in ~/Library/Application Support/Saywright/models.
# Copies them from Meeting Copilot when they are there (a clone, so it takes no extra space).
set -e
dir="$HOME/Library/Application Support/Saywright/models"
other="$HOME/Library/Application Support/Meeting Copilot/models"
mkdir -p "$dir"

get() { # file, sha256, url
  local file="$dir/$1"
  if [[ ! -f $file ]]; then
    if [[ -f "$other/$1" ]]; then
      cp -c "$other/$1" "$file.part" 2>/dev/null || cp "$other/$1" "$file.part"
    else
      echo "Downloading $1"
      curl -fL --progress-bar -o "$file.part" "$3"
    fi
    if [[ $(shasum -a 256 "$file.part" | cut -d' ' -f1) != $2 ]]; then
      rm -f "$file.part"
      echo "$1 is not the expected file. Run this again." >&2
      exit 1
    fi
    mv "$file.part" "$file"
  fi
  echo "Ready: $1"
}

get ggml-large-v3-turbo-q5_0.bin 394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2 \
  https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
get ggml-silero-v6.2.0.bin 2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987 \
  https://huggingface.co/ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin

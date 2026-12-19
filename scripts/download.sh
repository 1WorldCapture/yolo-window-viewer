#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p models/{florence,icon_caption,icon_detect_v3}
while read -r hash file; do
  if [[ -f "$file" ]] && echo "$hash  $file" | shasum -a 256 -c - >/dev/null; then continue; fi
  case "$file" in
    models/florence/*) url="Florence-2-base/resolve/5ca5edf5bd017b9919c05d08aebef5e4c7ac3bac/${file##*/}" ;;
    *) url="OmniParser-v2.0/resolve/f55d0750e5b94db2125ef0b45b0fa4a85ddc59b4/${file#models/}" ;;
  esac
  echo "下载 $file"
  curl --retry 3 --connect-timeout 20 -fL "https://huggingface.co/microsoft/$url" -o "$file.part"
  echo "$hash  $file.part" | shasum -a 256 -c -
  mv "$file.part" "$file"
done < scripts/models.sha256

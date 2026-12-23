#!/usr/bin/env bash
# Batch-export all .aseprite / .ase source files from assets/aseprite/
# into PNG spritesheets + JSON metadata under assets/sprites/.
#
# Usage:
#   ./tools/export_aseprite.sh
#   ASEPRITE_BIN="/path/to/aseprite" ./tools/export_aseprite.sh

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="$REPO_ROOT/assets/aseprite"
OUT_DIR="$REPO_ROOT/assets/sprites"

detect_aseprite() {
  if [[ -n "${ASEPRITE_BIN:-}" && -x "$ASEPRITE_BIN" ]]; then
    echo "$ASEPRITE_BIN"
    return 0
  fi
  if command -v aseprite >/dev/null 2>&1; then
    command -v aseprite
    return 0
  fi
  if [[ -x "/Applications/Aseprite.app/Contents/MacOS/aseprite" ]]; then
    echo "/Applications/Aseprite.app/Contents/MacOS/aseprite"
    return 0
  fi
  if [[ -x "$HOME/Library/Application Support/Steam/steamapps/common/Aseprite/Aseprite.app/Contents/MacOS/aseprite" ]]; then
    echo "$HOME/Library/Application Support/Steam/steamapps/common/Aseprite/Aseprite.app/Contents/MacOS/aseprite"
    return 0
  fi
  if [[ -x "$HOME/.steam/steam/steamapps/common/Aseprite/aseprite" ]]; then
    echo "$HOME/.steam/steam/steamapps/common/Aseprite/aseprite"
    return 0
  fi
  return 1
}

if ! ASEPRITE="$(detect_aseprite)"; then
  echo "ERROR: Could not locate Aseprite CLI." >&2
  echo "Install Aseprite or set ASEPRITE_BIN=/path/to/aseprite and re-run." >&2
  exit 1
fi

mkdir -p "$OUT_DIR"

shopt -s nullglob globstar
FILES=("$SRC_DIR"/**/*.aseprite "$SRC_DIR"/**/*.ase)
if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "No .aseprite or .ase files found in $SRC_DIR."
  exit 0
fi

COUNT=0
for FILE in "${FILES[@]}"; do
  REL="${FILE#"$SRC_DIR"/}"
  REL_NO_EXT="${REL%.*}"
  OUT_SUBDIR="$(dirname "$OUT_DIR/$REL_NO_EXT")"
  BASENAME="$(basename "$REL_NO_EXT")"
  mkdir -p "$OUT_SUBDIR"

  PNG_OUT="$OUT_SUBDIR/$BASENAME.png"
  JSON_OUT="$OUT_SUBDIR/$BASENAME.json"

  echo "[Aseprite] $REL -> assets/sprites/${REL_NO_EXT}.{png,json}"
  "$ASEPRITE" -b "$FILE" \
    --sheet "$PNG_OUT" \
    --data "$JSON_OUT" \
    --format json-array \
    --sheet-type horizontal \
    --list-tags \
    --list-layers \
    --list-slices \
    --filename-format "{title}_{tag}_{frame}"

  COUNT=$((COUNT + 1))
done

echo "Exported $COUNT Aseprite file(s) to $OUT_DIR."

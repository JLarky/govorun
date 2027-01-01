#!/bin/sh
# Create the project venv that the `tts` binary shells out to, with edge-tts pinned.
# Usage: scripts/setup.sh [VENV_DIR]   (default: .venv next to this repo's tts binary)
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
VENV=${1:-"$ROOT/.venv"}
PY=${PYTHON:-python3}

command -v "$PY" >/dev/null 2>&1 || { echo "setup: $PY not found; install Python 3.9+" >&2; exit 1; }
"$PY" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)' \
  || { echo "setup: edge-tts needs Python 3.9+" >&2; exit 1; }
"$PY" -c 'import venv, ensurepip' 2>/dev/null \
  || { echo "setup: Python venv support missing (Debian/Ubuntu: sudo apt install python3-venv)" >&2; exit 1; }

[ -x "$VENV/bin/python" ] || "$PY" -m venv "$VENV"
"$VENV/bin/python" -m pip install --quiet --disable-pip-version-check -r "$ROOT/requirements.txt"
echo "edge-tts $("$VENV/bin/python" -c 'import edge_tts; print(edge_tts.__version__)') installed in $VENV"

if command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg found: --format other than mp3 is available"
else
  echo "ffmpeg not found: only --format mp3 will work (install ffmpeg for wav/ogg/opus/flac/aac/m4a)"
fi
[ "$VENV" = "$ROOT/.venv" ] || echo "non-default venv: run tts with GOVORUN_VENV=$VENV"

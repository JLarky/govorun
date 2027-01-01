#!/bin/sh
# Records how the real edge-tts and Microsoft Edge TTS behave into tests/fixtures/, which the
# offline fake in tests/fake-venv replays. Rerun it when that behaviour changes: after bumping
# edge-tts in requirements.txt, or when `TTS_LIVE=1 tests/cli.sh` fails while the default run
# passes. Then run tests/cli.sh and review `git diff tests/fixtures`.
#
# Usage: tests/record.sh [path/to/tts]   (default: ./tts)
# Needs internet access, the real venv (scripts/setup.sh, or REAL_VENV=DIR) and ffprobe.
# Writes nothing unless every recording succeeds. Only the last stderr line of each failure is
# kept, so no local paths from Python tracebacks end up in the fixtures.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN=$(cd "$(dirname "${1:-./tts}")" && pwd)/$(basename "${1:-./tts}")
VENV=${REAL_VENV:-$ROOT/.venv}
EDGE=$VENV/bin/edge-tts
PY=$VENV/bin/python
OUT=$ROOT/tests/fixtures

die() { echo "record: $*" >&2; exit 1; }
[ -x "$BIN" ] || die "binary not found: $BIN (run 'blood build -o tts' first)"
[ -x "$EDGE" ] || die "edge-tts not found at $EDGE (run scripts/setup.sh, or set REAL_VENV)"
command -v ffprobe >/dev/null 2>&1 || die "ffprobe not found: install ffmpeg"

NEW=$(mktemp -d "${TMPDIR:-/tmp}/tts-record.XXXXXX")
trap 'rm -rf "$NEW"' EXIT

last_line() { awk 'NF { l = $0 } END { print l }' "$1"; }
stream_field() { ffprobe -v error -select_streams a:0 -show_entries "stream=$2" -of csv=p=0 "$1"; }
format_field() { ffprobe -v error -show_entries "format=$2" -of csv=p=0 "$1"; }
# q VALUE: VALUE as a single-quoted shell word
q() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

echo "recording with $("$PY" -c 'import edge_tts; print("edge-tts " + edge_tts.__version__)') ..."
VERSION=$("$PY" -c 'import edge_tts; print(edge_tts.__version__)')

# 1. The voice catalog, listed by the binary's own code (through the fake python's record mode).
FAKE_RECORD_TO="$NEW/edge-voices.tsv" REAL_VENV="$VENV" GOVORUN_VENV="$ROOT/tests/fake-venv" \
  "$BIN" voices > /dev/null || die "listing voices failed"
rows=$(wc -l < "$NEW/edge-voices.tsv")
[ "$rows" -gt 100 ] || die "the voice list has only $rows rows"
echo "  catalog: $rows voices"

# 2. A good call: exit code, output on stdout/stderr, and the audio's shape.
SAMPLE="The quick brown fox jumps over the lazy dog near the quiet river bank."
SAMPLE2="Govorun turns text into speech. It reads every sentence aloud."
printf '%s' "$SAMPLE" > "$NEW/ok.txt"
"$EDGE" --file "$NEW/ok.txt" --voice en-US-EmmaMultilingualNeural --rate=+0% --no-progress \
  --write-media "$NEW/ok.mp3" > "$NEW/ok.out" 2> "$NEW/ok.err" || die "a good call failed: $(last_line "$NEW/ok.err")"
[ "$(format_field "$NEW/ok.mp3" format_name)" = mp3 ] || die "a good call did not write MP3"
[ ! -s "$NEW/ok.out" ] && [ ! -s "$NEW/ok.err" ] || die "a good call now prints output; teach tests/fake-venv/bin/edge-tts to do the same"
words=$(printf '%s' "$SAMPLE" | wc -w)
duration=$(format_field "$NEW/ok.mp3" duration)
SECONDS_PER_WORD=$(awk -v d="$duration" -v w="$words" 'BEGIN { printf "%.3f", d / w }')
SAMPLE_RATE=$(stream_field "$NEW/ok.mp3" sample_rate)
CHANNELS=$(stream_field "$NEW/ok.mp3" channels)
BIT_RATE=$(stream_field "$NEW/ok.mp3" bit_rate)
ID3=no
[ "$(head -c 3 "$NEW/ok.mp3")" = ID3 ] && ID3=yes
# Speed scaling: the fake assumes duration / (1 + rate); check that still holds roughly.
"$EDGE" --file "$NEW/ok.txt" --voice en-US-EmmaMultilingualNeural --rate=+50% --no-progress \
  --write-media "$NEW/fast.mp3" 2> "$NEW/fast.err" || die "a +50% call failed: $(last_line "$NEW/fast.err")"
ratio=$(awk -v a="$duration" -v b="$(format_field "$NEW/fast.mp3" duration)" 'BEGIN { printf "%.2f", a / b }')
awk -v r="$ratio" 'BEGIN { exit !(r > 1.2 && r < 1.8) }' || die "--rate=+50% made audio $ratio times shorter, not ~1.5; update the fake's timing"
# Sentence timings: --write-subtitles writes SRT with one cue per sentence, which the binary's
# parse_srt reads and the fake imitates (starting at the recorded first offset).
printf '%s' "$SAMPLE2" > "$NEW/two.txt"
"$EDGE" --file "$NEW/two.txt" --voice en-US-EmmaMultilingualNeural --rate=+0% --no-progress \
  --write-media "$NEW/two.mp3" --write-subtitles "$NEW/two.srt" 2> "$NEW/two.err" || die "a call with subtitles failed: $(last_line "$NEW/two.err")"
cues=$(grep -cE '^[0-9]{2}:[0-9]{2}:[0-9]{2},[0-9]{3} --> [0-9]{2}:[0-9]{2}:[0-9]{2},[0-9]{3}$' "$NEW/two.srt" || true)
[ "$cues" -eq 2 ] || die "subtitles for two sentences have $cues cues, not 2; update parse_srt and the fake: $(cat "$NEW/two.srt")"
grep -qxF "${SAMPLE2#*. }" "$NEW/two.srt" || die "subtitles no longer hold one sentence per cue: $(cat "$NEW/two.srt")"
SRT_FIRST_MS=$(awk -F'[:, ]' '/-->/ { print (($1 * 60 + $2) * 60 + $3) * 1000 + $4; exit }' "$NEW/two.srt")
# Streaming: without --write-media, stdout is the MP3.
"$EDGE" --file "$NEW/ok.txt" --voice en-US-EmmaMultilingualNeural --rate=+0% --no-progress \
  > "$NEW/stream.mp3" 2> "$NEW/stream.err" || die "a streaming call failed: $(last_line "$NEW/stream.err")"
[ "$(format_field "$NEW/stream.mp3" format_name)" = mp3 ] && [ ! -s "$NEW/stream.err" ] || die "streaming no longer gives clean MP3 on stdout"
echo "  subtitles: $cues cues for two sentences, first at ${SRT_FIRST_MS} ms"
echo "  good call: ${SAMPLE_RATE} Hz, ${CHANNELS} channel(s), ${BIT_RATE} bit/s, ID3 $ID3, ${SECONDS_PER_WORD} s/word, +50% is ${ratio}x shorter"

# 3. A well-formed voice Edge does not have.
printf 'hi' > "$NEW/hi.txt"
set +e
"$EDGE" --file "$NEW/hi.txt" --voice en-US-NopeNeural --rate=+0% --no-progress \
  --write-media "$NEW/unknown.mp3" > "$NEW/unknown.out" 2> "$NEW/unknown.err"
UNKNOWN_EXIT=$?
set -e
[ "$UNKNOWN_EXIT" -ne 0 ] || die "an unknown voice now succeeds"
UNKNOWN_STDERR=$(last_line "$NEW/unknown.err")
UNKNOWN_MEDIA=none
[ -e "$NEW/unknown.mp3" ] && UNKNOWN_MEDIA=$(wc -c < "$NEW/unknown.mp3" | tr -d ' ')
echo "  unknown voice: exit $UNKNOWN_EXIT, media file: $UNKNOWN_MEDIA, stderr: $UNKNOWN_STDERR"

# 4. A malformed voice name, and the pattern edge-tts checks names against.
set +e
"$EDGE" --file "$NEW/hi.txt" --voice garbage --rate=+0% --no-progress > "$NEW/bad.out" 2> "$NEW/bad.err"
INVALID_EXIT=$?
set -e
[ "$INVALID_EXIT" -ne 0 ] || die "a malformed voice now succeeds"
INVALID_STDERR=$(last_line "$NEW/bad.err" | sed 's/garbage/@VOICE@/g')
case $INVALID_STDERR in *@VOICE@*) ;; *) die "the malformed-voice error no longer names the voice: $INVALID_STDERR" ;; esac
PATTERN=$("$PY" - <<'PY'
import ast, inspect, sys
import edge_tts.config as config
for node in ast.walk(ast.parse(inspect.getsource(config))):
    if (isinstance(node, ast.Call) and getattr(node.func, "attr", "") == "fullmatch"
            and len(node.args) == 2 and ast.unparse(node.args[1]) == "self.voice"
            and isinstance(node.args[0], ast.Constant)):
        print(node.args[0].value)
        break
else:
    sys.exit("voice pattern not found in edge_tts/config.py")
PY
) || die "could not read edge-tts's voice pattern"
# Python regex to POSIX ERE for grep -Ex: drop the anchors and non-capturing markers.
VOICE_ERE=$(printf '%s' "$PATTERN" | sed 's/^\^//; s/\$$//; s/(?:/(/g')
printf 'en-US-EmmaMultilingualNeural' | grep -Eqx "$VOICE_ERE" || die "voice pattern '$VOICE_ERE' rejects a real voice"
! printf 'garbage' | grep -Eqx "$VOICE_ERE" || die "voice pattern '$VOICE_ERE' accepts 'garbage'"
echo "  malformed voice: exit $INVALID_EXIT, stderr: $INVALID_STDERR"
echo "  voice pattern: $VOICE_ERE"

{
  echo "# Recorded by tests/record.sh from the real edge-tts and Microsoft Edge TTS; replayed by"
  echo "# tests/fake-venv/bin/edge-tts. Do not edit by hand: rerun tests/record.sh."
  echo "EDGE_TTS_VERSION=$(q "$VERSION")"
  echo "VOICE_ERE=$(q "$VOICE_ERE")"
  echo "INVALID_EXIT=$INVALID_EXIT"
  echo "INVALID_STDERR=$(q "$INVALID_STDERR")"
  echo "UNKNOWN_EXIT=$UNKNOWN_EXIT"
  echo "UNKNOWN_STDERR=$(q "$UNKNOWN_STDERR")"
  echo "UNKNOWN_MEDIA=$UNKNOWN_MEDIA"
  echo "SAMPLE_RATE=$SAMPLE_RATE"
  echo "CHANNELS=$CHANNELS"
  echo "BIT_RATE=$BIT_RATE"
  echo "ID3=$ID3"
  echo "SECONDS_PER_WORD=$SECONDS_PER_WORD"
  echo "SRT_FIRST_MS=$SRT_FIRST_MS"
} > "$NEW/edge-tts.env"

mkdir -p "$OUT"
mv "$NEW/edge-voices.tsv" "$OUT/edge-voices.tsv"
mv "$NEW/edge-tts.env" "$OUT/edge-tts.env"
echo "wrote tests/fixtures/edge-voices.tsv and tests/fixtures/edge-tts.env"
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  git -C "$ROOT" diff --stat -- tests/fixtures
  git -C "$ROOT" status --short -- tests/fixtures
fi
echo "next: tests/cli.sh $BIN"

#!/bin/sh
# End-to-end tests for the built tts binary (exit codes, messages, real audio files).
# Usage: tests/cli.sh [path/to/tts]   (default: ./tts, built by `blood build -o tts`)
#
# Needs ffmpeg/ffprobe, and no network: the engine checks run against tests/fake-venv, an
# offline stand-in for edge-tts that replays what tests/record.sh recorded from the real one
# (tests/fixtures/) and makes real MP3s with ffmpeg.
#
# TTS_LIVE=1 also runs the same engine checks against the real venv (scripts/setup.sh) and
# Microsoft Edge TTS. That needs internet access and takes ~15 s; Edge TTS is a free online
# service, so a live failure can be a bad connection or rate limiting: rerun before treating it
# as a regression.
set -u
BIN=$(cd "$(dirname "${1:-./tts}")" && pwd)/$(basename "${1:-./tts}")
[ -x "$BIN" ] || { echo "binary not found: $BIN (run 'blood build -o tts' first)" >&2; exit 2; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/tts-test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 2

pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

# expect NAME CODE -- ARGS...: run with stdin from /dev/null, check the exit code.
expect() {
  name=$1; want=$2; shift 3
  "$BIN" "$@" </dev/null >out.bin 2>err.txt; got=$?
  if [ "$got" -eq "$want" ]; then ok "$name"; else bad "$name (exit $got, want $want)"; cat err.txt; fi
}
err_is()    { [ "$(cat err.txt)" = "$2" ] && ok "$1" || { bad "$1 (stderr differs)"; echo "  want: $2"; echo "  got:  $(cat err.txt)"; }; }
err_has()   { grep -q -- "$2" err.txt && ok "$1" || { bad "$1 (stderr lacks: $2)"; cat err.txt; }; }
no_file()   { [ ! -e "$2" ] && ok "$1" || bad "$1 ($2 exists)"; }
out_empty() { [ ! -s out.bin ] && ok "$1" || bad "$1 (stdout not empty)"; }

# ---------------------------------------------------------------- offline
# help
expect "top-level --help exits 0" 0 -- --help
grep -q "synthesize-script" out.bin && ok "top-level help lists commands" || bad "top-level help lists commands"
grep -qx "Usage: tts \[OPTIONS\] \[COMMAND\]" out.bin && ok "top-level help names program tts" || bad "top-level help names program tts"
! grep -q govorun out.bin && ok "top-level help never says govorun" || bad "top-level help never says govorun"
expect "speak --help exits 0" 0 -- speak --help
grep -qx "Usage: tts speak \[OPTIONS\]" out.bin && ok "speak help names program tts" || bad "speak help names program tts"
expect "voices -h exits 0" 0 -- voices -h
expect "synthesize-script --help exits 0" 0 -- synthesize-script --help
expect "skill exits 0" 0 -- skill
head -2 out.bin | tr '\n' '|' | grep -qx -- '---|name: tts|' && ok "skill starts with SKILL.md front matter" || bad "skill starts with SKILL.md front matter"
grep -qxF "$(realpath "$BIN")" out.bin && ok "skill names this binary's real path" || { bad "skill names this binary's real path"; grep -n '^/' out.bin; }
expect "--version exits 0" 0 -- --version
[ "$(cat out.bin)" = "tts $(sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' "$(dirname "$BIN")/doctor.blood")" ] && ok "--version prints tts and the version" || { bad "--version prints tts and the version"; cat out.bin; }
mkdir -p "$WORK/home"
HOME="$WORK/home" "$BIN" skill --install all </dev/null >out.bin 2>err.txt
[ $? -eq 0 ] && cmp -s "$WORK/home/.claude/skills/tts/SKILL.md" "$WORK/home/.codex/skills/tts/SKILL.md" && "$BIN" skill | cmp -s - "$WORK/home/.claude/skills/tts/SKILL.md" \
  && ok "skill --install all writes the skill for Claude Code and Codex" || { bad "skill --install all writes the skill for Claude Code and Codex"; cat out.bin err.txt; }

# reference exit-code parity: validation errors exit 1 with plain messages
expect "speed 0 exits 1" 1 -- speak --text hi --speed 0 --output x.mp3
err_is "speed 0 message" "Error: --speed must be between 1 and 200"
no_file "bad speed writes no file" x.mp3
expect "speed 201 exits 1" 1 -- speak --text hi --speed 201
err_is "speed 201 message" "Error: --speed must be between 1 and 200"
expect "script speed 300 exits 1" 1 -- synthesize-script --script s --speaker A=v --output o.mp3 --speed 300
err_is "script speed message" "Error: --speed must be between 1 and 200"
expect "missing --text exits 1" 1 -- speak --output x.mp3
err_is "missing --text message" "Error: --text is required unless --text-stdin is set"
expect "top-level missing --text exits 1" 1 -- --voice default
err_is "top-level missing --text message" "Error: --text is required unless --text-stdin is set"
expect "empty text exits 1" 1 -- speak --text "   " --output x.mp3
err_is "empty text message" "Error: text is empty"
expect "empty stdin exits 1" 1 -- speak --text-stdin --output x.mp3
err_is "empty stdin message" "Error: text is empty"
no_file "empty text writes no file" x.mp3

# clap usage errors exit 2
expect "unknown subcommand exits 2" 2 -- frobnicate
err_is "unknown subcommand message" "$(printf "error: unrecognized subcommand 'frobnicate'\n\nUsage: tts [OPTIONS]\n       tts <COMMAND>\n\nFor more information, try '--help'.")"
expect "unknown flag exits 2" 2 -- speak --text hi --bogus
err_has "unknown flag error" "error: unexpected argument '--bogus' found"
err_has "unknown flag usage names tts" "Usage: tts speak \[OPTIONS\]"
expect "unknown top-level flag exits 2" 2 -- --bogus
expect "missing value exits 2" 2 -- speak --text
err_has "missing value error" "a value is required for '--text <TEXT>'"
expect "non-numeric speed exits 2" 2 -- speak --text hi --speed fast
expect "--text with --text-stdin exits 2" 2 -- speak --text a --text-stdin
expect "voices --gender X exits 2" 2 -- voices --gender X
expect "--html with --stream exits 2" 2 -- speak --text hi --html --stream
expect "script missing --speaker exits 2" 2 -- synthesize-script --script s --output d.mp3
err_has "missing --speaker usage names tts" "Usage: tts synthesize-script"
expect "script missing --script exits 2" 2 -- synthesize-script --speaker A=v --output d.mp3
expect "script missing --output exits 2" 2 -- synthesize-script --script s --speaker A=v
expect "script bad --speaker exits 2" 2 -- synthesize-script --script s --speaker Ann --output d.mp3

# other validation (exit 1, nothing written)
expect "unsupported language exits 1" 1 -- speak --text hi --language xx --output x.mp3
err_has "unsupported language message" "Error: unsupported --language 'xx'"
expect "unsupported format exits 1" 1 -- speak --text hi --format xyz --output x.xyz
err_has "unsupported format message" "Error: unsupported --format 'xyz'"
expect "voice2 without prefix2 exits 1" 1 -- speak --text hi --voice2 en-GB-OliverNeural
err_is "voice2 without prefix2 message" "Error: --voice2 and --voice-prefix2 must be given together"
PATH=/nonexistent "$BIN" speak --text hi --format wav --output x.wav </dev/null >out.bin 2>err.txt
[ $? -eq 1 ] && ok "non-mp3 without ffmpeg exits 1" || bad "non-mp3 without ffmpeg exits 1"
err_has "non-mp3 without ffmpeg message" "needs ffmpeg"
GOVORUN_VENV=/nonexistent "$BIN" speak --text hi --output x.mp3 </dev/null >out.bin 2>err.txt
[ $? -eq 1 ] && ok "missing venv exits 1" || bad "missing venv exits 1"
err_has "missing venv message" "edge-tts not found at /nonexistent/bin/edge-tts"
expect "script chunk-size 0 exits 1" 1 -- synthesize-script --script s --speaker A=v --output o.mp3 --chunk-size 0
expect "script concurrency 0 exits 1" 1 -- synthesize-script --script s --speaker A=v --output o.mp3 --concurrency 0
expect "script missing file exits 1" 1 -- synthesize-script --script nope.txt --speaker A=v --output o.mp3
err_has "script missing file message" "could not read script 'nope.txt'"
printf 'Carol: hi\n' > carol.txt
expect "script unknown speaker exits 1" 1 -- synthesize-script --script carol.txt --speaker Ann=default --output o.mp3
err_has "script unknown speaker message" "unknown speaker 'Carol'"
no_file "failed script writes no file" o.mp3
no_file "no stray files" x.mp3
[ -z "$(ls -A "${TMPDIR:-/tmp}" 2>/dev/null | grep '^tts-[0-9]')" ] && ok "no leftover temp dirs" || bad "no leftover temp dirs"

# ---------------------------------------------------------------- engine
command -v ffprobe >/dev/null 2>&1 || { echo "ffprobe not found: install ffmpeg" >&2; exit 2; }
dur() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1" 2>/dev/null; }
fmt() { ffprobe -v error -show_entries format=format_name -of csv=p=0 "$1" 2>/dev/null; }
# valid_mp3 NAME FILE: non-empty, ffprobe reads it as mp3, duration > 0
valid_mp3() {
  d=$(dur "$2")
  if [ -s "$2" ] && [ "$(fmt "$2")" = mp3 ] && awk -v d="${d:-0}" 'BEGIN { exit !(d > 0) }'; then
    ok "$1 (${d}s)"
  else
    bad "$1 (size $(wc -c < "$2" 2>/dev/null), format '$(fmt "$2")', duration '$d')"; cat err.txt
  fi
}
longer() { awk -v a="$(dur "$2")" -v b="$(dur "$3")" 'BEGIN { exit !(a > b) }' && ok "$1 ($(dur "$2")s > $(dur "$3")s)" || bad "$1 ($(dur "$2")s vs $(dur "$3")s)"; }

# engine_checks: the same checks for the fake and the live engine (GOVORUN_VENV picks it).
engine_checks() {
  rm -f ./*.mp3 ./*.wav
  T="The quick brown fox jumps over the lazy dog near the quiet river bank."
  # Speech.Edge and Transcoder.Ffmpeg against an edge-tts CLI and ffmpeg: arguments, temp files,
  # exit codes, stderr, concurrency. Output routing, voice choice, failure messages, dialogue
  # and script assembly are tested in-process in app_tests.blood.

  expect "speak --output exits 0" 0 -- speak --text "Hello from govorun." --output en.mp3
  valid_mp3 "speak writes a valid MP3" en.mp3
  expect "russian exits 0" 0 -- speak --text "Привет! Это говорун, он говорит по-русски." --language ru --output ru.mp3
  valid_mp3 "--language ru writes a valid MP3" ru.mp3

  expect "speed 100 exits 0" 0 -- speak --text "$T" --output s100.mp3
  expect "speed 150 exits 0" 0 -- speak --text "$T" --speed 150 --output s150.mp3
  longer "speed 150 is shorter than speed 100" s100.mp3 s150.mp3

  expect "--stream exits 0" 0 -- speak --text "Streaming to standard output." --stream
  cp out.bin stream.mp3
  valid_mp3 "--stream stdout is a valid MP3" stream.mp3
  [ ! -s err.txt ] && ok "--stream prints nothing on stderr" || bad "--stream prints nothing on stderr"

  expect "--format wav exits 0" 0 -- speak --text "Wave file." --format wav --output w.wav
  [ "$(fmt w.wav)" = wav ] && ok "--format wav is a WAV file" || bad "--format wav is a WAV file"

  # --html: one self-contained page; its embedded audio must be the real, playable MP3, and
  # every sentence must be placed inside it, in order
  expect "--html exits 0" 0 -- speak --text "Hello <html> page. It has two sentences." --html
  [ -s tts-output.html ] && head -1 tts-output.html | grep -qx '<!DOCTYPE html>' && ok "--html writes ./tts-output.html" || bad "--html writes ./tts-output.html"
  sed -n "s/.*src='data:audio\/mpeg;base64,\([^']*\)'.*/\1/p" tts-output.html | base64 -d > from-html.mp3 2>/dev/null
  valid_mp3 "--html embeds a valid MP3" from-html.mp3
  grep -q 'Hello &lt;html&gt; page.' tts-output.html && ok "--html escapes the text" || bad "--html escapes the text"
  ! grep -Eq "(src|href)=['\"]https?:" tts-output.html && ok "--html page loads nothing from the network" || bad "--html page loads nothing from the network"
  marks=$(grep -o "<span class='s' data-t='[0-9.]*'" tts-output.html | sed "s/.*data-t='//; s/'//" | tr '\n' ' ')
  length=$(ffprobe -v error -show_entries format=duration -of csv=p=0 from-html.mp3 2>/dev/null)
  echo "$marks" | awk -v len="${length:-0}" '{ exit !(NF == 2 && $1 < 1 && $2 > $1 + 0.5 && $2 < len - 0.3) }' \
    && ok "--html places both sentences inside the audio, in order" || bad "--html places both sentences inside the audio, in order (marks: $marks, audio ${length}s)"
  rm -f tts-output.html from-html.mp3

  # how edge-tts fails, which explain_failure relies on (live, the unknown voice takes ~5 s:
  # edge-tts waits for Edge to close the connection)
  expect "bad voice exits 1" 1 -- speak --text hi --voice en-US-NopeNeural --output badvoice.mp3
  err_has "bad voice message" "Error: unsupported voice 'en-US-NopeNeural': not in the Edge TTS voice list"
  no_file "bad voice writes no file" badvoice.mp3
  expect "malformed voice exits 1" 1 -- speak --text hi --voice garbage --stream
  err_has "malformed voice message" "not an Edge TTS voice name"
  out_empty "malformed voice writes nothing on stdout"

  # the catalog, as parsed from edge-tts's voice list
  expect "voices exits 0" 0 -- voices
  cp out.bin catalog.txt
  [ "$(wc -l < catalog.txt)" -gt 100 ] && ok "voices lists the real catalog ($(wc -l < catalog.txt) rows)" || bad "voices lists the real catalog"
  [ "$(awk -F'\t' '{print NF}' catalog.txt | sort -u)" = "6" ] && ok "voices rows have 6 tab-separated columns" || bad "voices rows have 6 tab-separated columns"
  expect "voices --search emma exits 0" 0 -- voices --search emma
  grep -q "^en-US-EmmaMultilingualNeural	" out.bin && ok "voices --search finds Emma" || bad "voices --search finds Emma"
  # every --language default voice must exist in the live catalog
  missing=""
  for v in $(grep -o '"[a-z][a-z]-[A-Z][A-Z]-[A-Za-z]*Neural"' "$(dirname "$BIN")/text.blood" 2>/dev/null | tr -d '"' | sort -u); do
    grep -q "^$v	" catalog.txt || missing="$missing $v"
  done
  [ -z "$missing" ] && ok "every language default voice is in the catalog" || bad "language voices missing from catalog:$missing"

  # concurrent edge-tts processes, joined into one playable file
  printf 'Ann: Hello Bob. This is a longer line with a few sentences, so it gets chunked.\nBob: Hi Ann! Nice to hear from you today.\n' > script.txt
  expect "synthesize-script exits 0" 0 -- synthesize-script --script script.txt --speaker Ann=default --speaker Bob=en-GB-OliverNeural --output script.mp3 --chunk-size 40 --concurrency 2
  valid_mp3 "synthesize-script writes a valid MP3" script.mp3
  longer "two-speaker script is longer than a single line" script.mp3 en.mp3
}

SRC=$(dirname "$BIN")
echo "# engine: offline fake (tests/fake-venv)"
export GOVORUN_VENV="$SRC/tests/fake-venv"
[ -x "$GOVORUN_VENV/bin/edge-tts" ] || { echo "fake venv not found at $GOVORUN_VENV (run from the checkout)" >&2; exit 2; }
pinned=$(sed -n 's/^edge-tts==//p' "$SRC/requirements.txt")
recorded=$(. "$GOVORUN_VENV/../fixtures/edge-tts.env" && echo "$EDGE_TTS_VERSION")
[ "$pinned" = "$recorded" ] && ok "fixtures recorded with the pinned edge-tts $pinned" || bad "fixtures recorded with edge-tts $recorded but requirements.txt pins $pinned: rerun tests/record.sh"
engine_checks

# fake-only: what the live service can't be made to do on demand
export FAKE_EDGE_LOG="$WORK/edge.log"
: > "$FAKE_EDGE_LOG"
expect "speed and voice reach edge-tts" 0 -- speak --text "Rate check." --voice en-GB-OliverNeural --speed 150 --output r.mp3
[ "$(cat "$FAKE_EDGE_LOG")" = "$(printf 'en-GB-OliverNeural\t+50%%\tRate check.')" ] && ok "edge-tts got --voice en-GB-OliverNeural --rate=+50%" || { bad "edge-tts arguments"; cat "$FAKE_EDGE_LOG"; }
expect "a hung edge-tts times out" 1 -- speak --text "wait [hang]" --timeout-secs 1 --output hang.mp3
err_is "timeout message" "Error: edge-tts timed out after 1s (voice 'en-US-EmmaMultilingualNeural'); raise --timeout-secs or try again"
no_file "timeout writes no file" hang.mp3
unset FAKE_EDGE_LOG
# installed layout: a copied binary with no .venv beside it finds edge-tts on PATH
mkdir -p "$WORK/app" && cp "$BIN" "$WORK/app/tts"
(unset GOVORUN_VENV; PATH="$SRC/tests/fake-venv/bin:$PATH" HOME="$WORK/home" "$WORK/app/tts" doctor </dev/null >out.bin 2>err.txt)
grep -q "^note  agent skill for claude is outdated (rerun tts skill --install claude)" out.bin \
  && ok "doctor notices a skill installed for another path" || { bad "doctor notices a skill installed for another path"; cat out.bin; }
HOME="$WORK/home" "$WORK/app/tts" skill --install claude >/dev/null
(unset GOVORUN_VENV; PATH="$SRC/tests/fake-venv/bin:$PATH" HOME="$WORK/home" "$WORK/app/tts" doctor </dev/null >out.bin 2>err.txt)
[ $? -eq 0 ] && grep -q "^ok    edge-tts .* (found via PATH)$" out.bin && grep -q "^ok    agent skill for claude is up to date" out.bin \
  && ok "doctor finds edge-tts on PATH and the installed skill" || { bad "doctor finds edge-tts on PATH and the installed skill"; cat out.bin err.txt; }
(unset GOVORUN_VENV; PATH="$SRC/tests/fake-venv/bin:$PATH" "$WORK/app/tts" voices </dev/null >out.bin 2>err.txt)
[ $? -eq 0 ] && [ "$(wc -l < out.bin)" -gt 100 ] && ok "voices works with edge-tts from PATH" || { bad "voices works with edge-tts from PATH"; cat err.txt; }
(unset GOVORUN_VENV; PATH=/usr/bin:/bin HOME="$WORK/home" "$WORK/app/tts" doctor </dev/null >out.bin 2>err.txt)
[ $? -eq 1 ] && grep -q "^FAIL  edge-tts not found" out.bin && grep -q "uv tool install edge-tts==" out.bin \
  && ok "doctor fails and says how to install edge-tts when it is missing" || { bad "doctor fails and says how to install edge-tts when it is missing"; cat out.bin; }
[ -z "$(ls -A "${TMPDIR:-/tmp}" 2>/dev/null | grep '^tts-[0-9]')" ] && ok "no leftover temp dirs after engine runs" || bad "no leftover temp dirs after engine runs"

if [ "${TTS_LIVE:-}" = 1 ]; then
  echo "# engine: live Microsoft Edge TTS (TTS_LIVE=1)"
  export GOVORUN_VENV="$SRC/.venv"
  [ -x "$GOVORUN_VENV/bin/edge-tts" ] || { echo "real venv not found at $GOVORUN_VENV (run scripts/setup.sh)" >&2; exit 2; }
  engine_checks
else
  echo "# engine: live run skipped (set TTS_LIVE=1 to also check the real Edge TTS)"
fi

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]

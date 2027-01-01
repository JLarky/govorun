#!/bin/sh
# End-to-end tests for the built tts binary (exit codes, messages, real audio).
# Usage: tests/cli.sh [path/to/tts]   (default: ./tts, built by `blood build -o tts`)
#
# The "network" section calls Microsoft Edge TTS through edge-tts and needs internet access,
# the project venv (scripts/setup.sh) and ffprobe. Set TTS_SKIP_NETWORK=1 to run only the
# offline checks. Edge TTS is a free online service: a network check can fail on a bad
# connection or rate limiting; rerun before treating such a failure as a regression.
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

# ---------------------------------------------------------------- network
if [ "${TTS_SKIP_NETWORK:-}" = 1 ]; then
  echo "skipping network checks (TTS_SKIP_NETWORK=1)"
else
  command -v ffprobe >/dev/null 2>&1 || { echo "ffprobe not found: install ffmpeg or set TTS_SKIP_NETWORK=1" >&2; exit 2; }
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
  T="The quick brown fox jumps over the lazy dog near the quiet river bank."

  echo "stale" > en.mp3
  expect "speak --output exits 0" 0 -- speak --text "Hello from govorun." --output en.mp3
  valid_mp3 "speak writes a valid MP3" en.mp3
  out_empty "speak --output prints nothing on stdout"
  expect "top-level speak exits 0" 0 -- --text "Top level." --output top.mp3
  valid_mp3 "top-level speak writes a valid MP3" top.mp3
  expect "speak default output exits 0" 0 -- speak --text "Default path."
  valid_mp3 "default output is ./tts-output.mp3" tts-output.mp3

  echo "Reading from standard input." | "$BIN" speak --text-stdin --output stdin.mp3 >out.bin 2>err.txt
  [ $? -eq 0 ] && ok "--text-stdin exits 0" || { bad "--text-stdin exits 0"; cat err.txt; }
  valid_mp3 "--text-stdin writes a valid MP3" stdin.mp3

  expect "russian exits 0" 0 -- speak --text "Привет! Это говорун, он говорит по-русски." --language ru --output ru.mp3
  valid_mp3 "--language ru writes a valid MP3" ru.mp3

  expect "speed 100 exits 0" 0 -- speak --text "$T" --output s100.mp3
  expect "speed 150 exits 0" 0 -- speak --text "$T" --speed 150 --output s150.mp3
  longer "speed 150 is shorter than speed 100" s100.mp3 s150.mp3

  expect "--stream exits 0" 0 -- speak --text "Streaming to standard output." --stream
  cp out.bin stream.mp3
  valid_mp3 "--stream stdout is a valid MP3" stream.mp3
  [ ! -s err.txt ] && ok "--stream prints nothing on stderr" || bad "--stream prints nothing on stderr"
  no_file "--stream writes no file" tts-output-stream.mp3
  expect "--buffered-stdout exits 0" 0 -- speak --text "Buffered output." --buffered-stdout
  cp out.bin buffered.mp3
  valid_mp3 "--buffered-stdout stdout is a valid MP3" buffered.mp3

  expect "--format wav exits 0" 0 -- speak --text "Wave file." --format wav --output w.wav
  [ "$(fmt w.wav)" = wav ] && ok "--format wav is a WAV file" || bad "--format wav is a WAV file"

  expect "bad voice exits 1" 1 -- speak --text hi --voice en-US-NopeNeural --output badvoice.mp3
  err_has "bad voice message" "Error: unsupported voice 'en-US-NopeNeural'"
  no_file "bad voice writes no file" badvoice.mp3
  expect "malformed voice exits 1" 1 -- speak --text hi --voice garbage --stream
  out_empty "malformed voice writes nothing on stdout"

  printf 'Speaker 1: Hello, how are you?\nSpeaker 2: I am fine, thank you.\n' > dialog.txt
  "$BIN" speak --text-stdin --voice2 en-GB-OliverNeural --voice-prefix "Speaker 1: " --voice-prefix2 "Speaker 2: " --output dialog.mp3 < dialog.txt >out.bin 2>err.txt
  [ $? -eq 0 ] && ok "two-voice speak exits 0" || { bad "two-voice speak exits 0"; cat err.txt; }
  valid_mp3 "two-voice speak writes a valid MP3" dialog.mp3

  expect "voices exits 0" 0 -- voices
  [ "$(wc -l < out.bin)" -gt 100 ] && ok "voices lists the real catalog ($(wc -l < out.bin) rows)" || bad "voices lists the real catalog"
  [ "$(awk -F'\t' '{print NF}' out.bin | sort -u)" = "6" ] && ok "voices rows have 6 tab-separated columns" || bad "voices rows have 6 tab-separated columns"
  expect "voices --search emma exits 0" 0 -- voices --search emma
  grep -q "^en-US-EmmaMultilingualNeural	" out.bin && ok "voices --search finds Emma" || bad "voices --search finds Emma"
  expect "voices --gender F" 0 -- voices --gender F
  [ "$(cut -f2 out.bin | sort -u)" = "F" ] && ok "--gender F keeps only F" || bad "--gender F keeps only F"
  expect "voices --accent GB --gender M" 0 -- voices --accent GB --gender M
  [ -s out.bin ] && ! cut -f3 out.bin | grep -qv -- '-GB$' && grep -q '^en-GB-OliverNeural	' out.bin && ok "--accent GB keeps region GB" || bad "--accent GB keeps region GB"
  expect "voices --tone warm" 0 -- voices --tone warm
  [ -s out.bin ] && ! cut -f5 out.bin | grep -qv Warm && ok "--tone warm keeps Warm voices" || bad "--tone warm keeps Warm voices"
  expect "voices --new-picks-only" 0 -- voices --new-picks-only
  [ -s out.bin ] && [ "$(cut -f6 out.bin | sort -u)" = "new" ] && ok "--new-picks-only keeps new picks" || bad "--new-picks-only keeps new picks"
  # every --language default voice must exist in the live catalog
  "$BIN" voices > catalog.txt 2>err.txt
  missing=""
  for v in $(grep -o '"[a-z][a-z]-[A-Z][A-Z]-[A-Za-z]*Neural"' "$(dirname "$BIN")/text.blood" 2>/dev/null | tr -d '"' | sort -u); do
    grep -q "^$v	" catalog.txt || missing="$missing $v"
  done
  [ -z "$missing" ] && ok "every language default voice is in the catalog" || bad "language voices missing from catalog:$missing"

  printf 'Ann: Hello Bob. This is a longer line with a few sentences, so it gets chunked.\nBob: Hi Ann! Nice to hear from you today.\n' > script.txt
  expect "synthesize-script exits 0" 0 -- synthesize-script --script script.txt --speaker Ann=default --speaker Bob=en-GB-OliverNeural --output script.mp3 --chunk-size 40 --concurrency 2
  valid_mp3 "synthesize-script writes a valid MP3" script.mp3
  printf 'Ann: Hello Bob.\n' > one.txt
  expect "synthesize-script single line exits 0" 0 -- synthesize-script --script one.txt --speaker Ann=default --output one.mp3
  longer "two-speaker script is longer than a single line" script.mp3 one.mp3
fi

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]

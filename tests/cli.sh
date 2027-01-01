#!/bin/sh
# End-to-end tests for the built tts binary (exit codes, files, stdin/stdout).
# Usage: tests/cli.sh [path/to/tts]   (default: ./tts, built by `blood build -o tts`)
set -u
BIN=$(cd "$(dirname "${1:-./tts}")" && pwd)/$(basename "${1:-./tts}")
[ -x "$BIN" ] || { echo "binary not found: $BIN (run 'blood build -o tts' first)" >&2; exit 2; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/tts-test.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 2

pass=0; fail=0
ok()  { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }

# expect NAME CODE -- ARGS...: run with stdin from /dev/null, check exit code.
expect() {
  name=$1; want=$2; shift 3
  "$BIN" "$@" </dev/null >out.txt 2>err.txt; got=$?
  if [ "$got" -eq "$want" ]; then ok "$name"; else bad "$name (exit $got, want $want)"; cat err.txt; fi
}
zero_file() { [ -f "$2" ] && [ ! -s "$2" ] && ok "$1" || bad "$1 ($2 missing or non-empty)"; }
err_has()   { grep -q -- "$2" err.txt && ok "$1" || { bad "$1 (stderr lacks: $2)"; cat err.txt; }; }

# help
expect "top-level --help exits 0" 0 -- --help
grep -q "synthesize-script" out.txt && ok "top-level help lists commands" || bad "top-level help lists commands"
grep -qx "Usage: tts \[OPTIONS\] \[COMMAND\]" out.txt && ok "top-level help names program tts" || bad "top-level help names program tts"
! grep -q govorun out.txt && ok "top-level help never says govorun" || bad "top-level help never says govorun"
expect "speak --help exits 0" 0 -- speak --help
grep -qx "Usage: tts speak \[OPTIONS\]" out.txt && ok "speak help names program tts" || bad "speak help names program tts"
expect "voices -h exits 0" 0 -- voices -h
expect "synthesize-script --help exits 0" 0 -- synthesize-script --help

# speak creates a 0-byte file
echo "stale bytes" > out.mp3
expect "speak --output exits 0" 0 -- speak --text "hello" --output out.mp3
zero_file "speak truncates --output to 0 bytes" out.mp3
expect "top-level speak (no subcommand) exits 0" 0 -- --text "hello" --output top.wav --format wav
zero_file "top-level speak creates 0-byte file" top.wav

# default output path
expect "speak without --output exits 0" 0 -- speak --text "hi" --format ogg
zero_file "speak default output is tts-output.<format>" tts-output.ogg

# --text-stdin
echo "from stdin" | "$BIN" speak --text-stdin --output stdin.mp3 >out.txt 2>err.txt
[ $? -eq 0 ] && ok "--text-stdin exits 0" || { bad "--text-stdin exits 0"; cat err.txt; }
zero_file "--text-stdin creates 0-byte file" stdin.mp3
expect "--text-stdin with empty stdin fails" 2 -- speak --text-stdin --output e.mp3

# --stream / --buffered-stdout: 0 bytes to stdout, no file
expect "--stream exits 0" 0 -- speak --text "hi" --stream
[ ! -s out.txt ] && ok "--stream writes 0 bytes to stdout" || bad "--stream writes 0 bytes to stdout"
[ ! -e tts-output.mp3 ] && ok "--stream creates no file" || bad "--stream creates no file"
expect "--buffered-stdout exits 0" 0 -- speak --text "hi" --buffered-stdout
[ ! -s out.txt ] && ok "--buffered-stdout writes 0 bytes to stdout" || bad "--buffered-stdout writes 0 bytes to stdout"

# failures
expect "speed 0 fails" 2 -- speak --text hi --speed 0
err_has "speed error names range" "1..=200"
expect "speed 201 fails" 2 -- speak --text hi --speed 201
expect "speed non-number fails" 2 -- speak --text hi --speed fast
expect "speed 1 ok" 0 -- speak --text hi --speed 1 --stream
expect "speed 200 ok" 0 -- speak --text hi --speed 200 --stream
expect "unknown flag fails" 2 -- speak --text hi --bogus
err_has "unknown flag error" "unexpected argument '--bogus'"
err_has "error usage names program tts" "Usage: tts speak \[OPTIONS\]"
expect "unknown top-level flag fails" 2 -- --bogus
expect "missing value fails" 2 -- speak --text
err_has "missing value error" "a value is required for '--text <TEXT>'"
expect "missing --text fails" 2 -- speak --output x.mp3
err_has "missing --text error" "required arguments were not provided"
err_has "hand-checked error names program tts" "Usage: tts speak \[OPTIONS\]"
[ ! -e x.mp3 ] && ok "failed speak creates no file" || bad "failed speak creates no file"
expect "--text with --text-stdin fails" 2 -- speak --text a --text-stdin
expect "unknown subcommand fails" 2 -- frobnicate
expect "unwritable --output fails with 1" 1 -- speak --text hi --output no-such-dir/x.mp3
err_has "unwritable --output error" "could not write output file"

# voices
expect "voices exits 0" 0 -- voices
[ "$(wc -l < out.txt)" -eq 6 ] && ok "voices lists 6 mock rows" || bad "voices lists 6 mock rows"
[ "$(awk -F'\t' '{print NF}' out.txt | sort -u)" = "6" ] && ok "voices rows are tab-separated (6 cols)" || bad "voices rows are tab-separated"
expect "voices --gender F exits 0" 0 -- voices --gender F
[ "$(cut -f3 out.txt | sort -u)" = "F" ] && [ -s out.txt ] && ok "--gender F keeps only F" || bad "--gender F keeps only F"
expect "voices --gender M --gender N" 0 -- voices --gender M --gender N
[ "$(cut -f3 out.txt | sort -u | tr -d '\n')" = "MN" ] && ok "repeated --gender unions" || bad "repeated --gender unions"
expect "voices --search" 0 -- voices --search oliv
[ "$(cut -f1 out.txt)" = "en-gb-oliver" ] && ok "--search matches case-insensitively" || bad "--search matches case-insensitively"
expect "voices --gender X fails" 2 -- voices --gender X

# synthesize-script
printf 'Ann: hello\nBob: hi\n' > script.txt
expect "synthesize-script exits 0" 0 -- synthesize-script --script script.txt --speaker Ann=v1 --speaker Bob=v2 --output dialog.mp3
zero_file "synthesize-script creates 0-byte file" dialog.mp3
expect "synthesize-script missing --speaker fails" 2 -- synthesize-script --script script.txt --output d2.mp3
err_has "missing --speaker usage names tts" "Usage: tts synthesize-script"
expect "synthesize-script missing --script fails" 2 -- synthesize-script --speaker A=v --output d3.mp3
expect "synthesize-script missing --output fails" 2 -- synthesize-script --script script.txt --speaker A=v
expect "synthesize-script bad --speaker fails" 2 -- synthesize-script --script script.txt --speaker Ann --output d4.mp3
expect "synthesize-script missing file fails" 1 -- synthesize-script --script nope.txt --speaker A=v --output d5.mp3

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]

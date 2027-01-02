# govorun

`govorun` is a text-to-speech CLI written in [Blood](https://blood-lang.org). It copies the
command-line surface of Muse's `tts` command: the same subcommands, flag names, defaults and
ranges. The project and package are named `govorun`; the binary it builds is named **`tts`**.

Speech comes from **Microsoft Edge's online neural voices**, through the Python
[`edge-tts`](https://github.com/rany2/edge-tts) package. This is the same approach as
[JLarky/python-tts](https://github.com/JLarky/python-tts), a personal-use wrapper around
edge-tts. No API keys are needed.

## Install

Linux (x86_64, arm64) and macOS (Apple silicon):

```sh
curl -fsSL https://raw.githubusercontent.com/JLarky/govorun/master/install.sh | sh
```

[`install.sh`](install.sh) is short; read it first if you like. It:

1. downloads the `tts` binary for your platform from the latest
   [release](https://github.com/JLarky/govorun/releases), checks it against the release's
   `SHA256SUMS`, and puts it in `~/.local/bin` (no sudo);
2. installs edge-tts 7.4.3 with `uv tool install`, else `pipx`, else a venv in
   `~/.local/share/govorun` (Python 3.9+ needed for that one), unless a 7.4 release is already on
   PATH;
3. installs the agent skill for Claude Code and/or Codex if their folders exist
   (`~/.claude`, `~/.codex`);
4. runs `tts doctor`.

Settings: `TTS_VERSION=v0.1.0` pins a release, `TTS_BIN_DIR` changes the install folder,
`TTS_SKILL=all|claude|codex|none` picks agents. Rerunning updates everything in place.
Optional: `ffmpeg` for formats other than MP3.

By hand: download `tts-<os>-<arch>` and `SHA256SUMS` from the release, verify, `chmod +x`,
put it on PATH as `tts`; then `uv tool install edge-tts==7.4.3` (or `pipx install
edge-tts==7.4.3`), and `tts skill --install all`. Check with `tts doctor`.

Uninstall: `rm -r ~/.local/bin/tts ~/.claude/skills/tts ~/.codex/skills/tts`, then remove
edge-tts the way it was installed (`uv tool uninstall edge-tts`, `pipx uninstall edge-tts`, or
`rm -r ~/.local/share/govorun ~/.local/bin/edge-tts`).

## Use it in T3 Code

1. Install (above). The installer adds the skill; after moving `tts`, run
   `tts skill --install all` again, because the skill names the binary's path.
2. Use a **full-access** thread. Agents render the player by passing the page's file path to
   T3's `html_render`, which only full-access threads allow. In other threads the agent can still
   make audio and gives you the file path (or, in some harnesses, renders short clips inline).
3. Ask in plain words: "read this paragraph aloud", "make an MP3 of my reply", "a two-voice
   dialogue of this in German". The agent makes the audio with `tts ... --html` and the thread
   shows a player: play/pause, speed, download, a strip of text that follows along, and a
   **Show text** button with the whole text (click a sentence to jump there).
4. The text goes to Microsoft's online TTS service. Don't voice anything you wouldn't send there.

If the agent says `tts` fails, run `tts doctor` yourself: it checks edge-tts, ffmpeg and the
installed skill, and says how to fix each.

## Engine choice

- **Why Edge TTS:** good neural voices in 100+ locales (Russian included), free, no account or
  API key, and edge-tts is a mature, maintained client. python-tts has shown it works well for
  personal use.
- **How:** the Blood binary runs the `edge-tts` CLI from a project venv, one process per chunk,
  writing MP3s to a private temp directory. It reads the results back, checks them and
  concatenates them. govorun itself opens no network connections; edge-tts does. The Edge
  protocol is not reimplemented in Blood.
- **Boundaries:** the outside world sits behind two Blood services in `engine.blood`:
  `Speech` (voice catalog, synthesis, streaming) and `Transcoder` (MP3 to other formats). Their
  default layers, `Speech.Edge` and `Transcoder.Ffmpeg`, run edge-tts and ffmpeg. Everything
  else (validation, voice choice, chunk checks, error messages, where the audio goes) calls only
  those services plus the file system and stdio, so tests swap in in-memory layers.
- **Caveat:** Edge TTS is an unofficial use of a free Microsoft online service. It can
  rate-limit, change or break without notice, and it needs internet access. It is meant for
  personal use.

## Blood version (pinned)

| | |
|---|---|
| Blood | **0.0.29** (`blood 0.0.29 (#3a183ba2, store vintage #0a10e4f8)`), release [v0.0.29](https://github.com/anomalyco/blood/releases/tag/v0.0.29) |
| Pin | `toolchain: "0.0.29"` in `package.blood` |
| C compiler | Clang 16+ (Linux arm64 needs 18+). Set `BLOOD_CC` if `clang` is not on `PATH`, e.g. `BLOOD_CC=clang-20` |

Blood is pre-alpha and breaking changes ship often. Do not bump the pin without running
`blood rewrite --to X.Y.Z` and the tests.

Install Blood with the official installer, pinned to this version:

```sh
curl -fsSL https://blood-lang.org/install.sh -o install.sh   # read it, then:
sh install.sh --version 0.0.29
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

## Setup from a checkout (engine)

For development; users can install with `install.sh` instead (see [Install](#install)).
Requirements: Python 3.9+ with `venv` (Debian/Ubuntu: `sudo apt install python3-venv`).
Install `ffmpeg` too if you want formats other than MP3. The tests need ffmpeg (the fake
edge-tts makes its audio with it, and the checks use `ffprobe`) but not the venv, unless you run
them with `TTS_LIVE=1`.

```sh
scripts/setup.sh          # creates ./.venv and installs requirements.txt
```

`requirements.txt` pins **edge-tts 7.4.3** and its dependencies to exact versions. The `tts`
binary looks for edge-tts in this order:

1. `$GOVORUN_VENV/bin/edge-tts`, when `GOVORUN_VENV` is set (`scripts/setup.sh DIR` makes one);
2. `.venv/bin/edge-tts` **next to the binary itself** (it resolves its own path): the checkout's;
3. `edge-tts` on PATH, as `uv tool install` or `pipx` put it. The voice list runs edge-tts's
   own Python, read from the script's `#!` line (or pip's `#!/bin/sh` launcher for long paths).

`tts doctor` shows which one it found.

## Build and run

```sh
export PATH="$HOME/.blood/bin:$PATH"
# export BLOOD_CC=clang-20   # only if plain `clang` is not on PATH (use your version)
blood check               # type-check
blood lint                # lint
blood test                # unit and whole-command tests, offline, well under a second
blood build -o tts        # -> ./tts
tests/cli.sh ./tts        # end-to-end tests with a fake edge-tts, offline, ~3 s
TTS_LIVE=1 tests/cli.sh ./tts   # also run the engine checks against real Edge TTS, ~17 s
```

No test talks to the network unless you set `TTS_LIVE=1`; both suites pass inside a network
namespace with no interfaces.

How the tests are split:

- **`main_tests.blood`**: parsing, help and errors, plus the pure helpers (rate, voices,
  chunking, dialogue, script parsing, catalog filters).
- **`app_tests.blood`**: whole commands through `run(args)`, under
  `provide { std.sys.MemFs, std.sys.Stdio.Capture, Speech.Fake, Transcoder.Fake }`. They cover
  output routing (file, `--stream`, `--buffered-stdout`), stdin, voice/language/speed reaching
  the engine, dialogue and script order, conversion, and every engine failure message (unknown
  or malformed voice, timeout, empty or non-MP3 audio, engine unreachable, no ffmpeg), including
  that a failed run leaves the output file untouched. `Speech.Down` and `Transcoder.Missing`
  stand in for a dead network and a missing ffmpeg.
- **`tests/cli.sh`**: the real binary with its real layers. The first part checks exit codes
  and messages. The engine part runs `Speech.Edge` and `Transcoder.Ffmpeg` against
  `tests/fake-venv` (set through `GOVORUN_VENV`), an offline edge-tts that replays recorded
  behaviour and makes real MP3s with ffmpeg. The checks cover valid MP3 files, Russian, speed,
  streaming, WAV, bad voices, the catalog, a concurrent script, the exact edge-tts arguments and
  a hung edge-tts hitting `--timeout-secs`. `TTS_LIVE=1` repeats the engine checks against the
  real venv and Edge TTS.

### Recorded fixtures

`tests/record.sh` calls the real edge-tts and Edge TTS once and writes what the fake replays:

- `tests/fixtures/edge-voices.tsv`: the voice catalog, listed by the binary's own code.
- `tests/fixtures/edge-tts.env`: the edge-tts version; its voice-name pattern (read from the
  installed edge-tts source); exit codes and last error line for an unknown and a malformed
  voice, and whether an unknown voice leaves a file behind; and the audio's sample rate,
  channels, bit rate, ID3 use and seconds per word.

It also checks the assumptions the fake cannot record: a good call prints nothing, `--rate=+50%`
makes audio about 1.5 times shorter, and streaming gives clean MP3 on stdout. If any recording
fails it writes nothing. Only the last stderr line of each failure is kept, so no local paths
from Python tracebacks end up in the files.

Rerun it when edge-tts or the service changes: after bumping edge-tts in `requirements.txt`
(`tests/cli.sh` fails until you do), or when `TTS_LIVE=1 tests/cli.sh` fails but the default run
passes. Then rerun the tests and review the diff:

```sh
tests/record.sh ./tts     # ~10 s, needs network and the real venv
tests/cli.sh ./tts
git diff tests/fixtures
```

Use `-o tts` every time. A plain `blood build` names the binary after the package
(`./govorun`) because `package.blood` has no field for the binary's name. That binary still
prints `tts` in its help and errors, because the program name is fixed in the code
(`@cli.Command(name: "tts")`) and not taken from the file name.

If Blood's build cache under `/tmp` runs into a disk quota (`I/O errno 122`), point it at
another disk with `BLOOD_CACHE_DIR=$HOME/.cache/blood-govorun`.

```sh
./tts --text "Hello" --output hello.mp3                 # speak at top level
./tts speak --text "Hello"                              # writes ./tts-output.mp3
./tts speak --text "Привет!" --language ru --output ru.mp3
echo "Hello" | ./tts speak --text-stdin --stream > hello.mp3
./tts speak --text "Slow down" --speed 70 --format wav --output slow.wav
./tts speak --text "Hello" --html                       # writes ./tts-output.html with a player
./tts skill > ~/.claude/skills/tts/SKILL.md             # teach coding agents to use tts
./tts voices --gender F --accent GB
./tts synthesize-script --script dialog.txt \
    --speaker Ann=default --speaker Bob=en-GB-OliverNeural --output dialog.mp3
```

**Installing:** the build leaves `./tts` in the project folder and installs nothing. Many systems
already have a `tts` command (for example Coqui TTS or other speech tools), so putting this
binary in a directory on `PATH` (copy or symlink) can shadow an existing `tts`, or be shadowed by
one. Where you install it, or whether you install it at all, is your choice. `command -v tts`
shows which `tts` your shell will run. A symlink keeps the `.venv` lookup working, because `tts`
resolves its real path; a copy needs `GOVORUN_VENV`.

## Exit codes and errors

| Exit | When | Example message |
|---|---|---|
| `0` | success, or `--help` | |
| `1` | validation and runtime errors | `Error: --speed must be between 1 and 200` |
| | | `Error: --text is required unless --text-stdin is set` |
| | | `Error: text is empty` |
| | | `Error: unsupported voice 'en-US-NopeNeural': not in the Edge TTS voice list (run 'tts voices' to list them)` |
| | | `Error: unsupported --language 'xx' (supported: en, en-us, ...)` |
| `2` | clap-style usage errors: unknown flag, unknown subcommand, missing value, missing required `synthesize-script` argument, non-numeric number, invalid `--gender`, malformed `--speaker` | `error: unrecognized subcommand 'nope'` with a `Usage:` block |

On any failure no output file is written: audio is written to the output path atomically, and
only after every chunk has succeeded. With `--stream`, a failure after some audio has already
been sent leaves those bytes on stdout, so check the exit code.

## Voices and languages

`--voice default` becomes the default voice for `--language`:

| `--language` | Voice |
|---|---|
| `en`, `en-US` (default) | `en-US-EmmaMultilingualNeural` |
| `en-GB` | `en-GB-HollieNeural` |
| `en-AU` | `en-AU-NatashaNeural` |
| `en-IN` | `en-IN-NeerjaNeural` |
| `ru`, `ru-RU` | `ru-RU-SvetlanaNeural` |
| `uk` | `uk-UA-PolinaNeural` |
| `de` | `de-DE-TanjaNeural` |
| `fr` / `fr-CA` | `fr-FR-YvetteNeural` / `fr-CA-SylvieNeural` |
| `es` / `es-MX` | `es-ES-ElviraNeural` / `es-MX-DaliaNeural` |
| `it` | `it-IT-IsabellaNeural` |
| `pt`, `pt-BR` / `pt-PT` | `pt-BR-FranciscaNeural` / `pt-PT-RaquelNeural` |
| `nl`, `pl`, `cs`, `sv`, `tr` | `nl-NL-ColetteNeural`, `pl-PL-ZofiaNeural`, `cs-CZ-VlastaNeural`, `sv-SE-SofieNeural`, `tr-TR-EmelNeural` |
| `ja`, `ko` | `ja-JP-NanamiNeural`, `ko-KR-SunHiNeural` |
| `zh`, `zh-CN` / `zh-TW` | `zh-CN-XiaoxiaoNeural` / `zh-TW-HsiaoChenNeural` |
| `hi`, `ar`, `he`, `kk`, `ka` | `hi-IN-SwaraNeural`, `ar-SA-ZariyahNeural`, `he-IL-HilaNeural`, `kk-KZ-AigulNeural`, `ka-GE-EkaNeural` |

- Codes are case-insensitive and `_` works like `-`. A full locale is accepted when the table
  lists it or when its base language's voice has that locale (`ru-RU` works, `de-AT` does not).
- Any other `--language` fails with exit 1 and the list of supported codes. There is no silent
  fallback.
- Any `--voice` other than `default` is an Edge voice name (see `tts voices`) and is passed
  through unchanged. `--language` is still checked, but it does not change an explicit voice.
  The Multilingual voices can read many languages.
- An unknown or malformed voice fails with exit 1 and writes no file. govorun checks the live
  voice list when edge-tts fails, so it can tell an unknown voice apart from a network problem.
- `synthesize-script --speaker Name=default` uses the same mapping.

## Speed

`--speed` is 1–200 (default 100) and maps to edge-tts's `--rate` as `speed − 100` percent:
100 → `+0%`, 150 → `+50%`, 50 → `-50%`, 1 → `-99%`, 200 → `+100%`. A value outside 1–200 exits 1.

## Formats

| `--format` | How |
|---|---|
| `mp3` (default) | Edge's native output (24 kHz mono MP3), no conversion |
| `wav`, `ogg`, `opus`, `flac`, `aac`, `m4a` | converted from the MP3 by `ffmpeg` |

Without `ffmpeg` on `PATH`, a non-MP3 format exits 1 before any synthesis. Any other value
exits 1 with the supported list. The name is case-sensitive (`mp3`, not `MP3`).

## Output modes (`speak`)

- `--output PATH`: writes the audio file atomically. **Default output path:** without
  `--output`, `--stream` or `--buffered-stdout`, it writes `tts-output.<format>` in the current
  directory, for example `tts-output.mp3`.
- `--stream`: MP3 is passed from edge-tts straight to stdout as it arrives; nothing else goes to
  stdout. For other formats the audio is converted first and then written (buffered).
- `--buffered-stdout`: synthesizes everything, checks that it is non-empty audio (and an MP3
  frame or ID3 header for `mp3`), then writes it to stdout. It wins if `--stream` is also given.
- `--timeout-secs`: time limit for each edge-tts process (one per chunk), default 120. A process
  that runs past it is killed, and the run fails with exit 1.

## HTML output (`--html`)

`--html` (on `speak` and `synthesize-script`) writes one self-contained HTML page instead of raw
audio. It loads nothing from the network, so it opens from disk, can be mailed, or shown by
tools that render HTML inline. The page has:

- a player for one track, embedded as a base64 `data:` URI (in `--format`): play/pause, a
  timeline to click, playback speed (1×, 1.25×, 1.5×, 2×, 0.75×) and a download button;
- the title, voice(s), speed, format, sentence count and length;
- a read-only strip of the text, 120 px tall, that follows playback and highlights the sentence
  being spoken;
- **Show text**: the whole text in a modal `<dialog>` with its own play/pause. Click a sentence to
  play from there. Script and dialogue pages name the speaker at each turn;
- keys: space play/pause, ← → 5 s, `[` `]` previous/next sentence.

Sentence timings come from edge-tts (`--write-subtitles`, one SRT cue per sentence, relative to
its chunk). Each chunk's start in the joined track is the length of the chunks before it,
counted from their MP3 frames (`timing.blood`), so the marks stay exact over long tracks.

- `speak --html` writes `tts-output.html` unless `--output` is given; with `--buffered-stdout`
  the page goes to stdout. `--html` with `--stream` is a usage error (exit 2).
- Text from the input is HTML-escaped. Colours follow the host page's CSS variables when present
  (`--foreground`, `--muted-foreground`, `--primary`, `--popover`, `--font-sans`, `--font-mono`),
  else the browser's light or dark scheme.
- The modal uses `<dialog>` with invoker commands (`commandfor`/`command`) and
  `closedby="any"` (Esc, ✕ or a click outside closes it); a small script covers browsers without
  invoker commands. Inside a rendered frame (T3 Code), the dialog can only be as tall as the frame.
- Base64 makes the page about a third larger than the audio: roughly 8 KB per second of speech
  at Edge's 48 kbps.
- In T3 Code, a full-access thread can show the page inline by passing its path to
  `html_render`. Other threads only accept HTML typed into the call, which limits audio to what
  fits in it.

## Two voices in `speak`

`--voice2` and `--voice-prefix2` must be given together, otherwise the run exits 1. The text is
read line by line:

- A line starting with `--voice-prefix2` is spoken by `--voice2`.
- A line starting with `--voice-prefix` (if set) is spoken by `--voice`.
- The prefix is removed before speaking.
- Any other line continues the current speaker. The first speaker is `--voice`.

`--voice-prefix` on its own just removes that prefix from lines. Prefixes are matched after
trimming surrounding whitespace.

```sh
printf 'Speaker 1: Hi!\nSpeaker 2: Hello.\n' | ./tts speak --text-stdin \
    --voice-prefix "Speaker 1: " --voice2 en-GB-OliverNeural --voice-prefix2 "Speaker 2: "
```

## `synthesize-script`

Script format (UTF-8): one `Name: text` per line.

- `Name` must be mapped with `--speaker Name=voice`, where `voice` is an Edge voice or `default`.
- Blank lines and lines starting with `#` are skipped.
- A line with no `:`, or with an unmapped name, fails with exit 1 and names the line.
- Adjacent lines by the same speaker are merged.

Each speaker turn is split into chunks of at most `--chunk-size` characters (default 1200),
the same way python-tts does it:

1. Collapse whitespace.
2. Split after `.`, `!` or `?`.
3. Wrap sentences that are too long on word boundaries.
4. Pack sentences greedily into chunks.

Up to `--concurrency` edge-tts processes run at once (default 4). The MP3 chunks are
concatenated in script order into `--output`, converted with ffmpeg for other formats.

```
# dialog.txt
Ann: Hello Bob. How was the trip?
Bob: Long, but worth it.
```

## `voices`

Lists the live Edge catalog (309 voices at the time of writing; needs network access). Each row
has 6 tab-separated columns, sorted by locale:

```
name	gender	locale	locale name	personalities	new
en-US-EmmaMultilingualNeural	F	en-US	English (United States)	Cheerful, Clear, Conversational	new
```

| Flag | Matches |
|---|---|
| `--gender <M\|F\|N>` | Edge's gender (Edge currently has only Male and Female voices, so `N` matches none). Repeatable |
| `--accent <ACCENT>` | the locale (`en-GB`), its region (`GB`, which also matches `cy-GB`), or part of the locale name (`united kingdom`), case-insensitive. Repeatable |
| `--tone <TONE>` | one of the voice's personalities (`Warm`, `Friendly`, `Cheerful`, ...), case-insensitive. Repeatable |
| `--search <SEARCH>` | case-insensitive substring of the name, locale, locale name or personalities |
| `--new-picks-only` | voices marked `new`. Edge has no "new" flag, so govorun marks the Multilingual voices (Edge's newest generation) |

Repeated values of one filter are alternatives (OR); different filters combine with AND.

## Agent skill (`tts skill`)

`tts skill` prints an agent skill: a `SKILL.md` (YAML front matter, then Markdown) that tells a
coding agent how to make speech with this binary and show it inline in a T3 Code thread. It
names the binary's real path, so agents can run it even when `tts` is not on PATH. It covers:

- the common commands (speak, languages, speed and formats, dialogue, scripts), exit codes,
  how to check the result, and that text goes to Microsoft's online service;
- picking a voice by language (`tts voices --search German`, `--accent de-DE`; `voices` has no
  `--language`);
- `--html`, then `html_preview` and `html_render` with the page's `path` and the preview's
  `contentHeight` in a full-access thread, how to load those tools in Claude Code and other
  harnesses, and what to do in other threads (ask for full access, pass the page inline only if
  the harness can hand over the file's contents, or hand over the file);
- what does not work (a hand-written page with local `<audio src>` paths or `file://`).

The text was tested cold by agents on other models (Codex `gpt-6.2-sol`, Gemini Neon), who
learned the tool only from `tts skill` and `--help`.

Install it where agents look for skills:

```sh
tts skill --install claude   # ~/.claude/skills/tts/SKILL.md (Claude Code)
tts skill --install codex    # ~/.codex/skills/tts/SKILL.md (Codex)
tts skill --install all      # both
```

Rerun it after moving the binary, since the path inside changes; `tts doctor` reports an
installed skill that no longer matches. `tts skill` without `--install` prints the text.

## Releases

[`.github/workflows/release.yml`](.github/workflows/release.yml) builds `tts` on each platform
Blood ships a compiler for (Linux x86_64 and arm64 on Ubuntu 22.04, macOS arm64), runs `blood
test` and `tests/cli.sh` there, and on a `vX.Y.Z` tag publishes `tts-<os>-<arch>`,
`SHA256SUMS` and `install.sh` as a GitHub Release. Bump `VERSION` in `doctor.blood` (and
`package.blood`) first. The Linux binaries need only glibc (2.34+ for a build on this VPS; the
Ubuntu 22.04 builds keep it at or below 2.35).

## Commands and flags

```
tts [OPTIONS]      # speak options, no subcommand
tts <COMMAND>
```

| Command | Description |
|---|---|
| `speak` | Synthesize text directly |
| `synthesize-script` | Multi-speaker script file |
| `voices` | List eligible system voices as tab-separated rows |
| `skill` | Print an agent skill (SKILL.md) for using tts in T3 Code; `--install claude\|codex\|all` writes it (govorun's own addition) |
| `doctor` | Check edge-tts, ffmpeg and the installed skill (govorun's own addition) |

`tts --version` prints the version.

### `speak` (also accepted at the top level)

| Flag | Default | Notes |
|---|---|---|
| `--text <TEXT>` | | Text to synthesize. Required unless `--text-stdin` is given |
| `--text-stdin` | | Read text from stdin. Cannot be combined with `--text` |
| `--voice <VOICE>` | `default` | Primary voice ID. `default` uses the language table |
| `--voice2 <VOICE2>` | | Secondary voice. Requires `--voice-prefix2` |
| `--voice-prefix <VOICE_PREFIX>` | | Primary voice prefix, e.g. `"Speaker 1: "` |
| `--voice-prefix2 <VOICE_PREFIX2>` | | Secondary voice prefix. Requires `--voice2` |
| `--language <LANGUAGE>` | `en` | Language code, see the table above |
| `--format <FORMAT>` | `mp3` | See Formats |
| `--speed <SPEED>` | `100` | 1–200 |
| `--output <OUTPUT>` | `tts-output.<format>` | Output file path |
| `--stream` | | MP3 bytes to stdout as they arrive |
| `--buffered-stdout` | | Check the audio, then write it to stdout |
| `--html` | | Write an HTML page with the audio embedded; default output `tts-output.html`. Not with `--stream` |
| `--timeout-secs <TIMEOUT_SECS>` | `120` | Time limit per edge-tts process |
| `-h, --help` | | |

### `synthesize-script`

| Flag | Default | Notes |
|---|---|---|
| `--script <SCRIPT>` | | Required |
| `--speaker <Name=voice_id>` | | Required, repeatable. `voice_id` may be `default` |
| `--output <OUTPUT>` | | Required |
| `--chunk-size <N>` | `1200` | At least 1 |
| `--concurrency <N>` | `4` | At least 1 |
| `--format <FORMAT>` | `mp3` | |
| `--speed <1-200>` | `100` | |
| `--timeout-secs <N>` | `300` | Time limit per edge-tts process |
| `--language <CODE>` | `en` | Used for `Name=default` speakers |
| `--html` | | Write an HTML page with the audio embedded to `--output` |
| `-h, --help` | | |

## Differences from Muse `tts`

- **Engine.** Edge TTS through edge-tts, not Muse's backend. The voices are Edge voice names,
  and `voices` lists Edge's catalog, not system voices. `--new-picks-only` is govorun's own
  definition (the Multilingual voices), and `N` for `--gender` matches nothing.
- **`--timeout-secs`** limits each edge-tts process, not an HTTP request made by `tts` itself.
- **Script format and dialogue rules** (`Name: text` lines, prefix handling) are govorun's
  design. Muse's exact script grammar was not available to copy.
- **`--concurrency`** defaults to 4 (the reference shows no default).
- **`--html`**, **`--version`** and the **`skill`** and **`doctor`** commands are govorun's own additions; the reference has none of them.
- **Top-level usage line.** Blood renders `Usage: tts [OPTIONS] [COMMAND]` on one line in
  `--help` and in flag errors. Muse shows two lines (`tts [OPTIONS]` and `tts <COMMAND>`). The
  unknown-subcommand error does print the two-line form.
- **Required-argument checks not done by Blood's parser.** Blood's `cli` has no "one or more"
  kind for a repeatable option. So a missing `--speaker` is checked after parsing, with the same
  clap-style wording and exit code 2, and `synthesize-script --help` does not list `--speaker`
  in its usage line.
- **Help descriptions.** The reference gives no help text for the `voices` and
  `synthesize-script` flags, so govorun's short descriptions for those flags are its own.
  `voices --help` also prints `[possible values: M, F, N]` for `--gender`.

# govorun

`govorun` is a text-to-speech CLI written in [Blood](https://blood-lang.org). It copies the
command-line surface of Muse's `tts` command: the same subcommands, flag names, defaults and
ranges. The project and package are named `govorun`; the binary it builds is named **`tts`**.

**Status: CLI surface only. Audio is mocked.** A successful run writes a **0-byte** output
file, or 0 bytes to stdout with `--stream` / `--buffered-stdout`. There is no TTS backend, no
API keys and no network access.

## Blood version (pinned)

| | |
|---|---|
| Blood | **0.0.29** (`blood 0.0.29 (#3a183ba2, store vintage #0a10e4f8)`), release [v0.0.29](https://github.com/anomalyco/blood/releases/tag/v0.0.29) |
| Pin | `toolchain: "0.0.29"` in `package.blood` |
| C compiler | Clang 16+ (Linux arm64 needs 18+). Set `BLOOD_CC` if `clang` is not on `PATH`, e.g. `BLOOD_CC=clang-20` |

Blood is pre-alpha and breaking changes ship often. Do not bump the pin without running
`blood rewrite --to X.Y.Z` and the tests.

Install, using the official installer pinned to this version:

```sh
curl -fsSL https://blood-lang.org/install.sh -o install.sh   # read it, then:
sh install.sh --version 0.0.29
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

## Build and run

```sh
blood check               # type-check
blood lint                # lint
blood test                # Blood unit tests (main_tests.blood)
blood build -o tts        # -> ./tts
tests/cli.sh ./tts        # end-to-end tests against the built binary
```

```sh
./tts --text "Hello" --output hello.mp3           # speak at top level: 0-byte hello.mp3
./tts speak --text "Hello"                        # 0-byte ./tts-output.mp3
echo "Hello" | ./tts speak --text-stdin --stream  # 0 bytes on stdout
./tts voices --gender F --search aria
./tts synthesize-script --script dialog.txt \
    --speaker Ann=en-us-aria --speaker Bob=en-gb-oliver --output dialog.mp3
```

Use `-o tts` every time. A plain `blood build` names the binary after the package
(`./govorun`) because `package.blood` has no field for the binary's name. That binary still
prints `tts` in its help and errors, because the program name is fixed in the code
(`@cli.Command(name: "tts")`) and not taken from the file name.

**Installing:** the build leaves `./tts` in the project folder and installs nothing. Many systems
already have a `tts` command (for example Coqui TTS or other speech tools), so copying this
binary into a directory on `PATH` can shadow an existing `tts`, or be shadowed by one. Where you
install it, or whether you install it at all, is your choice. `command -v tts` shows which
`tts` your shell will run.

**Default output path:** if `speak` gets neither `--output` nor `--stream`/`--buffered-stdout`,
it writes `tts-output.<format>` in the current directory, for example `tts-output.mp3`.

Exit codes: `0` success or help; `2` usage error (unknown flag, missing or invalid value,
missing required argument, speed out of range); `1` runtime error (such as a missing script
file or an unwritable output path).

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

### `speak` (also accepted at the top level)

| Flag | Default | Notes |
|---|---|---|
| `--text <TEXT>` | | Text to synthesize. Required unless `--text-stdin` is given |
| `--text-stdin` | | Read text from stdin instead of argv. Cannot be combined with `--text` |
| `--voice <VOICE>` | `default` | Primary voice ID |
| `--voice2 <VOICE2>` | | Secondary voice ID for multi-speaker dialogue |
| `--voice-prefix <VOICE_PREFIX>` | | Primary voice prefix, e.g. `"Speaker 1: "` |
| `--voice-prefix2 <VOICE_PREFIX2>` | | Secondary voice prefix |
| `--language <LANGUAGE>` | `en` | Language code |
| `--format <FORMAT>` | `mp3` | Output format |
| `--speed <SPEED>` | `100` | Speech speed, integer 1–200 |
| `--output <OUTPUT>` | `tts-output.<format>` | Output file path |
| `--stream` | | Stream raw audio bytes to stdout instead of writing a file |
| `--buffered-stdout` | | Buffer and validate before writing raw bytes to stdout |
| `--timeout-secs <TIMEOUT_SECS>` | `120` | HTTP timeout in seconds (accepted, unused) |
| `-h, --help` | | |

### `voices`

| Flag | Notes |
|---|---|
| `--gender <M\|F\|N>` | Repeatable. Keeps rows matching any given gender |
| `--accent <ACCENT>` | Repeatable, case-insensitive exact match |
| `--tone <TONE>` | Repeatable, case-insensitive exact match |
| `--search <SEARCH>` | Case-insensitive substring match on id, name, accent and tone |
| `--new-picks-only` | Only rows marked `new` |
| `-h, --help` | |

Output columns, tab-separated: `id`, `name`, `gender`, `accent`, `tone`, `new`/`-`.

### `synthesize-script`

| Flag | Default | Notes |
|---|---|---|
| `--script <SCRIPT>` | | Required. The file must exist |
| `--speaker <Name=voice_id>` | | Required, repeatable |
| `--output <OUTPUT>` | | Required |
| `--chunk-size <N>` | `1200` | |
| `--concurrency <N>` | | |
| `--format <FORMAT>` | `mp3` | |
| `--speed <1-200>` | `100` | Integer 1–200 |
| `--timeout-secs <N>` | `300` | Accepted, unused |
| `--language <CODE>` | `en` | |
| `-h, --help` | | |

## Differences from Muse `tts`

- **Mock audio.** Output is always 0 bytes. `--voice*`, `--language`, `--format` (apart from
  choosing the default file name), `--chunk-size`, `--concurrency` and `--timeout-secs` are
  parsed and validated but have no effect.
- **The voice catalog is fake.** `voices` prints 6 built-in rows. It does not query system
  voices or any service.
- **No backend yet.** No HTTP client, no API keys and no network access.
- **Top-level usage line.** Blood renders `Usage: tts [OPTIONS] [COMMAND]` on one line.
  Muse shows two lines (`tts [OPTIONS]` and `tts <COMMAND>`).
- **Required-argument checks not done by Blood's parser.** Blood's `cli` has no "one or more"
  kind for a repeatable option and no "required unless" relation. The missing `--speaker` and
  missing `--text`/`--text-stdin` errors are therefore checked after parsing. They use the same
  clap-style wording, the same `Usage:` block and exit code 2. Because of this,
  `synthesize-script --help` does not list `--speaker` in its usage line.
- **Help descriptions.** The reference gives no help text for the `voices` and
  `synthesize-script` flags, so govorun's short descriptions for those flags are its own.
  `voices --help` also prints `[possible values: M, F, N]` for `--gender`.

#!/bin/sh
# Installs govorun's `tts`: the binary (checksum-verified), edge-tts, and the agent skill.
#
#   curl -fsSL https://raw.githubusercontent.com/JLarky/govorun/master/install.sh | sh
#
# Settings (environment variables):
#   TTS_VERSION   release tag to install, e.g. v0.1.0 (default: the latest release)
#   TTS_BIN_DIR   where tts goes (default: ~/.local/bin)
#   TTS_SKILL     agents to install the skill for: auto (those whose folder exists), all,
#                 claude, codex or none (default: auto)
#   TTS_BASE_URL  download from here instead of GitHub Releases (for mirrors and testing)
#
# Safe to run again: it replaces tts, keeps a working edge-tts, and rewrites the skill.
# Needs curl, and for edge-tts one of uv, pipx or python3 (with venv). Never uses sudo.
set -eu

REPO=JLarky/govorun
EDGE_TTS=7.4.3
BIN_DIR=${TTS_BIN_DIR:-$HOME/.local/bin}
SKILL=${TTS_SKILL:-auto}

say() { printf 'tts-install: %s\n' "$*"; }
die() { printf 'tts-install: error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

have curl || die "curl is required"
case $SKILL in auto | all | claude | codex | none) ;; *) die "TTS_SKILL must be auto, all, claude, codex or none (got '$SKILL')" ;; esac
user_path=$PATH

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64 | Linux-amd64) asset=tts-linux-x86_64 ;;
  Linux-aarch64 | Linux-arm64) asset=tts-linux-arm64 ;;
  Darwin-arm64) asset=tts-macos-arm64 ;;
  *) die "no prebuilt tts for $(uname -s) $(uname -m); build it from source: https://github.com/$REPO#building" ;;
esac

if [ -n "${TTS_BASE_URL:-}" ]; then
  base=$TTS_BASE_URL
elif [ -n "${TTS_VERSION:-}" ]; then
  base="https://github.com/$REPO/releases/download/$TTS_VERSION"
else
  base="https://github.com/$REPO/releases/latest/download"
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/tts-install.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# 1. The binary, checked against the release's SHA256SUMS.
say "downloading $asset from $base"
curl -fsSL "$base/$asset" -o "$tmp/$asset" || die "download failed: $base/$asset"
curl -fsSL "$base/SHA256SUMS" -o "$tmp/SHA256SUMS" || die "download failed: $base/SHA256SUMS"
want=$(awk -v a="$asset" '$2 == a || $2 == "*" a { print $1 }' "$tmp/SHA256SUMS")
[ -n "$want" ] || die "SHA256SUMS has no entry for $asset"
if have sha256sum; then got=$(sha256sum "$tmp/$asset" | awk '{ print $1 }')
else got=$(shasum -a 256 "$tmp/$asset" | awk '{ print $1 }'); fi
[ "$got" = "$want" ] || die "checksum mismatch for $asset (got $got, want $want)"
mkdir -p "$BIN_DIR"
chmod +x "$tmp/$asset"
mv "$tmp/$asset" "$BIN_DIR/tts"
say "installed $("$BIN_DIR/tts" --version) to $BIN_DIR/tts"

# 2. edge-tts, the engine tts runs. Kept if a 7.4 release already answers on PATH.
export PATH="$BIN_DIR:$PATH"
current=$(edge-tts --version 2>/dev/null | awk '{ print $NF }') || current=
case $current in
  7.4.*) say "edge-tts $current already installed" ;;
  *)
    if have uv; then
      say "installing edge-tts $EDGE_TTS with uv"
      uv tool install --force "edge-tts==$EDGE_TTS"
    elif have pipx; then
      say "installing edge-tts $EDGE_TTS with pipx"
      pipx install --force "edge-tts==$EDGE_TTS"
    elif have python3 && python3 -c 'import venv, ensurepip' 2>/dev/null; then
      venv=${XDG_DATA_HOME:-$HOME/.local/share}/govorun/venv
      say "installing edge-tts $EDGE_TTS into $venv"
      python3 -m venv "$venv"
      "$venv/bin/python" -m pip install --quiet --disable-pip-version-check "edge-tts==$EDGE_TTS"
      ln -sf "$venv/bin/edge-tts" "$BIN_DIR/edge-tts"
    else
      die "edge-tts needs Python: install uv (https://docs.astral.sh/uv/) or python3 with venv, then rerun"
    fi
    ;;
esac

# 3. The agent skill, so coding agents (Claude Code, Codex, in T3 Code or not) know about tts.
agents=
case $SKILL in
  none) ;;
  all) agents="claude codex" ;;
  claude | codex) agents=$SKILL ;;
  auto)
    [ -d "$HOME/.claude" ] && agents="claude"
    [ -d "$HOME/.codex" ] && agents="$agents codex"
    ;;
esac
for a in $agents; do "$BIN_DIR/tts" skill --install "$a"; done
[ -n "$agents" ] || say "skipped the agent skill (run: tts skill --install claude|codex|all)"

# 4. Report.
echo
"$BIN_DIR/tts" doctor || die "tts doctor found a problem (see above)"
echo
case ":$user_path:" in
  *":$BIN_DIR:"*) ;;
  *) say "note: $BIN_DIR is not on your PATH; add it in your shell profile, e.g. export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac
say "done. Try: tts speak --text \"Hello from govorun\" --output hello.mp3"
say "uninstall: rm -r $BIN_DIR/tts ~/.claude/skills/tts ~/.codex/skills/tts, then remove edge-tts the way it was installed"

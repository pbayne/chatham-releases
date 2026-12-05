#!/usr/bin/env bash
# install.sh — install (or update) Chatham on a Mac from the command line.
#
#   curl -fsSL https://raw.githubusercontent.com/pbayne/chatham-releases/main/install.sh | bash
#
# What it does:
#   1. Downloads the Chatham DMG from the public pbayne/chatham-releases.
#   2. Checks the app's signature AND that it was signed by the Chatham
#      Developer ID (team ZC82BDKRZF) and notarised by Apple, so a damaged or
#      swapped download is refused.
#   3. Quits a running Chatham (refuses while it's recording), swaps in the new
#      /Applications/Chatham.app.
#   4. Pre-downloads the on-device Whisper model (~600 MB) so the first
#      transcription doesn't wait on it.
#   After that, Chatham updates itself (Chatham → Check for Updates…).
#
# Options (env vars; with curl put them before bash: … | VERSION=0.93.0 bash):
#   VERSION=x.y.z   install that version instead of the latest
#   WHISPER=0       skip pre-downloading the Whisper model
#   OLLAMA=1        also install Ollama and pull a local summary model
#   LLM_MODEL=x     model to pull with OLLAMA=1 (default: qwen3:8b)
#   LAUNCH=0        don't open Chatham at the end
#   FORCE=1         quit Chatham even if it's recording
set -euo pipefail

REPO="pbayne/chatham-releases"
APP="Chatham.app"
APP_DEST="/Applications/$APP"
BUNDLE_ID="no.chatham.app"
# Apple Developer team every Chatham build is signed by (Developer ID Application).
TEAM_ID="ZC82BDKRZF"
APP_SUPPORT="$HOME/Library/Application Support/$BUNDLE_ID"
WHISPER_FILE="ggml-large-v3-turbo-q5_0.bin"   # local_whisper.rs DEFAULT_MODEL_ID
WHISPER_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$WHISPER_FILE"
LLM_MODEL="${LLM_MODEL:-qwen3:8b}"

if [[ -t 1 ]]; then B=$'\033[1;34m' G=$'\033[1;32m' Y=$'\033[1;33m' R=$'\033[1;31m' N=$'\033[0m'; else B="" G="" Y="" R="" N=""; fi
note() { printf '%s==>%s %s\n' "$B" "$N" "$*"; }
ok()   { printf '%s ok%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%swarn:%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
running() { pgrep -f "$APP_DEST/Contents/MacOS/chatham" >/dev/null 2>&1; }

# 1. Platform.
[[ "$(uname -s)" == "Darwin" ]] || die "Chatham is macOS only."
[[ "$(uname -m)" == "arm64" ]] || die "Chatham is built for Apple Silicon; this Mac is $(uname -m)."
MACOS="$(sw_vers -productVersion)"
[[ "${MACOS%%.*}" -ge 13 ]] || die "Chatham needs macOS 13 or later (this Mac has $MACOS)."

# 2. Which version.
if [[ -n "${VERSION:-}" ]]; then
  VERSION="${VERSION#v}"
else
  note "Finding the latest Chatham release…"
  VERSION="$(curl -fsSL "https://github.com/$REPO/releases/latest/download/latest.json" \
    | sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' | head -n1)" || true
  [[ -n "$VERSION" ]] || die "Couldn't read the latest version from https://github.com/$REPO/releases"
fi
DMG_URL="https://github.com/$REPO/releases/download/v$VERSION/Chatham_${VERSION}_aarch64.dmg"

if [[ -d "$APP_DEST" ]]; then
  CUR="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP_DEST/Contents/Info.plist" 2>/dev/null || echo '?')"
  note "Chatham $CUR is installed; installing $VERSION."
else
  note "Installing Chatham $VERSION."
fi

# 3. Download and mount (the temp dir is always cleaned up).
WORK="$(mktemp -d)"; MOUNT=""
cleanup() { if [[ -n "$MOUNT" ]]; then hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true; fi; rm -rf "$WORK"; }
trap cleanup EXIT

curl -fL --progress-bar -o "$WORK/Chatham.dmg" "$DMG_URL" || die "Download failed: $DMG_URL"
ok "Downloaded $(du -h "$WORK/Chatham.dmg" | cut -f1 | tr -d ' ')."
mkdir -p "$WORK/mnt"
hdiutil attach "$WORK/Chatham.dmg" -nobrowse -readonly -quiet -mountpoint "$WORK/mnt" || die "Couldn't open the disk image."
MOUNT="$WORK/mnt"
[[ -d "$MOUNT/$APP" ]] || die "$APP isn't inside the disk image."

# 4. Verify before touching /Applications.
note "Checking the signature…"
codesign --verify --deep --strict "$MOUNT/$APP" 2>/dev/null \
  || die "Signature check failed: the download is damaged or was modified. Nothing was installed."
codesign --verify -R="identifier \"$BUNDLE_ID\" and anchor apple generic and certificate leaf[subject.OU] = \"$TEAM_ID\"" "$MOUNT/$APP" 2>/dev/null \
  || die "This app wasn't signed with Chatham's Developer ID. Nothing was installed."
spctl --assess --type execute "$MOUNT/$APP" 2>/dev/null \
  || die "Apple hasn't notarised this build. Nothing was installed."
GOT="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$MOUNT/$APP/Contents/Info.plist")"
[[ "$GOT" == "$VERSION" ]] || die "Expected version $VERSION but the download is $GOT."
ok "Signed by Developer ID ($TEAM_ID), notarised by Apple, version $GOT."
if [[ "${DRY_RUN:-0}" == "1" ]]; then ok "DRY_RUN=1: verified only, nothing installed."; exit 0; fi

# 5. Quit a running Chatham, but never cut off a recording.
if running; then
  if pgrep -f "$APP_DEST/Contents/MacOS/audio-capture" >/dev/null 2>&1 && [[ "${FORCE:-0}" != "1" ]]; then
    die "Chatham is recording. Stop the recording and run this again (or set FORCE=1)."
  fi
  note "Quitting Chatham…"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 1 15); do running || break; sleep 1; done
  # It can ignore quit while a dialog is open; its sidecars go with it.
  pkill -f "$APP_DEST/Contents/MacOS/" >/dev/null 2>&1 || true
  sleep 1
fi

# 6. Install: copy beside the destination first, then swap, so a failed copy
#    never leaves the Mac without a working Chatham.
note "Installing to /Applications…"
SUDO=""
if [[ ! -w /Applications ]] || { [[ -e "$APP_DEST" ]] && [[ ! -w "$APP_DEST" ]]; }; then
  SUDO="sudo"; warn "/Applications needs admin rights here; macOS will ask for your password."
fi
STAGE="/Applications/.Chatham-install-$$.app"
$SUDO rm -rf "$STAGE"
$SUDO ditto "$MOUNT/$APP" "$STAGE" || die "Copy into /Applications failed."
$SUDO xattr -dr com.apple.quarantine "$STAGE" 2>/dev/null || true
$SUDO rm -rf "$APP_DEST"
$SUDO mv "$STAGE" "$APP_DEST" || die "Couldn't move the new app into place."
if [[ -n "$SUDO" ]]; then sudo chown -R "$(id -un)":staff "$APP_DEST" 2>/dev/null || true; fi
codesign --verify --deep --strict "$APP_DEST" 2>/dev/null || die "The installed copy failed its signature check."
ok "Chatham $VERSION installed in /Applications."

# 7. Whisper model, so transcription works from the first recording.
if [[ "${WHISPER:-1}" != "0" ]]; then
  mkdir -p "$APP_SUPPORT/models"
  if [[ -s "$APP_SUPPORT/models/$WHISPER_FILE" ]]; then
    ok "On-device Whisper model already present."
  else
    note "Downloading the on-device Whisper model (~600 MB, one time; skip with WHISPER=0)…"
    if curl -fL -C - --progress-bar -o "$APP_SUPPORT/models/$WHISPER_FILE.part" "$WHISPER_URL"; then
      mv "$APP_SUPPORT/models/$WHISPER_FILE.part" "$APP_SUPPORT/models/$WHISPER_FILE"
      ok "Whisper model ready."
    else
      warn "Whisper download failed. Running this again resumes it, or Chatham offers it in Settings → Transcription."
    fi
  fi
fi

# 8. Optional local summaries via Ollama.
if [[ "${OLLAMA:-0}" == "1" ]]; then
  if ! command -v ollama >/dev/null 2>&1; then
    if command -v brew >/dev/null 2>&1; then
      note "Installing Ollama…"
      brew install --cask ollama || warn "brew couldn't install Ollama; get it from https://ollama.com/download"
    else
      warn "Homebrew isn't installed; get Ollama from https://ollama.com/download"
    fi
  fi
  if command -v ollama >/dev/null 2>&1; then
    if ! curl -s --max-time 2 http://localhost:11434/api/tags >/dev/null 2>&1; then
      (ollama serve >/dev/null 2>&1 &)
      for _ in $(seq 1 15); do curl -s --max-time 1 http://localhost:11434/api/tags >/dev/null 2>&1 && break; sleep 1; done
    fi
    note "Pulling $LLM_MODEL…"
    if ollama pull "$LLM_MODEL"; then ok "Local summary model $LLM_MODEL ready (choose Ollama in Settings → Summaries)."
    else warn "Couldn't pull $LLM_MODEL. Try: ollama pull $LLM_MODEL"; fi
  fi
fi

echo
ok "Done."
echo "   The first time you record, macOS asks for Microphone and System Audio"
echo "   Recording access. Allow both, or Chatham only hears your side of the call."
echo "   Updates come from inside the app: Chatham → Check for Updates…"
if [[ "${LAUNCH:-1}" != "0" ]]; then open "$APP_DEST"; fi

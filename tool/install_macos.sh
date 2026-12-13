#!/bin/bash
# Installs the macOS release build into /Applications and leaves macOS with
# exactly one registered copy of the app.
#
# Why not just drag it into Applications: Finder's Replace moves the old copy
# to the Trash, and the copy left in build/ stays registered too. macOS then
# knows several apps with the same bundle ID, may open the wrong one, and can
# drop HOB Markdown as the default app for .md files.
#
# Usage, from anywhere in the repo:
#   tool/install_macos.sh          install the existing release build
#   tool/install_macos.sh --build  run `flutter build macos --release` first
#   tool/install_macos.sh --open   open the app when done (combine freely)

set -euo pipefail

BUNDLE_ID="com.hob.markdown"
APP_NAME="HOB Markdown.app"
DEST="/Applications/$APP_NAME"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

build=false
open_after=false
for arg in "$@"; do
  case "$arg" in
    --build) build=true ;;
    --open) open_after=true ;;
    -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

if [[ "$(uname)" != "Darwin" ]]; then
  echo "This script installs the macOS app; run it on a Mac." >&2
  exit 1
fi

cd "$(dirname "$0")/.."
SRC="build/macos/Build/Products/Release/$APP_NAME"

if $build; then
  flutter build macos --release
fi

if [[ ! -d "$SRC" ]]; then
  echo "No release build at $SRC." >&2
  echo "Run: flutter build macos --release (or this script with --build)" >&2
  exit 1
fi

# Quit the running app the normal way, so it can ask about unsaved changes.
if pgrep -f "$DEST/Contents/MacOS/" >/dev/null; then
  echo "Quitting HOB Markdown…"
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do
    pgrep -f "$DEST/Contents/MacOS/" >/dev/null || break
    sleep 1
  done
  if pgrep -f "$DEST/Contents/MacOS/" >/dev/null; then
    echo "HOB Markdown is still running (unsaved changes?). Quit it and run this again." >&2
    exit 1
  fi
fi

echo "Installing to $DEST"
# --delete removes files from the installed copy that the new build no
# longer has; it never touches the build.
rsync -a --delete "$SRC/" "$DEST/"

# Take the build copy off macOS's list of apps, then delete it. The next
# flutter build makes a fresh one.
"$LSREGISTER" -u "$SRC" >/dev/null 2>&1 || true
rm -rf "$SRC"
"$LSREGISTER" -f "$DEST"

# Any other copies macOS still knows about (an old one in the Trash, say).
others=$("$LSREGISTER" -dump 2>/dev/null |
  sed -n 's/^path: *\(.*\/'"$APP_NAME"'\) (0x[0-9a-f]*)$/\1/p' |
  grep -vx "$DEST" | sort -u || true)
if [[ -n "$others" ]]; then
  echo
  echo "macOS also knows these copies of the app:"
  echo "$others" | sed 's/^/  /'
  echo "To forget one: \"$LSREGISTER\" -u \"<path>\", then delete the copy."
fi

echo "Installed $(defaults read "$DEST/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")."
if $open_after; then
  open "$DEST"
fi

#!/usr/bin/env bash
# Build the Swift package (LociiGhostCore library + lociighostctl CLI).
#
# Intel-side-project variant: takes ARCH=arm64|x86_64 (default
# x86_64) and feeds it to Swift's `--triple` so the produced
# binary slice matches the daemon slice next to it.
#
# Apple Silicon production lives in /Users/ych/Documents/LociiGhost
# with a hard arm64-only guard; we intentionally lifted that here.

set -euo pipefail

cd "$(dirname "$0")/.."
APP_DIR="$(pwd)/App"

ARCH="${ARCH:-x86_64}"
case "$ARCH" in
    arm64|x86_64) ;;
    *)
        echo "build-app.sh: unsupported ARCH=$ARCH (expected arm64 or x86_64)" >&2
        exit 1
        ;;
esac

cd "$APP_DIR"

# Guard: never let `bundle: .module` reach a packaged build.
# SwiftPM's executable-target accessor hardcodes the developer's
# absolute `.build/` path as its only fallback, so any
# `String(localized: …, bundle: .module, …)` crashes the .app on
# launch on every machine except this one (and even on this one if
# the source tree moves). The fix is to drop `bundle: .module`
# everywhere — `Bundle.main` finds the .lproj files that
# package-app.sh copies into Contents/Resources/. See the long
# comment block at the top of Scripts/package-app.sh for the full
# story.
if grep -rn "bundle: \.module" Sources/LociiGhost --include="*.swift" 2>/dev/null; then
    echo "❌ bundle: .module is not allowed in this project — it crashes the packaged .app on launch." >&2
    echo "   Use String(localized: \"…\") without a bundle argument." >&2
    echo "   See Scripts/package-app.sh comment block for why." >&2
    exit 1
fi

# Swift triples for our two target slices. Min deployment target
# 14.0 matches Info.plist's LSMinimumSystemVersion (Sonoma) —
# bumping that here without bumping Info.plist would let the .app
# install on Macs whose dyld can't load the Swift binary.
#
# SwiftPM quirk: --triple takes the full `arch-vendor-os<min>` form
# but the .build/ output dir strips the min-version suffix, so we
# look for artefacts under `arch-apple-macosx/` (no `14.0`). Two
# separate variables keep both call sites unambiguous.
TRIPLE="$ARCH-apple-macosx14.0"
BUILD_SUBDIR="$ARCH-apple-macosx"

CONFIG=${CONFIG:-release}
echo "==> swift build --configuration $CONFIG --triple $TRIPLE"
swift build --configuration "$CONFIG" --triple "$TRIPLE"

BIN="$APP_DIR/.build/$BUILD_SUBDIR/$([ "$CONFIG" = "release" ] && echo release || echo debug)/lociighostctl"
if [[ -f "$BIN" ]]; then
    echo "==> built: $BIN"
    echo "==> Mach-O slices:"
    lipo -info "$BIN" 2>/dev/null || file "$BIN"
fi

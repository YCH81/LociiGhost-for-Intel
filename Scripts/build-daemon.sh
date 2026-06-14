#!/usr/bin/env bash
# Build a self-contained lociighostd binary using PyInstaller.
# Output: Daemon/dist/lociighostd/lociighostd  (and a sibling _internal/ dir)
#
# This is the **Intel side-project** variant of build-daemon.sh. It
# accepts an ARCH parameter (defaulting to x86_64 — the whole point
# of this folder) and routes Python / pip / PyInstaller through
# `arch -<ARCH>` so we end up with a wheel set and a final Mach-O
# binary that match the target slice.
#
# Apple Silicon production builds live in
# /Users/ych/Documents/LociiGhost; this folder exists to ship a
# separate -Intel.dmg without touching that pipeline.
#
# Design notes (see plan, "性能與散熱"):
# - --onedir, NOT --onefile: avoid the "extract to /tmp on every launch"
#   CPU/IO spike that --onefile causes.
# - --target-arch matches ARCH; PyInstaller can't actually cross-
#   compile so the *running interpreter* needs to BE the target arch.
#   Rosetta 2 takes care of that for x86_64 on an Apple Silicon host.
# - --exclude-module: drop modules pymobiledevice3 doesn't need at
#   runtime so the bundle stays small and starts faster.

set -euo pipefail

cd "$(dirname "$0")/.."
ROOT=$(pwd)
DAEMON_DIR="$ROOT/Daemon"
DIST_DIR="$DAEMON_DIR/dist"
BUILD_DIR="$DAEMON_DIR/build"

ARCH="${ARCH:-x86_64}"
case "$ARCH" in
    arm64|x86_64) ;;
    *)
        echo "build-daemon.sh: unsupported ARCH=$ARCH (expected arm64 or x86_64)" >&2
        exit 1
        ;;
esac

# Cross-arch invocations need Rosetta installed. The kernel falls
# back to the wrong arch silently otherwise.
if [[ "$ARCH" == "x86_64" && "$(uname -m)" == "arm64" ]]; then
    if ! /usr/bin/pgrep -q oahd 2>/dev/null && ! /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
        echo "build-daemon.sh: ARCH=x86_64 requires Rosetta 2 on this Apple Silicon host." >&2
        echo "                 Install it via:  softwareupdate --install-rosetta --agree-to-license" >&2
        exit 1
    fi
fi

cd "$DAEMON_DIR"

# Per-arch venv so an arm64 build and an x86_64 build can coexist
# without trampling each other's wheel cache. Shebangs inside
# .venv*/bin are absolute paths baked at creation time, so renaming
# or moving the project root leaves the venv pointing at a non-
# existent interpreter — recreate it if so.
VENV_DIR="$DAEMON_DIR/.venv-$ARCH"
VENV_BIN="$VENV_DIR/bin"
VENV_PY="$VENV_BIN/python3.13"

venv_is_stale() {
    [[ ! -x "$VENV_PY" ]] && return 0
    # `arch -ARCH` ensures the interpreter inside the venv is the
    # ARCH we expect — a venv built under a different ARCH will
    # report a different sys.platform / machine and we want to
    # rebuild rather than silently mis-build.
    /usr/bin/arch -"$ARCH" "$VENV_PY" -c \
        "import platform, sys; sys.exit(0 if platform.machine() == '$ARCH' else 1)" \
        >/dev/null 2>&1 || return 0
    return 1
}

if [[ ! -d "$VENV_DIR" ]] || venv_is_stale; then
    echo "==> (re)creating venv at $VENV_DIR (Python 3.13, ARCH=$ARCH)"
    rm -rf "$VENV_DIR"
    /usr/bin/arch -"$ARCH" python3.13 -m venv "$VENV_DIR"
fi

if ! /usr/bin/arch -"$ARCH" "$VENV_PY" -m pip --version >/dev/null 2>&1; then
    echo "==> bootstrapping pip inside venv"
    /usr/bin/arch -"$ARCH" "$VENV_PY" -m ensurepip --upgrade
fi

echo "==> installing daemon + build deps (ARCH=$ARCH)"
/usr/bin/arch -"$ARCH" "$VENV_PY" -m pip install --quiet --upgrade pip
/usr/bin/arch -"$ARCH" "$VENV_PY" -m pip install --quiet -e ".[dev]"

# macOS Sequoia auto-flags some files in ~/Documents as UF_HIDDEN.
# Python 3.13's site.py refuses to load hidden .pth files, which
# silently breaks editable installs. This side project lives in
# $HOME (not ~/Documents) precisely to avoid that trap, but the
# unflag is cheap insurance in case someone clones it elsewhere.
chflags nohidden .venv-"$ARCH"/lib/python*/site-packages/*.pth 2>/dev/null || true

echo "==> cleaning previous build"
rm -rf "$BUILD_DIR" "$DIST_DIR"

echo "==> running PyInstaller (ARCH=$ARCH)"
# Invoke via `python -m PyInstaller` instead of the pyinstaller
# console script — the script's shebang is an absolute path baked
# at install time, which breaks if the project ever gets renamed
# or moved. `python -m` uses whichever interpreter we explicitly
# call, so it's path-rename-safe.
/usr/bin/arch -"$ARCH" "$VENV_PY" -m PyInstaller \
    --noconfirm \
    --clean \
    --name lociighostd \
    --onedir \
    --target-arch "$ARCH" \
    --distpath "$DIST_DIR" \
    --workpath "$BUILD_DIR" \
    --hidden-import lociighostd \
    --collect-submodules lociighostd \
    --add-data "lociighostd/static:lociighostd/static" \
    --exclude-module tkinter \
    --exclude-module test \
    --exclude-module unittest \
    --exclude-module xmlrpc \
    --exclude-module matplotlib \
    --exclude-module numpy.tests \
    lociighostd_entry.py
    # NOTE: IPython and pydoc are NOT excluded any more.
    # pymobiledevice3/utils.py does an unconditional top-level
    # `import IPython` (since pymobiledevice3 ~v4.x), and IPython
    # in turn imports pydoc at module load. Excluding either makes
    # the daemon crash on the first device call with
    # `ModuleNotFoundError`. Cost is ~4 MB on the bundle — unavoidable
    # until upstream makes those imports lazy.

echo
# macOS 26 Tahoe sporadically splits PyInstaller's output: a directory
# X gets paired with a sibling "X 2" containing files that should
# have been in X. The auto-rename can fire at the _internal level
# (most common) OR one level up at the lociighostd/ level — we've
# seen both. Sweep for any "<name> 2" sibling and rsync it back into
# the un-suffixed counterpart, repeating until no more splits remain
# (one pass might create new dup victims via the rsync overwrites,
# rare but cheap to defend).
merge_split_siblings() {
    local root="$1"
    local pass
    for pass in 1 2 3; do
        local found_any=0
        while IFS= read -r dup; do
            [[ -z "$dup" ]] && continue
            local base="${dup% 2}"
            if [[ -e "$base" ]]; then
                echo "==> merging Tahoe FS split: $dup → $base"
                rsync -a "$dup/" "$base/"
                rm -rf "$dup"
                found_any=1
            fi
        done < <(find "$root" -depth -name "* 2" 2>/dev/null)
        [[ $found_any -eq 0 ]] && break
    done
}
merge_split_siblings "$DIST_DIR"

echo "==> built: $DIST_DIR/lociighostd/lociighostd (ARCH=$ARCH)"
/usr/bin/arch -"$ARCH" "$DIST_DIR/lociighostd/lociighostd" --version
echo "==> Mach-O slices:"
lipo -info "$DIST_DIR/lociighostd/lociighostd" 2>/dev/null || file "$DIST_DIR/lociighostd/lociighostd"

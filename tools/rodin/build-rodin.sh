#!/usr/bin/env bash
set -euo pipefail

# Build a Skyward recovery vendor_boot image for rodin.
#
# Usage:
#   ./tools/rodin/build-rodin.sh --base vendor_boot.img --out skyward-rodin-vendor_boot.img
#
# If --binary or --system-init are not given, this script builds them with
# cargo-ndk for aarch64.  Python 3 and the lz4 package are required for
# repack.py.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

BASE=""
BINARY=""
SYSTEM_INIT=""
OUT=""
KERNEL_FLAVOR="official"
CONFIG="${REPO_ROOT}/devices/rodin.toml"
OVERLAY="${REPO_ROOT}/devices/rodin/overlay"
PLATFORM_MODULES_DIR="${REPO_ROOT}/devices/rodin/platform-modules"
# Use the rodin-specific subset of MiSansVF to keep the vendor_boot image
# within the 64 MB partition.  The full variable font is ~20 MB; the subset
# covers the characters used by Skyward's UI locales and is ~750 KB.
FONT="${REPO_ROOT}/devices/rodin/MiSansVF-subset.ttf"
MONO="${REPO_ROOT}/resources/fonts/KirkMono-Regular.ttf"
MONO_LICENSE="${REPO_ROOT}/resources/fonts/KirkMono-OFL.txt"

usage() {
    cat <<EOF
Build a Skyward recovery vendor_boot image for rodin.

Options:
  --base PATH          Stock rodin vendor_boot.img to use as the base (required)
  --out PATH           Output vendor_boot image path (required)
  --binary PATH        Prebuilt skyward aarch64 binary
  --system-init PATH   Prebuilt skyward-system-init aarch64 binary
  --kernel-flavor FLAVOR  Kernel variant to bundle modules for:
                          official (default), 6.6.163, 6.6.164
  --config PATH        Path to devices/rodin.toml (default: $CONFIG)
  --overlay PATH       Path to recovery ramdisk overlay directory (default: $OVERLAY)
  --platform-modules-dir PATH  Directory containing per-flavor platform module folders
                               (default: $PLATFORM_MODULES_DIR)
  --font PATH          MiSansVF.ttf path (default: $FONT)
  --mono PATH          KirkMono-Regular.ttf path (default: $MONO)
  --mono-license PATH  KirkMono-OFL.txt path (default: $MONO_LICENSE)
  -h, --help           Show this help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --base) BASE="$2"; shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        --binary) BINARY="$2"; shift 2 ;;
        --system-init) SYSTEM_INIT="$2"; shift 2 ;;
        --kernel-flavor) KERNEL_FLAVOR="$2"; shift 2 ;;
        --config) CONFIG="$2"; shift 2 ;;
        --overlay) OVERLAY="$2"; shift 2 ;;
        --platform-modules-dir) PLATFORM_MODULES_DIR="$2"; shift 2 ;;
        --font) FONT="$2"; shift 2 ;;
        --mono) MONO="$2"; shift 2 ;;
        --mono-license) MONO_LICENSE="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

if [ -z "$BASE" ]; then
    echo "Error: --base is required" >&2
    usage >&2
    exit 1
fi

if [ -z "$OUT" ]; then
    echo "Error: --out is required" >&2
    usage >&2
    exit 1
fi

# Map the requested kernel flavor to a platform module folder.
case "$KERNEL_FLAVOR" in
    official)
        PLATFORM_OVERLAY="${PLATFORM_MODULES_DIR}/official"
        ;;
    6.6.163)
        PLATFORM_OVERLAY="${PLATFORM_MODULES_DIR}/6.6.163-403Forbidden-g28713455fa9d"
        ;;
    6.6.164)
        PLATFORM_OVERLAY="${PLATFORM_MODULES_DIR}/6.6.164-403Forbidden-g52adee3dc567"
        ;;
    hyperos4)
        PLATFORM_OVERLAY="${PLATFORM_MODULES_DIR}/hyperos4"
        ;;
    *)
        echo "Error: unknown kernel flavor: $KERNEL_FLAVOR" >&2
        echo "Supported: official, 6.6.163, 6.6.164" >&2
        exit 1
        ;;
esac

if [ ! -d "$PLATFORM_OVERLAY" ]; then
    echo "Error: platform modules folder not found: $PLATFORM_OVERLAY" >&2
    exit 1
fi

# Non-official flavors must provide matching kernel modules; refuse to build
# if the folder only contains placeholders.
if [ "$KERNEL_FLAVOR" != "official" ]; then
    if ! find "$PLATFORM_OVERLAY" -type f -name "*.ko" | grep -q .; then
        echo "Error: no .ko modules found in $PLATFORM_OVERLAY" >&2
        echo "Please add the matching mitee.ko, teeperf.ko, and ffa_v11.ko for $KERNEL_FLAVOR." >&2
        exit 1
    fi
fi

for f in "$BASE" "$CONFIG" "$OVERLAY" "$FONT" "$MONO" "$MONO_LICENSE"; do
    if [ ! -e "$f" ]; then
        echo "Error: missing required path: $f" >&2
        exit 1
    fi
done

if [ -z "$BINARY" ]; then
    echo "Building skyward binary..."
    cargo ndk -t arm64-v8a --platform 30 build --locked --release -p skyward
    BINARY="${REPO_ROOT}/target/aarch64-linux-android/release/skyward"
fi

if [ -z "$SYSTEM_INIT" ]; then
    echo "Building system-init binary..."
    RUSTFLAGS="-C target-feature=+crt-static" \
        cargo ndk -t arm64-v8a --platform 30 build --locked --release \
        -p skyward-system-init --target-dir "${REPO_ROOT}/target/system-init"
    SYSTEM_INIT="${REPO_ROOT}/target/system-init/aarch64-linux-android/release/system-init"
fi

for f in "$BINARY" "$SYSTEM_INIT"; do
    if [ ! -f "$f" ]; then
        echo "Error: binary not found: $f" >&2
        exit 1
    fi
done

# Ensure the Python lz4 module is available for repack.py.
python3 -c "import lz4.block" 2>/dev/null || {
    echo "Installing python lz4 package..."
    python3 -m pip install --user lz4
}

echo "Repacking vendor_boot image (kernel flavor: $KERNEL_FLAVOR)..."
python3 "${SCRIPT_DIR}/repack.py" \
    --base "$BASE" \
    --binary "$BINARY" \
    --system-init "$SYSTEM_INIT" \
    --config "$CONFIG" \
    --overlay "$OVERLAY" \
    --platform-overlay "$PLATFORM_OVERLAY" \
    --font "$FONT" \
    --mono "$MONO" \
    --mono-license "$MONO_LICENSE" \
    --out "$OUT"

echo "Done: $OUT"

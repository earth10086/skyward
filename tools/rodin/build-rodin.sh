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
CONFIG="${REPO_ROOT}/devices/rodin.toml"
OVERLAY="${REPO_ROOT}/devices/rodin/overlay"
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
  --config PATH        Path to devices/rodin.toml (default: $CONFIG)
  --overlay PATH       Path to ramdisk overlay directory (default: $OVERLAY)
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
        --config) CONFIG="$2"; shift 2 ;;
        --overlay) OVERLAY="$2"; shift 2 ;;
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

echo "Repacking vendor_boot image..."
python3 "${SCRIPT_DIR}/repack.py" \
    --base "$BASE" \
    --binary "$BINARY" \
    --system-init "$SYSTEM_INIT" \
    --config "$CONFIG" \
    --overlay "$OVERLAY" \
    --font "$FONT" \
    --mono "$MONO" \
    --mono-license "$MONO_LICENSE" \
    --out "$OUT"

echo "Done: $OUT"

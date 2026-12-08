#!/usr/bin/env bash
set -euo pipefail

# Apply device-specific patches before building.
# Run from the repository root or from tools/rodin.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ "$(basename "$SCRIPT_DIR")" == "rodin" ]]; then
    REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
else
    REPO_ROOT="$SCRIPT_DIR"
fi

PATCH_DIR="$REPO_ROOT/tools/rodin/patches"

if [[ ! -d "$PATCH_DIR" ]]; then
    echo "No patch directory: $PATCH_DIR"
    exit 0
fi

cd "$REPO_ROOT"

shopt -s nullglob
for patch in "$PATCH_DIR"/*.patch; do
    echo "Applying $(basename "$patch")..."
    if git apply --check "$patch" >/dev/null 2>&1; then
        git apply "$patch"
    else
        echo "Failed to apply $(basename "$patch")"
        git apply --check "$patch" || true
        exit 1
    fi
done

echo "All rodin patches applied."

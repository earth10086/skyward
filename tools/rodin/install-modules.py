#!/usr/bin/env python3
"""Install freshly built, kernel-matched .ko files into the rodin project.

Called by both the kernel-tracking workflow (which commits the result) and the
reusable build workflow (which packs the vendor_boot).  Two things happen:

1. Every built module whose name matches an existing .ko in the recovery
   overlay replaces that file, so the modules loaded by Skyward's services
   carry the new kernel's vermagic.
2. All built modules are written as a platform-fragment overlay, which
   repack.py injects into the stock platform ramdisk with --platform-overlay.

Modules in PROTECTED are never replaced: they are hand-picked assets whose
behaviour was verified on the device and whose provenance differs from the
MTK_kernel_device_modules tree.
"""

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

# focaltech_touch_rodin.ko: verified-working touch module from e1bac13, with
# the older 6.6.77 vermagic; conninfra.ko: stock module patched to shorten the
# unreachable pre-calibration wait from 60s to 3s (the WLAN startup fix).
PROTECTED = frozenset({"focaltech_touch_rodin.ko", "conninfra.ko"})


def vermagic(path: Path) -> str:
    try:
        out = subprocess.run(
            ["strings", str(path)], capture_output=True, text=True, check=False
        ).stdout
    except FileNotFoundError:
        return ""
    for line in out.splitlines():
        if "vermagic=" in line:
            return "vermagic=" + line.split("vermagic=", 1)[1]
    return ""


def summary_line(text: str) -> None:
    print(text)
    step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if step_summary:
        with open(step_summary, "a", encoding="utf-8") as f:
            f.write(text + "\n")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path, help="Directory with built *.ko files")
    parser.add_argument("--overlay", required=True, type=Path, help="Recovery ramdisk overlay directory")
    parser.add_argument("--platform-dir", required=True, type=Path, help="Platform fragment overlay directory")
    args = parser.parse_args()

    built = sorted(p for p in args.source.rglob("*.ko") if p.is_file())
    if not built:
        print(f"::error::no .ko files under {args.source}", file=sys.stderr)
        return 1

    overlay_index = {p.name: p for p in args.overlay.rglob("*.ko") if p.is_file()}

    replaced, protected, unmatched = [], [], []
    for ko in built:
        target = overlay_index.get(ko.name)
        if target is None:
            unmatched.append(ko.name)
        elif ko.name in PROTECTED:
            protected.append(ko.name)
        else:
            shutil.copyfile(ko, target)
            replaced.append(target.relative_to(args.overlay).as_posix())

    # A platform overlay must not carry modules left over from a previous
    # kernel release, otherwise repack.py would inject stale vermagic files.
    args.platform_dir.mkdir(parents=True, exist_ok=True)
    for old in args.platform_dir.glob("*.ko"):
        old.unlink()
    for ko in built:
        shutil.copyfile(ko, args.platform_dir / ko.name)
        os.chmod(args.platform_dir / ko.name, 0o644)

    summary_line(f"Built modules: {len(built)}")
    summary_line(f"vermagic: {vermagic(built[0]) or '(unavailable)'}")
    summary_line(f"Replaced in recovery overlay: {len(replaced)}")
    for name in replaced:
        summary_line(f"  - {name}")
    if protected:
        summary_line("Protected (left untouched): " + ", ".join(sorted(protected)))
    if unmatched:
        summary_line(f"No overlay counterpart for {len(unmatched)} modules (platform fragment only)")
    summary_line(f"Platform overlay: {args.platform_dir} ({len(built)} files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Resolve a Xiaomi_Rodin_Kernel_Enhance release for the tracking workflow.

Prints key=value lines in the GITHUB_OUTPUT format.  The kernel version is
derived from the AnyKernel3 asset name, so a release whose assets change shape
fails loudly rather than producing a mislabeled vendor_boot.
"""

import argparse
import json
import re

# Both the regular and the _noroot AnyKernel3 zip name the same kernel; the
# root-manager APK is not a kernel image.
ANYKERNEL3 = re.compile(r"AnyKernel3_(\d+\.\d+\.\d+)(?:_noroot)?\.zip")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release-json", required=True, help="Path to the GitHub release JSON")
    parser.add_argument("--record", required=True, help="Path to the last processed release record")
    parser.add_argument("--force", default="false", help="Rebuild even if already processed")
    args = parser.parse_args()

    with open(args.release_json, encoding="utf-8") as f:
        release = json.load(f)
    tag = release["tag_name"]

    assets = [a["name"] for a in release.get("assets", [])]
    versions = {m.group(1) for name in assets if (m := ANYKERNEL3.fullmatch(name))}
    if len(versions) != 1:
        raise SystemExit(f"::error::cannot derive a single kernel version from {assets}")
    version = versions.pop()

    record = ""
    try:
        with open(args.record, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    record = line.split()[0]
    except FileNotFoundError:
        pass

    changed = "true" if (args.force == "true" or record != tag) else "false"
    print(f"tag={tag}")
    print(f"version={version}")
    print(f"url={release['html_url']}")
    print(f"changed={changed}")
    print(f"::notice::release {tag} (Linux {version}), recorded='{record}', changed={changed}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

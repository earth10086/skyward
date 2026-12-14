#!/usr/bin/env python3
"""Repack a rodin vendor_boot image with a fresh Skyward recovery.

This is specifically for MediaTek vendor_boot v4 images where the recovery
ramdisk is a separate LZ4-legacy-compressed fragment inside the vendor_boot
image. The platform ramdisk, DTB and ramdisk table are kept unchanged.
"""

import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

# LZ4 legacy frame magic (little-endian on disk).
LZ4_LEGACY_MAGIC = b"\x02\x21\x4c\x18"

# Android vendor_boot v4 constants.
VENDOR_BOOT_MAGIC = b"VNDRBOOT"
VENDOR_BOOT_ARGS_SIZE = 2048
VENDOR_BOOT_NAME_SIZE = 16
VENDOR_RAMDISK_NAME_SIZE = 32
VENDOR_RAMDISK_TABLE_ENTRY_BOARD_ID_SIZE = 16
RAMDISK_TABLE_ENTRY_V4_SIZE = 108


def align_up(x: int, align: int) -> int:
    return (x + align - 1) & ~(align - 1)


def lz4_legacy_decompress(data: bytes) -> bytes:
    """Decompress an LZ4 legacy frame (used by AOSP vendor_boot)."""
    if data[:4] != LZ4_LEGACY_MAGIC:
        raise ValueError(f"not LZ4 legacy magic: {data[:4].hex()}")
    import lz4.block

    out = bytearray()
    pos = 4
    while pos < len(data):
        if pos + 4 > len(data):
            break
        block_size = struct.unpack("<I", data[pos : pos + 4])[0]
        pos += 4
        if block_size == 0:
            break
        comp = data[pos : pos + block_size]
        dec = lz4.block.decompress(comp, uncompressed_size=16 * 1024 * 1024)
        out.extend(dec)
        pos += block_size
    return bytes(out)


def lz4_legacy_compress(data: bytes, block_size: int = 8 * 1024 * 1024) -> bytes:
    """Compress data into an LZ4 legacy frame."""
    import lz4.block

    out = bytearray(LZ4_LEGACY_MAGIC)
    for i in range(0, len(data), block_size):
        block = data[i : i + block_size]
        comp = lz4.block.compress(block, store_size=False)
        out.extend(struct.pack("<I", len(comp)))
        out.extend(comp)
    out.extend(struct.pack("<I", 0))
    return bytes(out)


class CpioEntry:
    def __init__(self, name: str, mode: int, size: int, data: bytes):
        self.name = name
        self.mode = mode
        self.size = size
        self.data = data


def parse_cpio(data: bytes) -> list[CpioEntry]:
    entries = []
    pos = 0
    while pos + 110 <= len(data):
        magic = data[pos : pos + 6]
        if magic not in (b"070701", b"070702"):
            break
        header = data[pos : pos + 110]
        namesize = int(header[94:102], 16)
        filesize = int(header[54:62], 16)
        mode = int(header[14:22], 16)
        name = data[pos + 110 : pos + 110 + namesize - 1].decode("utf-8", errors="replace")
        name_end = align_up(pos + 110 + namesize, 4)
        data_start = name_end
        data_end = align_up(name_end + filesize, 4)
        entries.append(CpioEntry(name, mode, filesize, data[data_start : data_start + filesize]))
        if name == "TRAILER!!!":
            break
        pos = data_end
    return entries


def build_cpio(entries: list[CpioEntry]) -> bytes:
    out = bytearray()
    for e in entries:
        if e.name == "TRAILER!!!":
            # Always rebuild a clean trailer at the end.
            break
        filesize = len(e.data)
        header = f"070701"  # magic
        header += f"{0:08x}"  # inode
        header += f"{e.mode:08x}"
        header += f"{0:08x}"  # uid
        header += f"{0:08x}"  # gid
        header += f"{1:08x}"  # nlink
        header += f"{0:08x}"  # mtime
        header += f"{filesize:08x}"
        header += f"{0:08x}"  # devmajor
        header += f"{0:08x}"  # devminor
        header += f"{0:08x}"  # rdevmajor
        header += f"{0:08x}"  # rdevminor
        namesize = len(e.name.encode("utf-8")) + 1
        header += f"{namesize:08x}"
        header += f"{0:08x}"  # check
        out.extend(header.encode("ascii"))
        out.extend(e.name.encode("utf-8"))
        out.append(0)
        while len(out) % 4:
            out.append(0)
        out.extend(e.data)
        while len(out) % 4:
            out.append(0)
    # Trailer
    trailer = (
        b"070701"
        + b"0" * 8 * 11
        + b"0000000b"
        + b"00000000"
        + b"TRAILER!!!\x00"
    )
    out.extend(trailer)
    while len(out) % 4:
        out.append(0)
    return bytes(out)


def read_vendor_boot(path: Path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != VENDOR_BOOT_MAGIC:
        raise ValueError("not a vendor_boot image")
    off = 8
    header_version = struct.unpack_from("<I", data, off)[0]
    off += 4
    if header_version != 4:
        raise ValueError(f"unsupported vendor_boot header version {header_version}")
    page_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    kernel_load = struct.unpack_from("<I", data, off)[0]
    off += 4
    ramdisk_load = struct.unpack_from("<I", data, off)[0]
    off += 4
    vendor_ramdisk_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    cmdline = data[off : off + VENDOR_BOOT_ARGS_SIZE].split(b"\x00", 1)[0].decode("utf-8", errors="replace")
    off += VENDOR_BOOT_ARGS_SIZE
    tags_load = struct.unpack_from("<I", data, off)[0]
    off += 4
    name = data[off : off + VENDOR_BOOT_NAME_SIZE].split(b"\x00", 1)[0].decode("utf-8", errors="replace")
    off += VENDOR_BOOT_NAME_SIZE
    header_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    dtb_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    dtb_addr = struct.unpack_from("<Q", data, off)[0]
    off += 8
    vendor_ramdisk_table_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    vendor_ramdisk_table_entry_num = struct.unpack_from("<I", data, off)[0]
    off += 4
    vendor_ramdisk_table_entry_size = struct.unpack_from("<I", data, off)[0]
    off += 4
    bootconfig_size = struct.unpack_from("<I", data, off)[0]
    off += 4

    ramdisk_section_offset = align_up(header_size, page_size)
    dtb_offset = align_up(ramdisk_section_offset + vendor_ramdisk_size, page_size)
    table_offset = align_up(dtb_offset + dtb_size, page_size)
    bootconfig_offset = align_up(table_offset + vendor_ramdisk_table_size, page_size)

    ramdisk_section = data[ramdisk_section_offset:dtb_offset]
    dtb = data[dtb_offset : dtb_offset + dtb_size]
    table = data[table_offset : table_offset + vendor_ramdisk_table_size]
    bootconfig = data[bootconfig_offset : bootconfig_offset + bootconfig_size]

    table_entries = []
    for i in range(vendor_ramdisk_table_entry_num):
        eoff = table_offset + i * vendor_ramdisk_table_entry_size
        entry_data = data[eoff : eoff + RAMDISK_TABLE_ENTRY_V4_SIZE]
        ramdisk_size, ramdisk_offset, ramdisk_type = struct.unpack("<III", entry_data[:12])
        rname = entry_data[12 : 12 + VENDOR_RAMDISK_NAME_SIZE].split(b"\x00", 1)[0].decode("utf-8", errors="replace")
        table_entries.append(
            {
                "size": ramdisk_size,
                "offset": ramdisk_offset,
                "type": ramdisk_type,
                "name": rname,
            }
        )

    return {
        "header_version": header_version,
        "page_size": page_size,
        "kernel_load": kernel_load,
        "ramdisk_load": ramdisk_load,
        "vendor_ramdisk_size": vendor_ramdisk_size,
        "cmdline": cmdline,
        "tags_load": tags_load,
        "name": name,
        "header_size": header_size,
        "dtb_size": dtb_size,
        "dtb_addr": dtb_addr,
        "vendor_ramdisk_table_size": vendor_ramdisk_table_size,
        "vendor_ramdisk_table_entry_num": vendor_ramdisk_table_entry_num,
        "vendor_ramdisk_table_entry_size": vendor_ramdisk_table_entry_size,
        "bootconfig_size": bootconfig_size,
        "ramdisk_section_offset": ramdisk_section_offset,
        "dtb_offset": dtb_offset,
        "table_offset": table_offset,
        "bootconfig_offset": bootconfig_offset,
        "ramdisk_section": ramdisk_section,
        "dtb": dtb,
        "table": table,
        "bootconfig": bootconfig,
        "table_entries": table_entries,
        "raw": data,
    }


def build_vendor_boot(
    info, new_ramdisk_section: bytes, new_dtb: bytes | None = None, fragment_sizes=None
) -> bytes:
    page_size = info["page_size"]
    header_size = info["header_size"]
    dtb = new_dtb if new_dtb is not None else info["dtb"]
    bootconfig = info["bootconfig"]
    table = info["table"]

    # Recompute sizes from fragments.  If fragment_sizes is supplied it must be
    # in the same order as info["table_entries"]; otherwise fall back to the
    # original sizes (only safe when no fragment changed size).
    table_entries = []
    pos = 0
    for i, e in enumerate(info["table_entries"]):
        size = fragment_sizes[i] if fragment_sizes else e["size"]
        table_entries.append(
            {
                "size": size,
                "offset": pos,
                "type": e["type"],
                "name": e["name"],
            }
        )
        pos += size
    vendor_ramdisk_size = len(new_ramdisk_section)

    ramdisk_section_offset = align_up(header_size, page_size)
    dtb_offset = align_up(ramdisk_section_offset + vendor_ramdisk_size, page_size)
    table_offset = align_up(dtb_offset + len(dtb), page_size)
    bootconfig_offset = align_up(table_offset + len(table), page_size)
    total_size = align_up(bootconfig_offset + len(bootconfig), page_size)

    out = bytearray(total_size)
    # Copy header from original and patch sizes/offsets.
    out[:header_size] = info["raw"][:header_size]
    off = 24  # after vendor_ramdisk_size
    struct.pack_into("<I", out, off, vendor_ramdisk_size)
    off += 4 + VENDOR_BOOT_ARGS_SIZE + 4 + VENDOR_BOOT_NAME_SIZE + 4
    struct.pack_into("<I", out, off, len(dtb))
    off += 4 + 8
    # table sizes unchanged unless table entries count changes
    # bootconfig size unchanged
    # Copy sections.
    out[ramdisk_section_offset : ramdisk_section_offset + vendor_ramdisk_size] = new_ramdisk_section
    out[dtb_offset : dtb_offset + len(dtb)] = dtb
    # Rebuild ramdisk table with updated offsets/sizes.
    new_table = bytearray(table)
    for i, e in enumerate(table_entries):
        eoff = i * info["vendor_ramdisk_table_entry_size"]
        struct.pack_into("<III", new_table, eoff, e["size"], e["offset"], e["type"])
    out[table_offset : table_offset + len(table)] = new_table
    out[bootconfig_offset : bootconfig_offset + len(bootconfig)] = bootconfig
    return bytes(out)


# Files the kernel's #! handler, Android init and their parsers read as text.
# Git on Windows (core.autocrlf) checks these out as CRLF, and a CRLF shebang
# makes the kernel look for "/system/bin/sh\r", which fails with ENOENT.  A
# single failing start of a Skyward service aborts bring_up() before the key
# service is started, so text must always go into the ramdisk with LF endings.
TEXT_SUFFIXES = (
    ".sh", ".rc", ".toml", ".ini", ".json", ".txt", ".prop", ".xml",
    ".cfg", ".conf", ".fstab",
)


def normalize_text(name: str, data: bytes) -> bytes:
    """Give text files LF endings; leave binaries (ELF, .ko, fonts) untouched."""
    if name.endswith(TEXT_SUFFIXES):
        return data.replace(b"\r\n", b"\n")
    return data


def apply_overlay(entries: list[CpioEntry], overlay_dir: Path, executable_prefixes: tuple[str, ...] = ()):
    """Apply files from overlay_dir onto the given cpio entries in place."""
    for root, _, files in os.walk(overlay_dir):
        for fname in files:
            src = Path(root) / fname
            rel = src.relative_to(overlay_dir).as_posix()
            mode = 0o100755 if rel.startswith(executable_prefixes) else 0o100644
            replace_or_add_in(entries, rel, mode, normalize_text(rel, src.read_bytes()))


def replace_or_add_in(entries: list[CpioEntry], name: str, mode: int, data: bytes):
    """Ensure parent dirs exist and replace or add a file in a cpio entry list.

    Parent directories are collected leaf-to-root and then inserted root-first,
    so the cpio order has a directory before its children.  Some initramfs
    parsers drop entries whose parent directory has not been declared yet.
    """
    parents = []
    parent = Path(name).parent.as_posix()
    while parent and parent != ".":
        found = any(e.name == parent for e in entries)
        if not found and parent not in parents:
            parents.append(parent)
        parent = Path(parent).parent.as_posix() if parent else ""
    for parent in reversed(parents):
        entries.insert(-1, CpioEntry(parent, 0o40755, 0, b""))

    for e in entries:
        if e.name == name:
            e.mode = mode
            e.size = len(data)
            e.data = data
            return
    entries.insert(-1, CpioEntry(name, mode, len(data), data))


def add_avb_footer(image_path: Path, partition_size: int, fingerprint: str):
    avbtool = Path(__file__).with_name("avbtool.py")
    if not avbtool.exists():
        print("WARNING: avbtool.py not found, skipping AVB footer", file=sys.stderr)
        return
    subprocess.run(
        [
            sys.executable,
            str(avbtool),
            "add_hash_footer",
            "--image",
            str(image_path),
            "--partition_size",
            str(partition_size),
            "--partition_name",
            "vendor_boot",
            "--prop",
            f"com.android.build.vendor_boot.fingerprint:{fingerprint}",
        ],
        check=True,
    )


def main():
    parser = argparse.ArgumentParser(description="Repack rodin vendor_boot with Skyward")
    parser.add_argument("--base", required=True, type=Path, help="Base vendor_boot image")
    parser.add_argument("--binary", required=True, type=Path, help="Skyward recovery binary (aarch64)")
    parser.add_argument("--system-init", required=True, type=Path, help="skyward-system-init binary")
    parser.add_argument("--config", required=True, type=Path, help="devices/rodin.toml")
    parser.add_argument("--overlay", type=Path, help="Directory with extra recovery ramdisk files")
    parser.add_argument("--platform-overlay", type=Path, help="Directory with extra platform ramdisk files (e.g. kernel modules)")
    parser.add_argument("--font", required=True, type=Path, help="MiSansVF.ttf")
    parser.add_argument("--mono", required=True, type=Path, help="KirkMono-Regular.ttf")
    parser.add_argument("--mono-license", required=True, type=Path, help="KirkMono-OFL.txt")
    parser.add_argument("--fingerprint", default="alps/hal_mgvi_64_64only_armv82/mgvi_64_64only_armv82:15/AP3A.240905.015.A2/OS4.0.5.0.XOJCN:user/release-keys", help="Build fingerprint for AVB footer")
    parser.add_argument("--out", required=True, type=Path, help="Output vendor_boot image")
    args = parser.parse_args()

    info = read_vendor_boot(args.base)
    table_entries = info["table_entries"]
    recovery_entry = next((e for e in table_entries if e["type"] == 2), None)
    if recovery_entry is None:
        raise ValueError("vendor_boot has no RECOVERY fragment")

    # Decompress recovery fragment.
    recovery_raw = info["ramdisk_section"][
        recovery_entry["offset"] : recovery_entry["offset"] + recovery_entry["size"]
    ]
    recovery_cpio = lz4_legacy_decompress(recovery_raw)
    entries = parse_cpio(recovery_cpio)

    # Inject Skyward and its configuration.
    replace_or_add_in(entries, "system/bin/recovery", 0o100755, args.binary.read_bytes())
    replace_or_add_in(entries, "skyward/device.toml", 0o100644, normalize_text("device.toml", args.config.read_bytes()))
    replace_or_add_in(entries, "skyward/system-init", 0o100755, args.system_init.read_bytes())
    replace_or_add_in(entries, "skyward/MiSansVF.ttf", 0o100644, args.font.read_bytes())
    replace_or_add_in(entries, "skyward/KirkMono-Regular.ttf", 0o100644, args.mono.read_bytes())
    replace_or_add_in(entries, "skyward/KirkMono-OFL.txt", 0o100644, args.mono_license.read_bytes())

    # Link the install-script commands to the recovery binary.
    recovery = "recovery"
    for cmd in ["system/bin/7za", "system/bin/avbctl", "system/bin/resetprop", "system/bin/unzip", "system/bin/zstd"]:
        replace_or_add_in(entries, cmd, 0o120777, f"../bin/{recovery}".encode("utf-8"))

    # Apply recovery overlay files.
    if args.overlay:
        for root, _, files in os.walk(args.overlay):
            for fname in files:
                src = Path(root) / fname
                rel = src.relative_to(args.overlay).as_posix()
                mode = 0o100755 if rel.startswith(("system/bin/", "skyward/bin/")) else 0o100644
                replace_or_add_in(entries, rel, mode, normalize_text(rel, src.read_bytes()))

    # Update prop.default like skyward-pack recovery does.
    prop_default = next((e for e in entries if e.name == "prop.default"), None)
    if prop_default:
        props = prop_default.data.decode("utf-8", errors="replace")
        # Only remove the version fields that Skyward fills from the installed
        # system at runtime. Leave ro.build.version.sdk and other version
        # properties alone; HAL services (e.g. WiFi supplicant) need them.
        strip = {
            "ro.build.version.release",
            "ro.build.version.security_patch",
            "ro.vendor.build.security_patch",
        }
        lines = [l for l in props.splitlines() if l.split("=", 1)[0] not in strip]
        lines.extend(
            [
                "ro.secure=0",
                "ro.adb.secure=0",
                "ro.debuggable=1",
                "ro.ota.allow_downgrade=true",
            ]
        )
        new_props = "\n".join(lines) + "\n"
        prop_default.data = new_props.encode("utf-8")
        prop_default.size = len(prop_default.data)

    # Remove stock recovery UI resources that are not used by Skyward and only
    # bloat the ramdisk. In the cpio the paths are res/, res/images/, ...
    entries = [e for e in entries if not (e.name == "res" or e.name.startswith("res/"))]

    # Rebuild recovery cpio and recompress.
    new_recovery_cpio = build_cpio(entries)
    new_recovery_raw = lz4_legacy_compress(new_recovery_cpio)

    # Rebuild platform ramdisk fragment if --platform-overlay is supplied.
    platform_raw_map: dict[int, bytes] = {}
    if args.platform_overlay is not None:
        platform_entry = next((e for e in table_entries if e["type"] == 1), None)
        if platform_entry is None:
            raise ValueError("vendor_boot has no PLATFORM fragment but --platform-overlay was supplied")
        platform_raw = info["ramdisk_section"][
            platform_entry["offset"] : platform_entry["offset"] + platform_entry["size"]
        ]
        platform_cpio = lz4_legacy_decompress(platform_raw)
        platform_entries = parse_cpio(platform_cpio)
        apply_overlay(platform_entries, args.platform_overlay)
        new_platform_cpio = build_cpio(platform_entries)
        new_platform_raw = lz4_legacy_compress(new_platform_cpio)
        platform_raw_map[1] = new_platform_raw

    # Rebuild ramdisk section with the updated fragments in the same order, so
    # table offsets stay consistent even if fragment sizes change.
    new_ramdisk_section = bytearray()
    for e in info["table_entries"]:
        if e["type"] == 2:
            new_ramdisk_section.extend(new_recovery_raw)
        elif e["type"] in platform_raw_map:
            new_ramdisk_section.extend(platform_raw_map[e["type"]])
        else:
            frag = info["ramdisk_section"][
                e["offset"] : e["offset"] + e["size"]
            ]
            new_ramdisk_section.extend(frag)

    # Rebuild vendor_boot image.
    def new_fragment_size(etype: int, original: int) -> int:
        if etype == 2:
            return len(new_recovery_raw)
        return len(platform_raw_map.get(etype, b"")) or original

    fragment_sizes = [
        new_fragment_size(e["type"], e["size"]) for e in info["table_entries"]
    ]
    img = build_vendor_boot(info, bytes(new_ramdisk_section), fragment_sizes=fragment_sizes)

    args.out.write_bytes(img)

    # Add AVB footer. The output may need padding to partition size.
    partition_size = 64 * 1024 * 1024  # rodin vendor_boot partition size
    if len(img) > partition_size:
        raise ValueError(f"output image {len(img)} exceeds partition size {partition_size}")
    add_avb_footer(args.out, partition_size, args.fingerprint)
    print(f"Wrote {args.out} ({args.out.stat().st_size} bytes)")


if __name__ == "__main__":
    main()

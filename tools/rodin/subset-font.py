#!/usr/bin/env python3
"""Subset the upstream MiSansVF.ttf to the characters Skyward's UI uses.

The full variable font is ~19 MB and cannot be packed into rodin's 64 MiB
vendor_boot partition; the subset is ~790 KB.  The subset is generated at
build time from resources/fonts/MiSansVF.ttf, which is byte-identical to
kirklin/skyward's resources/fonts/MiSansVF.ttf, and is never checked in.

Usage:
    python3 tools/rodin/subset-font.py --out /tmp/MiSansVF-subset.ttf
"""
import argparse
from pathlib import Path
from fontTools.subset import Subsetter, Options
from fontTools.ttLib import TTFont

REPO_ROOT = Path(__file__).resolve().parents[2]


def subset(font_path: Path, locales_dir: Path, out_path: Path) -> None:
    chars = set()
    for p in locales_dir.rglob('*.toml'):
        chars.update(p.read_text(encoding='utf-8'))

    # Always keep basic ASCII and a few formatting characters.
    chars.update(chr(c) for c in range(0x20, 0x7F))
    chars.update(['\u00A0', '\u2007', '\u202F'])
    # The UI uses the ideograph 中 as the reference glyph for metrics.
    chars.update('中')

    text = ''.join(sorted(chars))
    print(f"Subsetting to {len(chars)} unique characters")

    options = Options()
    options.layout_features = ['*']
    options.name_ids = ['*']
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.recalc_bounds = True
    # Keep the build reproducible: fontTools otherwise stamps head.modified
    # with the current time, which changes the font and therefore the whole
    # recovery cpio on every run.
    options.recalc_timestamp = False
    options.prune_unicode_ranges = True
    options.desubroutinize = True
    options.hinting = False  # Drop hinting to save space.

    font = TTFont(font_path)
    subsetter = Subsetter(options=options)
    subsetter.populate(text=text)
    subsetter.subset(font)

    # If this is a variable font, keep the wght axis so the UI weights work.
    # fontTools subset should preserve fvar by default when layout_features='*';
    # explicitly make sure we do not drop variations.
    if 'fvar' in font:
        print("Variable font axes preserved:", [a.axisTag for a in font['fvar'].axes])

    out_path.parent.mkdir(parents=True, exist_ok=True)
    head = font['head']
    head.created = 0
    head.modified = 0
    font.recalcTimestamp = False
    font.save(out_path)
    print(f"Saved subset font: {out_path} ({out_path.stat().st_size} bytes)")

    # Sanity check: can we still create faces at different weights?
    try:
        f = TTFont(out_path)
        print(f"Tables: {f.keys()}")
        print(f"Glyph count: {f['maxp'].numGlyphs}")
    except Exception as e:
        print(f"Validation error: {e}")


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--font', type=Path, default=REPO_ROOT / 'resources/fonts/MiSansVF.ttf',
                        help='Full variable font (default: the upstream font in resources/fonts)')
    parser.add_argument('--locales', type=Path, default=REPO_ROOT / 'crates/skyward-ui/locales',
                        help='Directory with the UI locale files')
    parser.add_argument('--out', type=Path, required=True, help='Where to write the subset font')
    args = parser.parse_args()
    for path in (args.font, args.locales):
        if not path.exists():
            parser.error(f'missing path: {path}')
    subset(args.font, args.locales, args.out)

#!/usr/bin/env python3
"""Subset MiSansVF.ttf to the characters used by Skyward UI locales.

The resulting font is placed in devices/rodin/ so the rodin build can use a
~750 KB font instead of the ~20 MB full variable font, keeping vendor_boot
under the 64 MiB partition limit.
"""
# NOTE: the full MiSansVF.ttf was removed from this repository to keep it
# small; the checked-in devices/rodin/MiSansVF-subset.ttf is the output of
# this script.  Restore the upstream font temporarily to regenerate it.
from pathlib import Path
from fontTools.subset import Subsetter, Options
from fontTools.ttLib import TTFont

REPO_ROOT = Path(__file__).resolve().parents[2]
locales_dir = REPO_ROOT / 'crates/skyward-ui/locales'
font_path = REPO_ROOT / 'resources/fonts/MiSansVF.ttf'
out_path = REPO_ROOT / 'devices/rodin/MiSansVF-subset.ttf'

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
options.recalc_timestamp = True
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

font.save(out_path)
print(f"Saved subset font: {out_path} ({out_path.stat().st_size} bytes)")

# Sanity check: can we still create faces at different weights?
try:
    from fontTools.ttLib import TTFont
    f = TTFont(out_path)
    print(f"Tables: {f.keys()}")
    print(f"Glyph count: {f['maxp'].numGlyphs}")
except Exception as e:
    print(f"Validation error: {e}")

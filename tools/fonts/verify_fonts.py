#!/usr/bin/env python3
"""Check that the shipped fonts cover the characters the UI uses.

Run from the repository root:

    python tools/fonts/verify_fonts.py
"""

from __future__ import annotations

import sys
from pathlib import Path

from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[2]
FONT_DIR = ROOT / "assets" / "fonts"

# CJK text must live in the CJK fonts; symbols may come from either fallback.
CJK_REQUIRED = "厉顾"
SYMBOLS_REQUIRED = "ℹ⌨⏳⏻▸►◄◈⚙✕✖⬤📁📄📖📚📝📶🔦🌊👣🎞"


def _cmap(path: Path) -> set[int]:
    return set(TTFont(path, lazy=True).getBestCmap() or {})


def check_all() -> bool:
    ok = True
    for name in ("NotoSansSC-Regular.otf", "NotoSansSC-Bold.otf"):
        path = FONT_DIR / name
        cmap = _cmap(path)
        missing = [c for c in CJK_REQUIRED if ord(c) not in cmap]
        print(f"{name}: {len(cmap)} chars, cjk missing: {''.join(missing) or '-'}")
        ok = ok and not missing

    fallback = set()
    for name in ("NotoSansSymbols2-Subset.ttf", "NotoEmoji-Subset.ttf"):
        path = FONT_DIR / name
        if not path.exists():
            print(f"missing font: {path}")
            ok = False
            continue
        cmap = _cmap(path)
        fallback |= cmap
        print(f"{name}: {len(cmap)} chars")
    missing = [c for c in SYMBOLS_REQUIRED if ord(c) not in fallback]
    print(f"symbol fallbacks missing: {''.join(missing) or '-'}")
    ok = ok and not missing
    return ok


if __name__ == "__main__":
    sys.exit(0 if check_all() else 1)

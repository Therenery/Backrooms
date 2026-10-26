#!/usr/bin/env python3
"""Re-subset the shipped Noto Sans SC fonts and build the symbol fallbacks.

The CJK fonts under assets/fonts are subsets of the full Noto Sans SC OTFs
(OFL). This script keeps every codepoint the current fonts already map, adds
the characters that gameplay copy needs, and writes the result back. It also
subsets Noto Sans Symbols 2 and Noto Emoji down to the UI symbols that the
CJK font does not cover (hourglass, power, arrows, folder icons...).

Usage (from the repository root):

    python tools/fonts/subset_fonts.py --source-dir F:/__AI__/_shared

--source-dir must contain the full NotoSansSC-Regular.otf and
NotoSansSC-Bold.otf. Download them from Google Fonts / notofonts if the
backup is gone. The two symbol sources are fetched once into
tools/fonts/.cache and then reused.

Run tools/fonts/verify_fonts.py afterwards (or pass --verify) to check the
exact character coverage the UI relies on.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
FONT_DIR = ROOT / "assets" / "fonts"
CACHE_DIR = Path(__file__).resolve().parent / ".cache"

# Characters used by the game UI that the old subset was missing.
EXTRA_CHARS = "厉顾ℹ⌨⏳⏻▸►◄◈⚙✕✖⬤📁📄📖📚📝📶🔦🌊👣🎞"

SYMBOLS_URL = "https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssymbols2/NotoSansSymbols2-Regular.ttf"
EMOJI_URL = "https://raw.githubusercontent.com/google/fonts/main/ofl/notoemoji/NotoEmoji%5Bwght%5D.ttf"

CJK_FILES = {
    "Regular": "NotoSansSC-Regular.otf",
    "Bold": "NotoSansSC-Bold.otf",
}


def download(url: str, dest: Path) -> Path:
    if dest.exists() and dest.stat().st_size > 0:
        return dest
    dest.parent.mkdir(parents=True, exist_ok=True)
    print(f"download {url} -> {dest}")
    urllib.request.urlretrieve(url, dest)
    return dest


def pyftsubset(source: Path, output: Path, codepoints: set[int]) -> None:
    if not codepoints:
        raise SystemExit(f"{source}: empty glyph set")
    unicodes = ",".join(f"U+{cp:04X}" for cp in sorted(codepoints))
    cmd = [
        sys.executable,
        "-m",
        "fontTools.subset",
        str(source),
        f"--unicodes={unicodes}",
        f"--output-file={output}",
        "--name-IDs=*",
        "--name-languages=*",
    ]
    print(f"subset {source.name} -> {output.name} ({len(codepoints)} chars)")
    subprocess.run(cmd, check=True)


def font_cmap(path: Path) -> set[int]:
    return set(TTFont(path, lazy=True).getBestCmap() or {})


def subset_cjk(source_dir: Path) -> None:
    extras = {ord(c) for c in EXTRA_CHARS}
    for weight, name in CJK_FILES.items():
        current = FONT_DIR / name
        source = source_dir / name
        if not source.exists():
            raise SystemExit(
                f"missing {source}; pass --source-dir with the full Noto Sans SC OTFs"
            )
        if not current.exists():
            raise SystemExit(f"missing {current}; the shipped subset is the glyph baseline")
        codepoints = font_cmap(current) | extras
        pyftsubset(source, current, codepoints)


def subset_symbols() -> None:
    needed = {ord(c) for c in EXTRA_CHARS}
    symbols_src = download(SYMBOLS_URL, CACHE_DIR / "NotoSansSymbols2-Regular.ttf")
    pyftsubset(symbols_src, FONT_DIR / "NotoSansSymbols2-Subset.ttf", needed)

    emoji_src = download(EMOJI_URL, CACHE_DIR / "NotoEmoji-VF.ttf")
    with tempfile.TemporaryDirectory() as tmp:
        # The source is a variable font whose default instance is fine, but the
        # rest of the project ships static weights (Godot does not always apply
        # variation axes), so pin wght=400 before subsetting.
        static = Path(tmp) / "NotoEmoji-Static.ttf"
        font = TTFont(emoji_src)
        if "fvar" in font:
            instantiateVariableFont(font, {"wght": 400}, inplace=True)
        font.save(static)
        pyftsubset(static, FONT_DIR / "NotoEmoji-Subset.ttf", needed)


def verify() -> bool:
    from verify_fonts import check_all  # noqa: PLC0415

    return check_all()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--source-dir",
        type=Path,
        required=True,
        help="directory containing the full NotoSansSC-Regular.otf / -Bold.otf",
    )
    parser.add_argument("--skip-symbols", action="store_true")
    parser.add_argument("--verify", action="store_true")
    args = parser.parse_args()

    if not (args.source_dir / CJK_FILES["Regular"]).exists():
        raise SystemExit(f"--source-dir has no {CJK_FILES['Regular']}: {args.source_dir}")
    subset_cjk(args.source_dir)
    if not args.skip_symbols:
        subset_symbols()
    if args.verify:
        return 0 if verify() else 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

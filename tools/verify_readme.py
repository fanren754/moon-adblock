#!/usr/bin/env python3
"""Verify that the Quick Start code fence in README.md matches readme_test.mbt."""

from pathlib import Path
import sys


def check_doc(path: Path, marker: str, expected: str) -> bool:
    text = path.read_text(encoding="utf-8").replace("\r\n", "\n")
    if marker not in text:
        sys.stderr.write(f"missing {marker.strip()!r} section in {path.name}\n")
        return False
    section = text.split(marker, 1)[1]
    fence_start = "```moonbit\n"
    if fence_start not in section:
        sys.stderr.write(f"missing ```moonbit code fence in {path.name}\n")
        return False
    block = section.split(fence_start, 1)[1]
    fence_end = "\n```"
    if fence_end not in block:
        sys.stderr.write(f"unterminated ```moonbit code fence in {path.name}\n")
        return False
    snippet = block.split(fence_end, 1)[0]
    if snippet != expected:
        sys.stderr.write(f"{path.name} Quick Start block differs from readme_test.mbt\n")
        return False
    return True


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    expected = (root / "readme_test.mbt").read_text(encoding="utf-8").replace("\r\n", "\n").rstrip()
    ok_zh = check_doc(root / "README.md", "## 快速上手\n", expected)
    ok_en = check_doc(root / "README.en.md", "## Quick Start\n", expected)
    if not (ok_zh and ok_en):
        return 1
    print("README.md and README.en.md Quick Start blocks match readme_test.mbt.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

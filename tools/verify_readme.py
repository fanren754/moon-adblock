#!/usr/bin/env python3
"""Verify that the Quick Start code fence in README.md matches readme_test.mbt."""

from pathlib import Path
import sys


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    readme = (root / "README.md").read_text(encoding="utf-8").replace("\r\n", "\n")
    test = (root / "readme_test.mbt").read_text(encoding="utf-8").replace("\r\n", "\n")

    marker = "## 快速上手\n"
    if marker not in readme:
        sys.stderr.write("missing '## 快速上手' section in README.md\n")
        return 1
    section = readme.split(marker, 1)[1]
    fence_start = "```moonbit\n"
    if fence_start not in section:
        sys.stderr.write("missing ```moonbit code fence in README.md\n")
        return 1
    block = section.split(fence_start, 1)[1]
    fence_end = "\n```"
    if fence_end not in block:
        sys.stderr.write("unterminated ```moonbit code fence in README.md\n")
        return 1
    snippet = block.split(fence_end, 1)[0]

    if snippet != test.rstrip():
        sys.stderr.write("README.md Quick Start block differs from readme_test.mbt\n")
        return 1
    print("README.md Quick Start matches readme_test.mbt.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

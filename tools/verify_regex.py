#!/usr/bin/env python3
"""Replay the pinned 202612280511 regex corpus without vendoring list data.

Pass a directory containing easylist.txt and easyprivacy.txt. CPython 3.11+
builds witnesses from regex syntax, Node supplies the expected booleans.
The full fixture hash pins the prior independent ABP comparison.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
from re import _parser
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FILES = {
    "easylist": "bd22a91f04efcb2d50bd64ed11812b3530835241e2d742b635e1f5a134f77c70",
    "easyprivacy": "eccbdfcb91bfcccb84fb86cfc8ebbdbc9333a021b2a9ff4b7fc49f27e6fa51b9",
}
CORPUS = "e47c0480d02574749094bf634be6d74fa11c1340c7eda50ce552a222453d77a0"


def witness(sequence, variant):
    """Pick a short witness and a second branch/boundary for these snapshots."""
    chunks = []
    for code, value in sequence:
        op = str(code)
        if op == "LITERAL":
            part = chr(value)
        elif op == "SUBPATTERN":
            part = witness(value[-1], variant)
        elif op == "BRANCH":
            part = witness(value[1][-variant], variant)
        elif op == "IN":
            part = witness([value[-variant]], variant)
        elif op == "RANGE":
            part = chr(value[variant])
        elif op == "CATEGORY":
            part = "7" if str(value) == "CATEGORY_DIGIT" else "a"
        elif op == "ANY":
            part = "x"
        elif op == "AT":
            continue
        elif op in ("MAX_REPEAT", "MIN_REPEAT"):
            part = witness(value[2], variant) * min(value[0] + variant, value[1])
        else:
            raise ValueError(f"unexpected regex syntax {op}")
        chunks.append(part)
    return "".join(chunks)


def corpus(folder):
    data = []
    for name, digest in FILES.items():
        raw = (folder / (name + ".txt")).read_bytes()
        if hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError(f"expected the pinned {name} snapshot")
        for line, text in enumerate(raw.decode("utf-8-sig").splitlines(), 1):
            match = re.fullmatch(r"/(.+)/(?:\$([\w~+-]+(?:=.*|,.*)?))?", text.removeprefix("@@"))
            if not match:
                continue
            pattern, options = match.groups()
            seeds = []
            for variant in (0, 1):
                url = witness(_parser.parse(pattern), variant)
                if not url.startswith(("http", "about:")):
                    url = "https://img.example.org" + url
                seeds.extend([url, url.upper(), url[:-1], url + "?q=1", "z" + url,
                              url.replace("http", "ftp"), url[:len(url) // 2]])
            seeds.extend(["", "https://example.org/abc.js"])
            flags = "" if "match-case" in (options or "") else "i"
            data.append([f"{name}_{line}", pattern, flags, seeds])
    oracle = """
const rows = JSON.parse(require("fs").readFileSync(0, "utf8"));
for (const row of rows) {
    const rx = new RegExp(row[1], row[2]);
    row[3] = row[3].map(url => [url, rx.test(url)]);
}
process.stdout.write(JSON.stringify(rows));
"""
    rows = json.loads(subprocess.check_output(
        ["node", "-e", oracle], input=json.dumps(data).encode()
    ))
    if hashlib.sha256(json.dumps(rows, separators=(",", ":")).encode()).hexdigest() != CORPUS:
        raise ValueError("generated samples or oracle results differ from the pinned corpus")
    return rows


TEST = r"""
///|
fn check_snapshot(
  label : String,
  filter : String,
  samples : Array[(String, Bool)],
) -> Int32 raise {
  let engine = compile(filter).unwrap()
  guard engine.network.fallback is [{pattern: Regex(_, _, re), ..}] else {
    fail("expected a compiled regex for \{label}")
  }
  let mut public_checks = 0
  for i, sample in samples {
    let (url, expected) = sample
    if regex_matches(re, url) != expected {
      fail("regex result mismatch for \{label} sample \{i}")
    }
    // The corpus deliberately includes empty strings, incomplete URLs and
    // unsupported schemes. Never coerce these into well-formed requests.
    if request_from_url(id=label, url~, source_url="https://source.example/",
      resource=Script, party=ThirdParty) is Ok(req) && req.url == url {
      let ev = explain(engine, req)
      if expected {
        assert_true(ev is { decision: Block, block_line: Some(1), allow_line: None, })
      } else {
        assert_true(ev is { decision: NoMatch, block_line: None, allow_line: None, })
      }
      public_checks += 1
    }
  }
  public_checks
}

///|
test "pinned ABP regex comparisons" {
  let mut public_checks = 0
"""


def test_source(rows):
    parts = [TEST]
    for label, body, flags, samples in rows:
        filt = "/" + body + "/" + ("" if flags == "i" else "$match-case")
        parts.append(f'  public_checks += check_snapshot("{label}", {json.dumps(filt)}, [')
        for url, expected in samples:
            parts.append(f"    ({json.dumps(url)}, {json.dumps(expected)}),")
        parts.append("  ])")
    parts.extend(['  assert_true(public_checks > 0)',
                  r'  println("Regex bodies 30/30, samples 480/480, public evidence \{public_checks}")',
                  '}'])
    return "\n".join(parts) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshots", type=Path)
    args = parser.parse_args()
    source = test_source(corpus(args.snapshots))
    # Compile the current library in isolation. No generated test or third-party
    # list fragment is written into the project or the Mooncakes archive.
    with tempfile.TemporaryDirectory(prefix="moon-adblock-regex-") as tmp:
        for file in [ROOT / "moon.mod", ROOT / "moon.pkg", *ROOT.glob("*.mbt")]:
            shutil.copyfile(file, Path(tmp) / file.name)
        test = Path(tmp) / "snapshot_wbtest.mbt"
        test.write_text(source, encoding="utf-8")
        for target in ("wasm", "wasm-gc", "js", "native"):
            print(target, flush=True)
            subprocess.run(["moon", "test", test.name, "--deny-warn",
                            "--target", target], cwd=tmp, check=True)


if __name__ == "__main__":
    main()

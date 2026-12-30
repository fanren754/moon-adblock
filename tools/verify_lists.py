#!/usr/bin/env python3
"""Audit both pinned lists with the current MoonBit library. CPython 3.11+, Node 22+."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from verify_regex import FILES, ROOT, corpus

# The last two fields are subsets, never terms in the line partition.
FIELDS = ("lines blank comments headers blocking allowing cosmetic_hiding "
          "cosmetic_allowing duplicates unsupported invalid skipped_exceptions regex_rules").split()
STATS = {
    "easylist": (86492, 0, 277, 1, 60467, 753, 23971, 343, 1, 679, 0, 1, 23),
    "easyprivacy": (58047, 0, 782, 1, 56300, 864, 2, 0, 5, 91, 2, 2, 7),
}
CODES = {
    "easylist": dict(UnsupportedCosmetic=352, UnsupportedDomain=316, UnsupportedAction=10,
                     UnsupportedOption=1, DuplicateRule=1),
    "easyprivacy": dict(UnsupportedCosmetic=51, UnsupportedDomain=1, UnsupportedAction=26,
                        UnsupportedOption=13, InvalidDomain=2, DuplicateRule=5),
}
BATCH = {"easylist": (24, 0, 1635840), "easyprivacy": (6, 0, 240)}

# The temporary compiler input is constant. Lists and regex witnesses reach
# the executable only via stdin. No filter, URL or selector is logged.
DRIVER = r"""
extern "js" fn load_list() -> String =
  #| () => {
  #|   globalThis.audit = JSON.parse(process.getBuiltinModule("fs").readFileSync(0, "utf8"))
  #|   return globalThis.audit.text
  #| }

extern "js" fn now() -> Double =
  #| () => performance.now()

extern "js" fn sample(line : Int, i : Int) -> String =
  #| (line, i) => globalThis.audit.samples[line][i][0]

extern "js" fn expected(line : Int, i : Int) -> Bool =
  #| (line, i) => globalThis.audit.samples[line][i][1]

fn main {
  let text = load_list()
  let start = now()
  let report = compile_list(text)
  let elapsed = now() - start
  let s = report.stats
  let engine = report.engine
  guard !report.complete &&
    network_rule_count(engine) == s.blocking + s.allowing &&
    cosmetic_rule_count(engine) == s.cosmetic_hiding + s.cosmetic_allowing else {
    abort("unexpected import result")
  }
  println("compile \{elapsed}")
  let bytes = engine.to_bytes()
  let restored = Engine::from_bytes(bytes).unwrap()
  guard restored.to_bytes() == bytes else { abort("non-deterministic snapshot") }
  println("snapshot \{bytes.length()}")
  println("stats \{s.lines} \{s.blank} \{s.comments} \{s.headers} \{s.blocking} \{s.allowing} \{s.cosmetic_hiding} \{s.cosmetic_allowing} \{s.duplicates} \{s.unsupported} \{s.invalid} \{s.skipped_exceptions} \{s.regex_rules}")
  for d in report.diagnostics {
    println("diag \{d.severity} \{d.code} \{d.line} \{d.column}")
  }
  let mut checked = 0
  for rule in restored.network.fallback {
    if rule.pattern is Regex(_, _, re) {
      for i in 0..<16 {
        if regex_matches(re, sample(rule.line, i)) != expected(rule.line, i) {
          abort("regex mismatch")
        }
        checked += 1
      }
    }
  }
  println("samples \{checked}")
  let types : Array[ResourceType] = [Script, Image, Stylesheet, Object, XmlHttpRequest,
    Subdocument, Font, Media, WebSocket, WebRtc, Ping, WebBundle, Other, Popup, Document]
  let batch = Array::makei(120, i => {
    let host = ["cdn.example.net", "ads.example.org", "12.34.56.78:8080", "media.example.com"][i % 4]
    let path = ["/banner42.js", "/ad?x=1", "/pixel.gif", "/static/app.css", "/track/collect", "/video", "/assets/news"][i % 7]
    let req = request_from_url(id=i.to_string(), url="https://" + host + path,
      source_url="https://news.example.org/read?id=\{i}", resource=types[i % 15],
      party=if i % 4 == 1 { FirstParty } else { ThirdParty }).unwrap()
    (req, req.page())
  })
  let started = now()
  let results = batch.map(pair => {
    let (req, page) = pair
    let policy = page_policy(engine, page)
    (explain_with_policy(engine, req, policy), cosmetics_with_policy(engine, page, policy))
  })
  let query = now() - started
  let mut blocks = 0
  let mut allows = 0
  let mut selectors = 0
  for i, pair in batch {
    let (req, page) = pair
    let (net, css) = results[i]
    guard net == explain(engine, req) && css == cosmetics(engine, page) else {
      abort("explicit and automatic policies disagree")
    }
    guard net == explain(restored, req) && css == cosmetics(restored, page) else {
      abort("snapshot replay mismatch")
    }
    if net.decision is Block { blocks += 1 }
    if net.decision is Allow { allows += 1 }
    selectors += css.selectors.length()
  }
  println("batch \{blocks} \{allows} \{selectors}")
  println("query \{query}")
}
"""


def build(work):
    for path in [ROOT / "moon.mod", *ROOT.glob("*.mbt")]:
        if not path.name.endswith("test.mbt"):
            shutil.copyfile(path, work / path.name)
    pkg = (ROOT / "moon.pkg").read_text(encoding="utf8")
    (work / "moon.pkg").write_text(pkg + '\npkgtype(kind: "executable")\n', encoding="utf8")
    (work / "main.mbt").write_text(DRIVER, encoding="utf8")
    output = subprocess.check_output(
        ["moon", "build", "--target", "js", "--release", "--deny-warn", "--output-json"],
        cwd=work, encoding="utf8")
    return next(row["path"] for row in map(json.loads, output.splitlines())
                if row.get("$message_type") == "artifact")


def run(driver, text, samples):
    payload = json.dumps({"text": text, "samples": samples}).encode()
    output = subprocess.check_output(["node", driver], input=payload)
    values, diagnostics = {}, []
    for line in output.decode().splitlines():
        key, *items = line.split()
        if key == "diag":
            severity, code, number, col = items
            diagnostics.append((severity, code, int(number), int(col)))
        elif key in ("query", "compile"):
            values[key] = float(items[0])
        else:
            values[key] = tuple(map(int, items))
    return values, diagnostics


def check(name, text, samples, values, diagnostics):
    stats = dict(zip(FIELDS, values["stats"], strict=True))
    lines = text.splitlines()
    codes = Counter(code for _, code, _, _ in diagnostics)
    fatal = [n for severity, _, n, _ in diagnostics if severity == "Fatal"]
    skipped = sum(lines[n - 1].lstrip().startswith("@@") or "#@" in lines[n - 1]
                  for n in fatal)
    if (values["stats"] != STATS[name] or stats["lines"] != len(lines)
            or stats["lines"] != sum(values["stats"][1:-2])
            or len(fatal) != stats["unsupported"] + stats["invalid"]
            or len({n for _, _, n, _ in diagnostics}) != len(diagnostics)
            or skipped != stats["skipped_exceptions"] or codes != CODES[name]
            or codes["DuplicateRule"] != stats["duplicates"]
            or len(samples) != stats["regex_rules"]
            or values["samples"] != (16 * len(samples),)
            or values["batch"] != BATCH[name]):
        raise ValueError(f"{name} census mismatch: {values}, {codes}")
    print(name, FILES[name])
    print("  ListStats", stats)
    print(f"  MADB v1 {values['snapshot'][0]} bytes, round trip verified")
    print("  DiagnosticCode", dict(sorted(codes.items())))
    blocks, allows, selectors = values["batch"]
    print(f"  {len(samples)} regexes, {values['samples'][0]} samples, "
          f"120 pairs: {blocks} blocks, {allows} allows, {selectors} selectors")
    print(f"  compile {values['compile']:.3f} ms, query {values['query']:.3f} ms")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshots", type=Path)
    folder = parser.parse_args().snapshots
    rows = corpus(folder)  # checks both digests and the 480-case Node oracle hash
    (ROOT / "_build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "_build", prefix="audit-") as tmp:
        driver = build(Path(tmp))
        for name, digest in FILES.items():
            raw = (folder / (name + ".txt")).read_bytes()
            if hashlib.sha256(raw).hexdigest() != digest:
                raise ValueError(f"expected the pinned {name} snapshot")
            text = raw.decode()
            samples = {label.split("_")[1]: checks for label, _, _, checks in rows
                       if label.startswith(name + "_")}
            values, diagnostics = run(driver, text, samples)
            check(name, text, samples, values, diagnostics)


if __name__ == "__main__":
    main()

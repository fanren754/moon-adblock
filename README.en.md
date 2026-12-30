# moon-adblock

[简体中文](README.md) | **English**

[![MoonBit CI](https://github.com/fanren754/moon-adblock/actions/workflows/ci.yml/badge.svg)](https://github.com/fanren754/moon-adblock/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-0.2.4-blue)](https://mooncakes.io/docs/fanren754/moon_adblock)
[![Playground](https://img.shields.io/badge/playground-browser%20studio-orange)](https://fanren754.github.io/moon-adblock/)
[![License](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)
[![Targets](https://img.shields.io/badge/targets-wasm%20%7C%20wasm--gc%20%7C%20js%20%7C%20native-purple)](.github/workflows/ci.yml)

Delete one exception rule and which legitimate scripts break? Add a page-level exemption and which CSS selectors disappear? `moon-adblock` evaluates the same batch of requests and pages against two filter lists, returning every decision or selector change with its original 1-based line numbers.

`fanren754/moon_adblock` v0.2.4 runs entirely in MoonBit with zero FFI and no network I/O. Its only dependencies are the standard library and [moonbitlang/regexp 0.3.7](https://mooncakes.io/docs/moonbitlang/regexp). Install the published package with `moon add fanren754/moon_adblock` or browse the [API docs on mooncakes.io](https://mooncakes.io/docs/fanren754/moon_adblock).

| Verification Highlight | Measured Result |
| --- | --- |
| Tests & coverage | **276/276 passed** per target in both debug and release with zero warnings and **100% root-library line coverage**. CI runs both modes plus browser module smoke tests on Ubuntu, macOS and Windows |
| Independent Oracles | **20,800** seeded linear full-scan differential checks + MADB v1 round-trips; eyeo `adblockpluscore` **113/113**; Ghostery `2.20.3` **34 aligned + 4 documented diffs** |
| Real Subscription Audit | EasyList (`86,492` lines, **0 invalid**, 120-pair query **23.73 ms**, **20.4×** faster than v0.2.1) & EasyPrivacy (`58,047` lines) + 30 real regexes × 16 inputs = **480/480** across all 4 backends |
| Native Speedups (5-Round Medians) | Same-host paths **1,455×**, generic wildcard/substring trigram index **440×**, domain-indexed CSS **173×**, generic CSS & `$generichide` **49.9×**, MADB v1 snapshot load **1.54×–1.93×** faster than text `compile` on all 5 rounds |

- **Static Network Matching**: substrings, wildcards `*`, arbitrary separators `^`, start/end anchors `|`, domain anchors `||`, bounded regexes `/.../` with static safety budgets, `match-case`, all 15 ABP resource types with left-to-right positive/negated bitmasks, `third-party`/`~third-party`, and most-specific-domain-wins `domain=`.
- **Page Policies & Basic CSS Hiding**: `$document`, `$elemhide`, `$generichide`, `$genericblock` evaluated against full page URLs with explicit cross-frame `PagePolicy::merge`, plus generic and domain-scoped `##` hiding and `#@#` exceptions.
- **Explicit Diagnostics & Replay**: strict all-or-nothing `compile`, explicit partial `compile_list` with mutually exclusive `ListStats` and `skipped_exceptions`, UTF-16 caret source formatters (`format_diagnostic`, `format_report`, `format_changes`, `format_cosmetic_changes`), and injectable `PublicSuffix` / caller-loaded `SuffixTable`.
- **Sound 3-Tier Index & MADB v1 Snapshots**: host suffix buckets + 32-rule path-prefix binary search + zero-allocation packed-int rarest mandatory trigram inverted index + fallback bucket, plus deterministic checksummed binary snapshots (`Engine::to_bytes` / `Engine::from_bytes`) with zero-allocation validation on load.

[Browser Playground](https://fanren754.github.io/moon-adblock/) · [Architecture & Wire Format (ZH)](docs/architecture.md) · [Compatibility & Census (ZH)](docs/compatibility.md) · [Native 5-Round Benchmarks (ZH)](docs/benchmarks.md) · [Public Interface](pkg.generated.mbti) · [Changelog](CHANGELOG.md) · [Agent Guide](AGENTS.md)

## Interactive Browser Playground

Explore 5 presets and 15 resource types, resolve party with a PSL, and compare network decisions, CSS selectors and source diagnostics across two lists. The playground runs the MoonBit engine compiled from [cmd/web](cmd/web/main.mbt) into `web/engine.js` without a backend or external CDN. [.moonignore](.moonignore) excludes the web assets from the package.

- In **Iframe inheritance**, follow the parent, child and merged policies. The parent's `$genericblock` changes the script from `Block` to `NoMatch`. The child's `$generichide` removes `.ad-slot` and preserves the `#@#` evidence for `.frame-note`. Click a line number to select the original rule in the corresponding editor.
- In the compiler report, click the `line:column` of a warning or fatal error to select the source line in the old or new rules editor.
- The MADB v1 round trip replays the same session chain. For snapshots up to 64 KiB, download the original `.madb` or simulate damage to the payload and magic bytes to see the errors from `Engine::from_bytes`.
- **Share** encodes all inputs, including the rules, URLs, PSL and compilation mode, in the `#s=…` URL fragment. Anyone with the link can read them.

- Live page (built and deployed by [.github/workflows/pages.yml](.github/workflows/pages.yml)): https://fanren754.github.io/moon-adblock/
- Local rebuild and preview:

```sh
bash scripts/build-web.sh
node scripts/smoke-web.mjs
python3 -m http.server -d web 8080
```

## Try the Offline Showcases

Run from the repository root:

```sh
moon run cmd/demo
moon run cmd/audit
```

- [cmd/demo/main.mbt](cmd/demo/main.mbt) checks party derivation, ordered resource masks, regex exceptions, page policies and replay. The news page shows how `PageSession` traces an exemption back to both rules.
- [cmd/audit/main.mbt](cmd/audit/main.mbt) flags a skipped login exception and checks network and CSS evidence after reloading a MADB v1 snapshot. The checkout report shows why `.promo` disappeared from the hiding set with `Exempted .promo (hide L8 -> allow L9)`.

## Quick Start

Install the package with `moon add fanren754/moon_adblock` and import `"fanren754/moon_adblock"` in your `moon.pkg` (use `import { "fanren754/moon_adblock", } for "test"` when calling it only from `*_test.mbt` files):

```moonbit
///|
test "Quick Start" {
  let psl = @moon_adblock.SuffixTable::parse("uk\nco.uk")
  let req = @moon_adblock.request_from_url_with_psl(
    id="login",
    url="https://cdn.other.co.uk/login.js",
    source_url="https://shop.co.uk/news?view=1",
    resource=Script,
    psl,
  ).unwrap()
  assert_true(req.party is ThirdParty)
  let block = "||cdn.other.co.uk^$script,third-party"
  let exception = "@@||cdn.other.co.uk/login.js$script,domain=shop.co.uk"
  let css = "##.promo\nshop.co.uk##.card"
  let flag = "@@||shop.co.uk/news?view=1|$generichide"
  let old = @moon_adblock.compile(
    [block, exception, css, flag].iter().join("\n"),
  ).unwrap()
  let page = req.page()
  let policy = @moon_adblock.page_policy(old, page)
  assert_eq(policy.generichide_allow_line, Some(5))
  let ev = @moon_adblock.explain_with_policy(old, req, policy)
  assert_true(
    ev is { decision: Allow, block_line: Some(1), allow_line: Some(2), },
  )
  let visible = @moon_adblock.cosmetics_with_policy(old, page, policy)
  assert_true(visible.selectors is [{ selector: ".card", line: 4, }])

  let cached = @moon_adblock.Engine::from_bytes(old.to_bytes()).unwrap()
  assert_eq(@moon_adblock.explain(cached, req), ev)
  assert_eq(@moon_adblock.cosmetics(cached, page), visible)
  let updated = @moon_adblock.compile(block + "\n" + css).unwrap()
  let network = @moon_adblock.compare(cached, updated, [req])
  let hiding = @moon_adblock.compare_cosmetics(cached, updated, [page])
  assert_true(network is [{ id: "login", after: { decision: Block, .. }, .. }])
  assert_true(
    hiding is [{ added: [{ selector: ".promo", line: 2, }], removed: [], .. }],
  )

  let report = @moon_adblock.compile_list(block + "\n@@login$unknown")
  assert_false(report.complete)
  assert_eq(report.stats.skipped_exceptions, 1)
  assert_true(
    report.diagnostics is [{ code: UnsupportedOption, line: 2, column: 9, .. }],
  )
}
```

## Trace a hidden element

v0.2.4 includes `PageSession` and the cosmetic explanation APIs. The engine pre-indexes the earliest unconditional generic `##` line for each selector and merges that ordered list with sorted scoped matches in a linear pass. `$generichide` skips the unconditional and exclusion-only hide lists in O(1). The query still checks domain rules and exceptions.

Create `let session = engine.session(req.page())` once per page. Use `session.decide(req)` and `session.explain(req)` for requests from that page. For an iframe, call `session.child(frame, party=ThirdParty)` with the frame's actual party. The child uses the immediate parent as its source and inherits the earliest matching line for each directive. `Document` navigations evaluate their own target URL independently.

In the demo, `session.cosmetics().selectors` contains only `.local`. Call `session.explain_cosmetics()` to see why `.account` stays visible. The returned `CosmeticExplanation` has the same selectors in `active`. Its `exempted` array contains a `CosmeticException` with `hide_line: Some(4)` and `allow_line: 5`. Passing the explanation to `format_cosmetic_explanation` prints `Exempted .account (hide L4 -> allow L5)`.

`$generichide` skips generic hiding rules and keeps matching `#@#` exceptions. An exception without an eligible hiding rule has `hide_line: None`. When `$document` or `$elemhide` disables all hiding, both arrays are empty and `suppressed_by_policy` is `true`. Inspect `policy` or the formatted output for the exact lines.

## Public API Overview

| Entry Point | Purpose |
| --- | --- |
| `inspect` / `compile` / `compile_list` | Validate strictly, build all-or-nothing, or import partially with `ListReport` (`engine`, `stats`, `diagnostics`, `complete`) |
| `Engine::to_bytes` / `Engine::from_bytes` | Deterministic MADB v1 binary serialization and validated reload (`Result[Engine, SnapshotError]`) |
| `format_diagnostic` / `format_report` / `format_changes` / `format_cosmetic_changes` | Render UTF-16 caret source excerpts, import audit reports, and network/CSS regression diffs |
| `request` / `request_from_url` / `request_from_url_with_psl` / `derive_party` | Construct validated requests with explicit `Party` or caller-supplied `PublicSuffix` (`SuffixTable`) |
| `page` / `Request::page` / `page_policy` / `page_policy_with_context` / `PagePolicy::merge` | Evaluate page-level exceptions on full URLs and compose frame policies explicitly |
| `Engine::session` / `PageSession::child` | Bind a page and its effective policy to an engine for repeated network and CSS queries |
| `decide` / `explain` / `decide_with_policy` / `explain_with_policy` | Evaluate network requests with three-state `Decision` (`Allow` / `Block` / `NoMatch`) and earliest line provenance |
| `cosmetics` / `cosmetics_with_policy` | Query deduplicated active CSS selectors sorted by earliest hiding line |
| `explain_cosmetics` / `explain_cosmetics_with_policy` | Return a `CosmeticExplanation` using the page's own policy or a supplied policy. Active selectors follow hiding-line order. Exceptions follow allow-line order, with lexical selector order for ties |
| `format_cosmetic_explanation` | Render the active selectors, hiding and exception lines, and page-level hiding controls |
| `compare` / `compare_cosmetics` | Replay request or page batches across two engines and emit only real decision or selector changes |
| `rule_count` / `network_rule_count` / `cosmetic_rule_count` | Constant-time active rule counts after exact deduplication |

Full signatures and struct fields are locked in [pkg.generated.mbti](pkg.generated.mbti).

## Native Benchmark Summary (5-Round Medians)

Measured on Windows 11 x64 (AMD Ryzen 9 8940HX), MoonBit Native release (`120` prebuilt requests or pages per batch, `µs`):

| Synthetic Ruleset | Linear Scan | Indexed | Speedup |
| --- | ---: | ---: | ---: |
| 1,000 dispersed hosts | 622.29 | 91.94 | 6.77× |
| 10,000 dispersed hosts | 14,020 | 82.48 | 169.98× |
| 10,000 same-host dispersed paths | 148,870 | 102.27 | 1,455.66× |
| 1,000 generic wildcards/substrings | 11,120 | 119.58 | 92.99× |
| 10,000 generic wildcards/substrings | 138,600 | 314.86 | 440.20× |
| 10,000 domain-scoped CSS rules | 18,450 | 106.55 | 173.16× |
| 10,000 generic CSS & `$generichide` | 52,920 | 1,060.00 | 49.92× |

In-memory MADB v1 cold starts vs text `compile` (10,000 rules, all 5 rounds faster than `compile` across all 3 layouts): dispersed hosts `40.60 ms → 26.38 ms` (**1.54×**, `612,362` bytes), generic `24.09 ms → 15.08 ms` (**1.60×**, `197,543` bytes), CSS `25.50 ms → 13.20 ms` (**1.93×**, `346,390` bytes). On real 86,492-line EasyList, 120-pair page queries (`1,635,840` selectors) dropped from `483.285 ms` to **`23.729 ms`** (**20.4×** faster). See [docs/benchmarks.md](docs/benchmarks.md) for raw per-round data and reproduction steps.

## Verification

```sh
moon fmt --check
moon check --deny-warn --target all
moon build
moon test --deny-warn --target all
moon test --deny-warn --target all --release
moon test -p fanren754/moon_adblock --target wasm --enable-coverage
moon coverage analyze -p fanren754/moon_adblock
moon run cmd/demo
moon run cmd/audit
python3 tools/verify_readme.py
moon info
moon package --list
```

The [CI matrix](.github/workflows/ci.yml) runs `wasm`, `wasm-gc`, `js` and `native` in both modes on each OS. The [independent scan](differential_wbtest.mbt) compares network evidence, page policy, active selectors and exempted selectors field by field across 20,800 seeded scans and MADB v1 round-trips. Manual `workflow_dispatch` runs additionally re-verify both locked reference oracles (`tools/ghostery/verify.mjs` and `tools/abp/verify.mjs`). Local EasyList/EasyPrivacy snapshot auditing is reproducible via `python3 tools/verify_lists.py <snapshot_dir>`.

## License

[Apache-2.0](LICENSE). Independent implementation; no third-party filter subscriptions or reference engine code are bundled in this package.

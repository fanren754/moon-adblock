# Changelog

All notable changes to `fanren754/moon_adblock` are documented in this file.

## [0.2.4] - 2026-12-30

### Fixed
- **ABP trailing-slash value/action options**: Rules framed by slashes that carry a trailing value or action option ending in `/` (such as `@@/ads/$removeparam=/foo/`, `@@/ads/$script,removeparam=/a{1,2}/`, or `@@/ads/$csp=default-src 'self'; img-src https://a.test/`) are now split at `$` and diagnosed properly (`UnsupportedAction` / `UnsupportedOption` / `InvalidDomain`, incrementing `skipped_exceptions` for `@@` lines) instead of being parsed as bare regex literals.
- **ABP trailing `^|` parity with eyeo `adblockpluscore`**: Plain rules ending in `^|` (such as `banner42^|` and `||example.net/banner42^|`) now drop the redundant right anchor after the separator placeholder, matching eyeo `adblockpluscore 0.11.1` across 4 newly added oracle fixtures (**113/113** total). MADB v1 `Engine::from_bytes` rejects forged snapshots with `right = true` on a body ending in `^`.

## [0.2.3] - 2026-12-30

### Changed
- Reduced allocations during option and domain parsing. The trigram index folds ASCII as it scans, packs line numbers and counts into one map, and revisits only generic rules. Queries allocate a deduplication set on the third distinct posting hit.
- Click a `line:column` in a Browser Playground warning or fatal diagnostic to select the source rule in the corresponding editor.

## [0.2.2] - 2026-12-30

### Changed
- Pre-indexed unconditional generic CSS selectors by earliest hiding line. Queries merge them with scoped matches in line order and return an independent array. `$generichide` skips both generic hide lists in O(1) while preserving matching `#@#` exceptions and domain-specific hides. MADB v1 stays wire-compatible.
- The Browser Playground now has 5 presets. **Iframe inheritance** traces parent, child and merged policies across both rule revisions and the restored snapshot. Existing eight-field inputs still select the top-level page.

### Added
- Clickable evidence lines, shareable URL fragments and original `.madb` downloads. For snapshots up to 64 KiB, the playground can flip a payload or header bit and display the result from the new `inspect_snapshot_hex` export.
- Added a 10,000-rule CSS benchmark with 120 pages, half using `$generichide`. Both paths are checked against the independent linear matcher before timing.

## [0.2.1] - 2026-12-30

### Added
- **CSS `#@#` Exception Line Provenance**:
  - Added `CosmeticException`, `CosmeticExplanation`, `explain_cosmetics`, `explain_cosmetics_with_policy`, and `format_cosmetic_explanation` to trace both the earliest matching `##` hiding line and the earliest matching `#@#` exception line (including standalone `#@#` exceptions and `$generichide` / `$document` / `$elemhide` policy interaction).
  - Extended all 20,800 seeded linear full-scan differential checks and MADB v1 snapshot round-trips to verify `explain_cosmetics` field-for-field.
- **`PageSession` Ergonomics**:
  - Added `PageSession`, `Engine::session`, `PageSession::child`, and `decide` / `explain` / `cosmetics` / `explain_cosmetics` for single-pass page policy reuse and explicit multi-frame iframe inheritance.
- **Interactive Browser Playground**:
  - Added `cmd/web/` (`pkgtype(kind: "foreign_library")` compiling the real MoonBit engine to a zero-dependency browser ES module `web/engine.js`) with `web/` studio UI (4 interactive presets, live diffing, CSS `#@#` provenance, `^` caret diagnostics, MADB v1 snapshot inspector, Chinese/English + dark/light modes), `scripts/build-web.sh`, `scripts/smoke-web.mjs`, `.moonignore` (excluding `/web/` and `/scripts/` from published packages), and `.github/workflows/pages.yml` for GitHub Pages deployment.
- **Release-Mode 3-OS CI**:
  - Upgraded `.github/workflows/ci.yml` to run both `moon test --deny-warn --target all` and `moon test --deny-warn --target all --release` across `ubuntu-latest`, `macos-latest`, and `windows-latest`, plus browser bundle build and smoke tests.
  - Maintained **100% root-library line coverage** (`All source files are fully covered`) across **260** tests per backend.

## [0.2.0] - 2026-12-30

First public release on [mooncakes.io](https://mooncakes.io/docs/fanren754/moon_adblock).

### Added
- **Full Adblock Plus Static Network Semantics**:
  - Substrings, wildcards `*`, arbitrary separators `^`, start/end anchors `|`, domain anchors `||`, `@@` exceptions, and `match-case` with original URL case preservation (`request_from_url`).
  - Bounded `/regex/` support via `moonbitlang/regexp@0.3.7` with static precheck rejecting lookarounds, backreferences, >2,048 UTF-16 body units, >24 nesting levels, >32 captures, >128 flat alternations (preventing Wasm compiler stack overflow), and >4,096 expansion cost.
  - All 15 ABP resource types (`script`, `image`, `stylesheet`, `object`, `xmlhttprequest`, `subdocument`, `font`, `media`, `websocket`, `webrtc`, `ping`, `webbundle`, `other`, `popup`, `document`) with exact left-to-right positive/negated bitmask semantics (47,952 synthetic mask comparisons vs eyeo `adblockpluscore`, 0 mismatches).
- **Page-Scoped Policy & Basic CSS Element Hiding**:
  - `Page`, `PagePolicy`, `page`, `Request::page`, `page_policy`, `page_policy_with_context`, `PagePolicy::merge`, `explain_with_policy`, and `decide_with_policy` supporting `$document`, `$elemhide`, `$generichide`, and `$genericblock` against full page URLs.
  - Basic generic and domain-scoped `##` / `#@#` CSS rules with `cosmetics`, `cosmetics_with_policy`, and `compare_cosmetics`, while explicitly rejecting scriptlets (`##+js(...)`), extended separators (`#?#`, `#$#`, `#%#`), and procedural pseudo-classes.
- **Explicit Subscription Import & Compiler-Style Diagnostics**:
  - `compile_list` returning `ListReport` with mutually exclusive 10-bucket `ListStats`, `skipped_exceptions`, `regex_rules`, `[Adblock Plus ...]` header handling, 65,536-unit line cap, and `!#if` conditional branch isolation.
  - `format_diagnostic`, `format_report`, `format_changes`, and `format_cosmetic_changes` with UTF-16 caret (`^`) alignment and safe long-line windowing.
- **Injectable Public Suffix Strategy**:
  - Open `PublicSuffix` trait, caller-loaded pure-MoonBit `SuffixTable` parser (normal, `*.wildcard`, `!exception` rules, zero bundled list), `derive_party`, and `request_from_url_with_psl`.
- **3-Tier Sound Index & MADB v1 Binary Snapshots**:
  - Host suffix buckets, sorted `PathGroup` binary search for 32+ rule buckets, zero-allocation packed-int rarest mandatory trigram inverted index for generic plain rules, domain-indexed CSS lookup, and fallback bucket.
  - Deterministic checksummed binary snapshot format (`Engine::to_bytes` / `Engine::from_bytes`, `SnapshotError`) with zero-allocation load-time validation (`is_ascii_lowercase`, `matches_index_hints`, `valid_host`, `unsupported_selector`) and resource budgets.
- **Verification, Benchmarks & Showcases**:
  - 242 tests passing across `wasm`, `wasm-gc`, `js`, and `native` with 0 warnings and **100% root-library line coverage** (`moon coverage analyze -p fanren754/moon_adblock`).
  - 20,800 seeded differential linear-oracle scans with MADB v1 round-trips, 109 eyeo `adblockpluscore` cases (`tools/abp/`), 34+4 Ghostery 2.20.3 cases (`tools/ghostery/`), real EasyList/EasyPrivacy census tool (`tools/verify_lists.py`), two runnable showcases (`cmd/demo`, `cmd/audit`), 3-OS GitHub Actions matrix CI (`ubuntu-latest`, `macos-latest`, `windows-latest`), and architecture/compatibility/benchmark docs.

## [0.1.0] - 2026-12-27

Initial pre-release engineering prototype (unreleased on `mooncakes.io`).

### Added
- Strict `compile` / `inspect` / `decide` / `explain` / `compare` for host-anchored static URL filters.
- Initial host suffix + path prefix index, 10,000-case differential test harness, Ghostery 2.20.3 cross-check (documenting 3-layer `domain=` precedence), Native benchmarks, and Ubuntu CI.

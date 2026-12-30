# Changelog

All notable changes to `fanren754/moon_adblock` are documented in this file.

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

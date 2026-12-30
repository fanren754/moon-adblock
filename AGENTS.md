# Agent Guide (`fanren754/moon_adblock`)

This guide helps AI coding agents and developers integrate or maintain `fanren754/moon_adblock` accurately and safely.

## 1. Using `fanren754/moon_adblock` in a Downstream MoonBit Project

1. **Install**:
   ```sh
   moon add fanren754/moon_adblock
   ```
2. **Declare import in `moon.pkg`**:
   - For library or executable code:
     ```moonbit
     import {
       "fanren754/moon_adblock" @adblock,
     }
     ```
   - When used **only** inside `*_test.mbt` files (avoiding unused-package warnings under `--deny-warn`):
     ```moonbit
     import {
       "fanren754/moon_adblock",
     } for "test"
     ```
3. **Choose the right compiler entry point**:
   - Use `compile(text)` for curated/internal rule sets where any unsupported or invalid line must fail closed.
   - Use `compile_list(text)` for external ABP subscriptions (e.g., EasyList). **Always inspect `report.complete` and `report.stats.skipped_exceptions` before activating `report.engine`**—skipped `@@` or `#@#` exceptions can cause overblocking.
4. **Reuse page policy across subrequests**
   - In this checkout, `let session = engine.session(req.page())` creates a `PageSession` with public `page` and `policy`. Call `session.decide(req)`, `session.explain(req)`, `session.cosmetics()` or `session.explain_cosmetics()`. Supply requests from the session's page. Start a new session when the page or engine changes.
   - For iframes, `session.child(child_page, party~)` uses the immediate parent as the source and merges each directive's earliest line. The explicit equivalent is `page_policy_with_context(engine, child_page, source=parent_page, party~)` followed by `parent_policy.merge(child_policy)`.
   - The published v0.2.0 supports `let policy = page_policy(engine, page)` with `explain_with_policy`, `decide_with_policy` and `cosmetics_with_policy`. The session and cosmetic explanation APIs require the updated source.
   - `ResourceType::Document` navigations always evaluate against their own target URL and ignore inherited page policies.
5. **First-party vs. third-party (`Party`)**:
   - Pass `party` explicitly to `request` / `request_from_url`, or load caller-provided PSL rules into `SuffixTable::parse(psl_text)` (or implement `pub(open) trait PublicSuffix`) and use `request_from_url_with_psl` / `derive_party`. No PSL data is bundled.
6. **Binary snapshots (`Engine::to_bytes` / `Engine::from_bytes`)**:
   - Use MADB v1 snapshots to speed up cold starts in Wasm/edge runtimes.
   - The FNV-1a checksum detects accidental corruption only; callers remain responsible for authenticating snapshot origin. Keep text-compilation fallback on `Err(SnapshotError)`.

## 2. Public API & Semantic Guardrails

- **Never assume `Allow` == `NoMatch`**: `Allow` carries explicit exception provenance (`allow_line: Some(...)`); `NoMatch` means no rule matched.
- **Trace hidden elements** with `explain_cosmetics(engine, page)` or `explain_cosmetics_with_policy(engine, page, policy)`. The returned `CosmeticExplanation.active` equals `CosmeticResult.selectors`. Each `CosmeticException` in `exempted` records the earliest eligible `hide_line` and first matching `allow_line`. A standalone `#@#` has `hide_line: None`. Use `format_cosmetic_explanation` to print both lines and any page-level hiding controls.
- **Keep page controls distinct**. `$generichide` skips generic `##` rules and keeps matching `#@#` exceptions. `$document` and `$elemhide` set `suppressed_by_policy` and clear both arrays. Inspect `policy` for the suppressing lines.
- **Ordered type masks follow ABP left-to-right semantics**: `$~image,script` permits `Font` (starts from the 13 normal types minus `Image`, then adds `Script`), whereas `$script,~image` matches `Script` only.
- **3-layer `domain=` precedence**: most-specific matching domain wins (matching eyeo `adblockpluscore` 109/109; documented 4-case divergence from Ghostery 2.20.3).
- **Explicit non-goals**: scriptlets (`##+js(...)`), cosmetic emulation (`#?#`, `#$#`, `#%#`), and response rewrite actions (`$redirect`, `$csp`, `$rewrite`, `$removeparam`) are diagnosed as fatal and never silently stripped into ordinary filters.

## 3. Contributing & Verification Checklist

Run all checks before committing changes to this repository:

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

Hard repository constraints:
- Never commit third-party filter subscription files (`easylist.txt`, `easyprivacy.txt`), derived snapshots, `node_modules/`, or machine-local paths.
- Keep both `README.md` and `README.en.md` Quick Start fences byte-identical to `readme_test.mbt` (enforced by `tools/verify_readme.py`).
- Keep `pkg.generated.mbti` synchronized with `moon info` and avoid `pre-build` hooks in `moon.pkg` so `moon publish --dry-run` passes in sandboxed mode.
- Maintain 0 compiler warnings (`--deny-warn`) in debug and release across all 4 targets on Ubuntu, macOS and Windows, and 100% root-library line coverage.

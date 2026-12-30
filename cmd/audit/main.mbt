///|
/// Review a proposed update offline. Keep the deployed revision active
/// while the candidate has skipped exceptions.
fn main {
  let block = "||cdn.example.net^$script,third-party"
  let deployed = @adblock.compile(
    [block, "@@||cdn.example.net/login.js$script", "##.promo"].iter().join("\n"),
  ).unwrap()
  let source = [
      "[Adblock Plus 2.0]", "! Checkout revision", block, "@@||cdn.example.net/login.js$redirect=noop",
      "shop.example.org##.upsell", "shop.example.org##.upsell", "pixel$domain=bad..test",
    ]
    .iter()
    .join("\n")
  let report = @adblock.compile_list(source)
  guard !report.complete &&
    report.stats.skipped_exceptions == 1 &&
    report.stats.duplicates == 1 &&
    report.stats.invalid == 1 &&
    @adblock.rule_count(report.engine) == 2 else {
    abort("expected an incomplete candidate with one lost exception")
  }
  println(@adblock.format_report(source, report))
  let req = @adblock.request_from_url(
    id="checkout-login",
    url="https://cdn.example.net/login.js",
    source_url="https://shop.example.org/pay",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let page = req.page()
  let bytes = report.engine.to_bytes()
  let restored = @adblock.Engine::from_bytes(bytes).unwrap()
  guard bytes == restored.to_bytes() &&
    @adblock.explain(report.engine, req) == @adblock.explain(restored, req) &&
    @adblock.cosmetics(report.engine, page) ==
    @adblock.cosmetics(restored, page) else {
    abort("snapshot replay changed the candidate")
  }
  println(
    "\nMADB v1: \{bytes.length()} bytes. Network and CSS replay verified.",
  )
  let decisions = @adblock.compare(deployed, restored, [req])
  let selectors = @adblock.compare_cosmetics(deployed, restored, [page])
  guard decisions
    is [
      {
        before: { decision: Allow, allow_line: Some(2), .. },
        after: { decision: Block, block_line: Some(3), .. },
        ..
      },
    ] &&
    selectors
    is [
      {
        removed: [{ selector: ".promo", line: 3, }],
        added: [{ selector: ".upsell", line: 5, }],
        ..
      },
    ] else {
    abort("unexpected checkout regression")
  }
  println(@adblock.format_changes(decisions))
  println(@adblock.format_cosmetic_changes(selectors))
  println("Keep the deployed rules until the login exception is restored.")
}

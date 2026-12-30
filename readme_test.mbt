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

///|
test "active rules exclude whitespace, comments and exact duplicates" {
  let text = "! header\n  ||example.org^ \n||example.org^\n\n@@||example.org/allow"
  let n : Int32 = @moon_adblock.rule_count(@moon_adblock.compile(text).unwrap())
  assert_eq(n, 2)
  assert_eq(@moon_adblock.rule_count(@moon_adblock.compile("").unwrap()), 0)
}

///|
test "public value equality and human-readable evidence" {
  let req = sample()
  assert_eq(req, sample())
  let mixed = sample(host="CDN.EXAMPLE.NET", path="/LoGin.js?v=2")
  assert_eq(req.host, mixed.host)
  assert_false(req == mixed)
  let block = @moon_adblock.compile("||example.net^").unwrap()
  let old = @moon_adblock.compile("||example.net^\n@@||cdn.example.net/login").unwrap()
  let e = @moon_adblock.explain(old, req)
  assert_eq(e.decision, @moon_adblock.Decision::Allow)
  @builtin.inspect(
    e,
    content="{ decision: Allow, block_line: Some(1), allow_line: Some(2) }",
  )
  @builtin.inspect(
    @moon_adblock.inspect("||example.net^$bad")[0],
    content="{ severity: Fatal, code: UnsupportedOption, line: 1, column: 16 }",
  )
  assert_eq(@moon_adblock.compare(old, block, [req])[0].before, e)
}

///|
test "Show exposes the values behind network and cosmetic decisions" {
  let req = sample()
  let page = req.page()
  let old = @moon_adblock.compile("").unwrap()
  let report = @moon_adblock.compile_list(
    "||example.net^\n##.slot\nbad$unknown",
  )
  let change = @moon_adblock.compare(old, report.engine, [req])[0]
  let css = @moon_adblock.cosmetics(report.engine, page)
  let diff = @moon_adblock.compare_cosmetics(old, report.engine, [page])[0]
  let d = report.diagnostics[0]
  let suffixes = @moon_adblock.SuffixTable::parse("org")
  assert_eq(Show::to_string(req.resource), "Script")
  assert_eq(Show::to_string(req.party), "ThirdParty")
  assert_eq(Show::to_string(change.after.decision), "Block")
  assert_eq(
    Show::to_string(@moon_adblock.RequestError::InvalidSource),
    "InvalidSource",
  )
  assert_eq(Show::to_string(d.code), "UnsupportedOption")
  assert_eq(Show::to_string(d.severity), "Fatal")
  assert_true(Show::to_string(d).contains("line: 3"))
  assert_true(Show::to_string(req).contains(req.url))
  assert_true(Show::to_string(change.after).contains("block_line: Some(1)"))
  assert_true(Show::to_string(change).contains(req.id))
  assert_true(Show::to_string(page).contains(page.url))
  assert_true(Show::to_string(css.policy).contains("elemhide_allow_line"))
  assert_true(Show::to_string(report.stats).contains("cosmetic_hiding: 1"))
  assert_true(Show::to_string(css.selectors[0]).contains(".slot"))
  assert_true(Show::to_string(css).contains(".slot"))
  assert_true(Show::to_string(diff).contains(".slot"))
  assert_true(Show::to_string(suffixes).contains("rule_count: 1"))
}

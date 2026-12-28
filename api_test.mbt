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

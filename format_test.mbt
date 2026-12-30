///|
test "diagnostic keeps BOM in the column, expands tabs and strips CRLF" {
  let text = "\u{feff}\tads$bogus\r\n! quiet\r\n  bad$unknown\r\n"
  let diagnostics = @moon_adblock.inspect(text)
  let first = @moon_adblock.format_diagnostic(text, diagnostics[0])
  assert_eq(first, "1:7: Fatal[UnsupportedOption]\n  |  ads$bogus\n  |      ^")
  let expected = "3:7: Fatal[UnsupportedOption]\n  |   bad$unknown\n  |       ^"
  assert_eq(@moon_adblock.format_diagnostic(text, diagnostics[1]), expected)
  let lf = text.replace_all(old="\r\n", new="\n")
  assert_eq(@moon_adblock.format_diagnostic(lf, diagnostics[1]), expected)
  assert_eq(
    @moon_adblock.format_report(text, @moon_adblock.compile_list(text)),
    @moon_adblock.format_report(lf, @moon_adblock.compile_list(lf)),
  )
}

///|
test "UTF-16 caret, missing source and columns past the end" {
  let d = @moon_adblock.inspect("! header\nabc$bad")[0]
  assert_eq(
    @moon_adblock.format_diagnostic("x\n😀ab?", d),
    "2:5: Fatal[UnsupportedOption]\n  | 😀ab?\n  |     ^",
  )
  for source in ["", "first", "first\n"] {
    assert_eq(
      @moon_adblock.format_diagnostic(source, d),
      "2:5: Fatal[UnsupportedOption]\n  | <source unavailable>",
    )
  }
  assert_eq(
    @moon_adblock.format_diagnostic("\nx", d),
    "2:5: Fatal[UnsupportedOption]\n  | x\n  |  ^",
  )
  let cr = "ab\rc"
  assert_eq(
    @moon_adblock.format_diagnostic(cr, @moon_adblock.inspect(cr)[0]),
    "1:3: Fatal[InvalidLine]\n  | ab c\n  |   ^",
  )
}

///|
test "120-unit windows show both edges and never cut surrogate pairs" {
  let huge = "a".repeat(65536) + "?" + "b".repeat(200)
  let d = @moon_adblock.inspect(huge)[0]
  let preview = @moon_adblock.format_diagnostic(huge, d)
  assert_eq(
    preview,
    "1:65537: Fatal[LineTooLong]\n  | ..." +
    "a".repeat(57) +
    "?" +
    "b".repeat(56) +
    "...\n  | " +
    " ".repeat(60) +
    "^",
  )
  let end = @moon_adblock.format_diagnostic("x".repeat(130), d)
  assert_true(end.contains("..." + "x".repeat(114) + "\n"))
  let early = @moon_adblock.inspect("x$bad")[0]
  let start = @moon_adblock.format_diagnostic(
    "x".repeat(113) + "😀" + "y".repeat(8),
    early,
  )
  assert_true(start.has_suffix("x".repeat(113) + "...\n  |   ^"))
  let middle = @moon_adblock.inspect("x".repeat(100) + "$bad")[0]
  let left = @moon_adblock.format_diagnostic(
    "x".repeat(43) + "😀" + "z".repeat(140),
    middle,
  )
  assert_true(left.contains("..." + "z".repeat(113) + "..."))
  let exact = @moon_adblock.format_diagnostic("x".repeat(120), early)
  assert_false(exact.contains("..."))
}

///|
test "report separates subsets, warns on lost exceptions and bounds diagnostics" {
  let text = "[Adblock Plus]\n! test\n\n/ad/\n@@ok\n##.slot\n#@#.slot\n@@ok\n@@x$bad\nx$domain=bad..test"
  let report = @moon_adblock.compile_list(text)
  let summary = [
      "lines=10 complete=false", "blank=1 comments=1 headers=1", "blocking=1 allowing=1 cosmetic_hiding=1 cosmetic_allowing=1",
      "duplicates=1 unsupported=1 invalid=1", "Subsets: regex_rules=1 skipped_exceptions=1",
      "WARNING: Skipped exceptions may cause overblocking. Review before activation.",
    ]
    .iter()
    .join("\n")
  for limit in [-10, 0] {
    assert_eq(
      @moon_adblock.format_report(text, report, max_diagnostics=limit),
      summary + "\nDiagnostics omitted: 3",
    )
  }
  assert_eq(
    @moon_adblock.format_report(text, report, max_diagnostics=1),
    summary +
    "\n8:1: Warning[DuplicateRule]\n  | @@ok\n  | ^\nDiagnostics omitted: 2",
  )
  let all = @moon_adblock.format_report(text, report)
  assert_false(all.contains("omitted"))
  assert_true(all.contains("9:5: Fatal[UnsupportedOption]"))
  assert_true(all.contains("10:10: Fatal[InvalidDomain]"))
  assert_false(all.contains("\r"))
  let missing = @moon_adblock.format_report("", report)
  assert_true(
    missing.contains("10:10: Fatal[InvalidDomain]\n  | <source unavailable>"),
  )
}

///|
test "complete empty report and default diagnostic limit" {
  let empty = @moon_adblock.format_report("", @moon_adblock.compile_list(""))
  assert_true(empty.has_prefix("lines=0 complete=true\n"))
  assert_false(empty.contains("WARNING"))
  let many = "x\n".repeat(22)
  let report = @moon_adblock.format_report(
    many,
    @moon_adblock.compile_list(many),
  )
  assert_true(report.contains("21:1: Warning[DuplicateRule]"))
  assert_false(report.contains("22:1:"))
  assert_true(report.has_suffix("Diagnostics omitted: 1"))
}

///|
test "cosmetic explanation prints active, cancelled and standalone evidence" {
  let engine = @moon_adblock.compile(
    "##.ad\nshop.test##.local\nshop.test##.card\nshop.test#@#.card\n#@#.unused\n@@||shop.test^$generichide",
  ).unwrap()
  let css = @moon_adblock.explain_cosmetics(
    engine,
    make_page("https://shop.test"),
  )
  assert_eq(
    @moon_adblock.format_cosmetic_explanation(css),
    "Generic hiding disabled by $generichide L6\nActive .local (hide L2)\nExempted .card (hide L3 -> allow L4)\nExempted .unused (allow L5)",
  )
}

///|
test "cosmetic explanation distinguishes full suppression from no matches" {
  let engine = @moon_adblock.compile(
    "shop.test##.ad\n@@||shop.test^$elemhide\n@@||shop.test/pay$document",
  ).unwrap()
  fn render(url : String) -> String {
    @moon_adblock.format_cosmetic_explanation(
      @moon_adblock.explain_cosmetics(engine, make_page(url)),
    )
  }
  assert_eq(render("https://shop.test"), "Hiding disabled by $elemhide L2")
  assert_eq(
    render("https://shop.test/pay"),
    "Hiding disabled by $document L3\nHiding disabled by $elemhide L2",
  )
  assert_eq(render("https://other.test"), "No cosmetic matches.")
}

///|
test "replay output preserves order, evidence, selector signs and empty messages" {
  assert_eq(@moon_adblock.format_changes([]), "No decision changes.")
  assert_eq(@moon_adblock.format_cosmetic_changes([]), "No cosmetic changes.")
  let old = @moon_adblock.compile("login\n@@login\n##.old\n##.both").unwrap()
  let new = @moon_adblock.compile("login\n##.both\n##.new\nasset").unwrap()
  let req = sample()
  let changes = @moon_adblock.compare(old, new, [
    req,
    sample(id="b", path="/asset"),
  ])
  assert_eq(
    @moon_adblock.format_changes(changes),
    "login: Allow (block L1, allow L2) -> Block (block L1)\nb: NoMatch -> Block (block L4)",
  )
  let css = @moon_adblock.compare_cosmetics(old, new, [
    req.page(),
    sample(source="two.test").page(),
  ])
  assert_eq(
    @moon_adblock.format_cosmetic_changes(css),
    "https://shop.example.org/\n  - L3 .old\n  + L3 .new\nhttps://two.test/\n  - L3 .old\n  + L3 .new",
  )
}

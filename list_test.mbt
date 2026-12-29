///|
test "subscription categories partition physical lines including skipped exceptions" {
  let lines = [
    "\u{feff}[Adblock Plus 2.0]", "! ordinary", "", "||example.net^", "@@/login/$script",
    "  ||example.net^\t", "||example.net^$domain=bad..org", "@@||example.net^$redirect=noop.js",
    "example.org##.banner", "shop.org#@#.card", "@@/(?!a)/", "||example.org^$unknown",
    "/[oops/",
  ]
  let text = lines.iter().join("\r\n") + "\r\n"
  let report = @moon_adblock.compile_list(text)
  let s = report.stats
  assert_eq(s.lines, 13)
  assert_eq(s.headers, 1)
  assert_eq(s.comments, 1)
  assert_eq(s.blank, 1)
  assert_eq(s.allowing, 1)
  assert_eq(s.blocking, 1)
  assert_eq(s.duplicates, 1)
  assert_eq(s.invalid, 2)
  assert_eq(s.unsupported, 3)
  assert_eq(s.skipped_exceptions, 2)
  assert_eq(s.cosmetic_hiding, 1)
  assert_eq(s.cosmetic_allowing, 1)
  assert_eq(s.regex_rules, 1)
  assert_eq(@moon_adblock.rule_count(report.engine), 4)
  assert_eq(@moon_adblock.network_rule_count(report.engine), 2)
  assert_eq(@moon_adblock.cosmetic_rule_count(report.engine), 2)
  assert_false(report.complete)
  assert_eq(report.diagnostics.length(), 6)
  assert_true(
    report.diagnostics[0]
    is { severity: Warning, code: DuplicateRule, line: 6, .. },
  )
  assert_true(
    report.diagnostics[2]
    is { code: UnsupportedAction, line: 8, column: 18, .. },
  )
  assert_true(@moon_adblock.compile(text) is Err(_))
  let evidence = @moon_adblock.explain(report.engine, sample())
  assert_true(
    evidence is { decision: Allow, block_line: Some(4), allow_line: Some(5), },
  )
}

///|
test "import never activates skipped branches, unsupported actions or partial exceptions" {
  let result = @moon_adblock.compile_list(
    [
      "!#if false", "||example.net^", "!#if env", "@@||example.net^", "!#endif",
      "!#else", "login", "!#endif", "||example.net^$rewrite=abp-resource:blank-js",
      "@@||example.net^$script,csp=foo", "||other.test^",
    ]
    .iter()
    .join("\n"),
  )
  assert_eq(result.stats.lines, 11)
  assert_eq(result.stats.unsupported, 10)
  assert_eq(result.stats.skipped_exceptions, 2)
  assert_eq(@moon_adblock.rule_count(result.engine), 1)
  assert_true(result.diagnostics[1] is { code: ConditionalRule, line: 2, .. })
  assert_true(@moon_adblock.decide(result.engine, sample()) is NoMatch)
  let unclosed = @moon_adblock.compile_list("!#if false\n@@||example.net^")
  assert_false(unclosed.complete)
  assert_eq(unclosed.stats.skipped_exceptions, 1)
  assert_eq(@moon_adblock.rule_count(unclosed.engine), 0)
}

///|
test "import line accounting, warning-only reports and latest domain entry" {
  for (text, n) in [("", 0), ("\n", 1), ("\n\n", 2), (" \r\n\r\n", 2)] {
    let report = @moon_adblock.compile_list(text)
    assert_eq(report.stats.lines, n)
    assert_eq(report.stats.blank, n)
    assert_true(report.complete)
  }
  let input = "[Adblock Plus 1.1]\n  ! # note\n||example.net^$domain=~example.org|EXAMPLE.org"
  let result = @moon_adblock.compile_list(input)
  assert_true(result.complete)
  assert_eq(result.stats.headers, 1)
  assert_true(
    result.diagnostics
    is [{ code: DomainRedefined, severity: Warning, line: 3, .. }],
  )
  assert_true(@moon_adblock.decide(result.engine, sample()) is Block)
  assert_true(
    @moon_adblock.compile("||example.net^$domain=~example.org|EXAMPLE.org")
    is Err(_),
  )
  assert_false(@moon_adblock.compile_list("[Adblock Plus X]").complete)
  assert_false(@moon_adblock.compile_list("x\n[Adblock Plus 2.0]").complete)
}

///|
test "long domain exceptions survive import and UTF-16 overflow is accounted" {
  let domains = Array::makei(700, i => "shop\{i}.example.org")
  domains.push("shop.example.org")
  let exception = "@@||example.net^$domain=" + domains.iter().join("|")
  let ok = @moon_adblock.compile("||example.net^\n" + exception).unwrap()
  assert_true(@moon_adblock.decide(ok, sample()) is Allow)
  let oversized = "@@" + "a".repeat(65535)
  let report = @moon_adblock.compile_list(
    "||example.net^\n" + exception + "\n" + oversized,
  )
  assert_eq(report.stats.invalid, 1)
  assert_eq(report.stats.skipped_exceptions, 1)
  assert_true(
    report.diagnostics is [{ code: LineTooLong, line: 3, column: 65537, .. }],
  )
  assert_true(@moon_adblock.decide(report.engine, sample()) is Allow)
}

///|
test "scoped option-only rules and single DNS labels retain all conditions" {
  let report = @moon_adblock.compile_list(
    "$script,third-party,domain=org|~other.org\n@@$generichide,domain=shop.example.org\norg##.badge\nshop.example.org#@#.badge",
  )
  assert_true(report.complete)
  assert_eq(report.stats.allowing, 1)
  assert_eq(report.stats.blocking, 1)
  assert_eq(report.stats.skipped_exceptions, 0)
  let engine = report.engine
  assert_true(@moon_adblock.decide(engine, sample()) is Block)
  assert_true(
    @moon_adblock.decide(engine, sample(source="other.org")) is NoMatch,
  )
  assert_true(@moon_adblock.decide(engine, sample(kind=Image)) is NoMatch)
  assert_true(@moon_adblock.decide(engine, sample(party=FirstParty)) is NoMatch)
  let css = @moon_adblock.cosmetics(engine, sample().page())
  assert_eq(css.policy.generichide_allow_line, Some(2))
  assert_true(css.selectors.is_empty())
  assert_eq(
    @moon_adblock.cosmetics(engine, sample(source="other.org").page()).selectors.length(),
    1,
  )
  for
    bad in [
      "$script", "@@$generichide", "123##.x", "x$domain=~", "x$domain=-test",
    ] {
    assert_false(@moon_adblock.compile_list(bad).complete)
  }
}

///|
test "import matches a literal interior pipe without loosening strict validation" {
  let text = "/news|daily*story|"
  let report = @moon_adblock.compile_list(text)
  assert_true(report.complete)
  assert_true(
    @moon_adblock.decide(report.engine, sample(path="/news|daily/story"))
    is Block,
  )
  assert_true(
    @moon_adblock.decide(report.engine, sample(path="/news/daily/story"))
    is NoMatch,
  )
  assert_true(@moon_adblock.compile(text) is Err(_))
  assert_false(@moon_adblock.compile_list("|||").complete)
}

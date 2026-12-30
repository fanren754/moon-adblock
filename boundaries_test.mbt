///|
test "a structured request distinguishes invalid sources from invalid targets" {
  for source in ["single", "bad..org", "01.2.3.4", "a".repeat(64) + ".org"] {
    assert_true(
      @moon_adblock.request(
        id="source",
        host="cdn.example.net",
        path="/",
        source~,
        resource=Script,
        party=ThirdParty,
      )
      is Err(InvalidSource),
    )
  }
  let limit = "a".repeat(63)
  let name = (limit + ".").repeat(3) + "z".repeat(61)
  assert_eq(sample(source=name).source, name)
}

///|
test "request IDs reject blank and embedded control characters" {
  for id in ["", "   ", "\t\r\n", "\u{3000}"] {
    let value = @moon_adblock.request(
      id~,
      host="a.org",
      path="/",
      source="b.org",
      resource=Other,
      party=ThirdParty,
    )
    assert_true(value is Err(EmptyId))
  }
  for id in ["a\nb", "bad\u{0000}id", "x\u{007f}"] {
    let value = @moon_adblock.request(
      id~,
      host="a.org",
      path="/",
      source="b.org",
      resource=Other,
      party=ThirdParty,
    )
    assert_true(value is Err(InvalidId))
  }
  assert_eq(sample(id=" page 1 ").id, " page 1 ")
}

///|
test "punycode and mixed case DNS labels, but lowercase option names" {
  let req = sample(host="IMG.XN--FSQ.COM", source="Shop.Example.Org")
  let engine = @moon_adblock.compile("||xn--fsq.com^$script,domain=EXAMPLE.ORG").unwrap()
  assert_true(@moon_adblock.decide(engine, req) is Block)
  for token in ["Script", "Third-Party", "DOMAIN=example.org"] {
    assert_true(
      @moon_adblock.compile("||example.net^$" + token)
      is Err([{ code: UnsupportedOption, .. }]),
    )
  }
}

///|
test "unsupported syntax is distinct from a malformed source domain" {
  for
    rule in [
      "|||", "||example|.net^", "[Adblock Plus 2.0]", "||example.net/a$b$script",
    ] {
    assert_true(
      @moon_adblock.compile(rule) is Err([{ code: UnsupportedRule, .. }]),
    )
  }
  assert_true(
    @moon_adblock.compile("||name.test^$domain=bad..name")
    is Err([{ code: InvalidDomain, .. }]),
  )
  assert_true(
    @moon_adblock.decide(
      @moon_adblock.compile("||example.net/").unwrap(),
      sample(),
    )
    is Block,
  )
}

///|
test "only a leading BOM and complete CRLF pairs are accepted" {
  let text = "\u{feff}||example.net^\r\n! rule\r\n@@||example.net/login"
  assert_eq(
    @moon_adblock.explain(@moon_adblock.compile(text).unwrap(), sample()).allow_line,
    Some(3),
  )
  let errors = @moon_adblock.inspect("\u{feff}||example.net^$Script")
  assert_eq(errors[0].column, 17)
  for
    rejected in [
      "||example.net^\r", "! note\r||example.net^", "\n\u{feff}||example.net^", "\u{feff}\u{feff}||example.net^",
      "||example.net^\r\r\n",
    ] {
    assert_true(@moon_adblock.compile(rejected) is Err(_))
  }
}

///|
test "limit counts UTF-16 code units but excludes CRLF" {
  let limit = "!" + "x".repeat(65533) + "😀"
  assert_true(@moon_adblock.compile(limit + "\r\n") is Ok(_))
  let errors = @moon_adblock.inspect(limit + "x")
  assert_true(errors is [{ code: LineTooLong, column: 65537, .. }])
}

///|
test "exact deduplication and combined warnings and errors" {
  let rules = "||example.net^\n ||example.net^\t\n||EXAMPLE.net^"
  assert_eq(@moon_adblock.rule_count(@moon_adblock.compile(rules).unwrap()), 2)
  let text = rules +
    "\n@@||example.net^$unknown\n||example.net^$domain=bad..net"
  let diagnostics = @moon_adblock.compile(text).unwrap_err()
  assert_eq(diagnostics, @moon_adblock.inspect(text))
  assert_true(
    diagnostics
    is [
      { severity: Warning, code: DuplicateRule, line: 2, .. },
      { severity: Fatal, code: UnsupportedOption, line: 4, .. },
      { severity: Fatal, code: InvalidDomain, line: 5, .. },
    ],
  )
}

///|
test "removing an isolated exception reports Allow to NoMatch" {
  let old = @moon_adblock.compile("@@||cdn.example.net/login.js").unwrap()
  let empty = @moon_adblock.compile("").unwrap()
  let changes = @moon_adblock.compare(old, empty, [sample()])
  assert_true(
    changes
    is [
      {
        id: "login",
        before: { decision: Allow, block_line: None, allow_line: Some(1), },
        after: { decision: NoMatch, block_line: None, allow_line: None, },
      },
    ],
  )
}

///|
test "conditional blocks and exceptions never become unconditional" {
  let blocked = "!#if false\n||example.net^\n!#endif"
  let allowed = "||example.net^\n!#if false\n@@||cdn.example.net/login\n!#endif"
  for text in [blocked, allowed] {
    let diagnostics = @moon_adblock.compile(text).unwrap_err()
    assert_eq(diagnostics, @moon_adblock.inspect(text))
    assert_eq(diagnostics.length(), 2)
    for d in diagnostics {
      assert_true(
        d is { severity: Fatal, code: UnsupportedRule, column: 1, .. },
      )
    }
  }
}

///|
test "reserved directives report original columns and preserve other diagnostics" {
  let text = "\u{feff} \t!#if env_firefox\r\n||example.net^\r\n  !#else\r\n||example.net^\r\n!#endif\r\n\t!#include allow.txt\r\n!#unknown"
  let diagnostics = @moon_adblock.compile(text).unwrap_err()
  assert_true(
    diagnostics
    is [
      { code: UnsupportedRule, line: 1, column: 4, .. },
      { code: UnsupportedRule, line: 3, column: 3, .. },
      { code: DuplicateRule, severity: Warning, line: 4, column: 1, },
      { code: UnsupportedRule, line: 5, column: 1, .. },
      { code: UnsupportedRule, line: 6, column: 2, .. },
      { code: UnsupportedRule, line: 7, column: 1, .. },
    ],
  )
  let ok = @moon_adblock.compile(
    "! # title\n  ! note about !#if\n||example.net^",
  ).unwrap()
  assert_eq(@moon_adblock.rule_count(ok), 1)
  assert_eq(@moon_adblock.explain(ok, sample()).block_line, Some(3))
}

///|
test "request enforces the 253-character DNS host ceiling" {
  let label = "a".repeat(60)
  // 4 * 60 + 3 dots + ".co" (3) = 246 -> pad final label to exact 253 and 254.
  let max_host = label +
    "." +
    label +
    "." +
    label +
    "." +
    label +
    "." +
    "b".repeat(9)
  assert_eq(max_host.length(), 253)
  assert_true(
    @moon_adblock.request(
      id="max-host",
      host=max_host,
      path="/",
      source="shop.example.org",
      resource=Script,
      party=ThirdParty,
    )
    is Ok(_),
  )
  let too_long = max_host + "b"
  assert_eq(too_long.length(), 254)
  assert_eq(
    @moon_adblock.request(
      id="long-host",
      host=too_long,
      path="/",
      source="shop.example.org",
      resource=Script,
      party=ThirdParty,
    ),
    Err(InvalidHost),
  )
}

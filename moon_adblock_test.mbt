///|
fn sample(
  id~ : String = "login",
  host~ : String = "cdn.example.net",
  path~ : String = "/login.js?v=2",
  source~ : String = "shop.example.org",
  kind~ : @moon_adblock.ResourceType = Script,
  party~ : @moon_adblock.Party = ThirdParty,
) -> @moon_adblock.Request {
  @moon_adblock.request(id~, host~, path~, source~, resource=kind, party~).unwrap()
}

///|
test "anchor matches labels only, including subdomains" {
  let engine = @moon_adblock.compile("||example.net^").unwrap()
  for host in ["example.net", "a.b.Example.NET"] {
    assert_true(@moon_adblock.decide(engine, sample(host~)) is Block)
  }
  for host in ["badexample.net", "example.net.org", "another.org"] {
    let r = sample(host~, path="/?next=https://example.net/")
    assert_true(@moon_adblock.decide(engine, r) is NoMatch)
  }
}

///|
test "exception and block retain independent first lines across suffix buckets" {
  let rules = "! list\r\n\r\n||example.net^\r\n||cdn.example.net^\r\n@@||example.net/login\r\n@@||cdn.example.net^"
  let e = @moon_adblock.explain(@moon_adblock.compile(rules).unwrap(), sample())
  assert_true(e.decision is Allow)
  assert_eq(e.block_line, Some(3))
  assert_eq(e.allow_line, Some(5))
}

///|
test "party and positive resource filters compose" {
  let engine = @moon_adblock.compile("||example.net^$image,script,third-party").unwrap()
  assert_true(@moon_adblock.decide(engine, sample()) is Block)
  assert_true(@moon_adblock.decide(engine, sample(kind=Image)) is Block)
  assert_true(@moon_adblock.decide(engine, sample(kind=Other)) is NoMatch)
  assert_true(@moon_adblock.decide(engine, sample(party=FirstParty)) is NoMatch)
  let first = @moon_adblock.compile("||example.net^$~third-party").unwrap()
  assert_true(@moon_adblock.decide(first, sample(party=FirstParty)) is Block)
  assert_true(@moon_adblock.decide(first, sample()) is NoMatch)
}

///|
test "most specific source wins independent of option order" {
  for
    domains in [
      "example.org|~shop.example.org|a.shop.example.org", "a.shop.example.org|~shop.example.org|example.org",
    ] {
    let engine = @moon_adblock.compile("||example.net^$domain=" + domains).unwrap()
    assert_true(@moon_adblock.decide(engine, sample()) is NoMatch)
    assert_true(
      @moon_adblock.decide(engine, sample(source="B.A.Shop.Example.org"))
      is Block,
    )
    assert_true(
      @moon_adblock.decide(engine, sample(source="badexample.org")) is NoMatch,
    )
    assert_true(
      @moon_adblock.decide(engine, sample(source="new.example.org")) is Block,
    )
  }
}

///|
test "negative-only sources default to inclusion" {
  let engine = @moon_adblock.compile("||example.net^$domain=~other.net").unwrap()
  assert_true(@moon_adblock.decide(engine, sample()) is Block)
  assert_true(
    @moon_adblock.decide(engine, sample(source="www.other.net")) is NoMatch,
  )
}

///|
test "path prefix is folded but percent escapes are not decoded" {
  let engine = @moon_adblock.compile("@@||example.net/Login.js").unwrap()
  assert_true(@moon_adblock.decide(engine, sample()) is Allow)
  assert_true(
    @moon_adblock.decide(engine, sample(path="/Login.js.bak")) is Allow,
  )
  assert_true(
    @moon_adblock.decide(engine, sample(path="/%6Cogin.js")) is NoMatch,
  )
}

///|
test "unsupported exception invalidates all rules and locates the bad option" {
  let text = "||example.net^\n  @@||example.net^$script,document"
  let diagnostics = @moon_adblock.inspect(text)
  assert_eq(diagnostics.length(), 1)
  assert_true(diagnostics[0].code is UnsupportedOption)
  assert_true(diagnostics[0].severity is Fatal)
  assert_eq(diagnostics[0].line, 2)
  assert_eq(diagnostics[0].column, 27)
  assert_true(@moon_adblock.compile(text) is Err(_))
}

///|
test "empty and conflicting constraints are never dropped" {
  for
    opts in [
      "", "script,", ",script", "image,,script", "domain=", "domain=x.com|", "third-party,~third-party",
      "script,script", "domain=x.com|~X.com", "domain=x.com,domain=y.org", "xhr",
      "important", "~image", "match-case",
    ] {
    assert_true(@moon_adblock.compile("||example.net^$" + opts) is Err(_))
  }
}

///|
test "bad rules and malformed hosts are rejected, empty list is valid" {
  for
    rule in [
      "||example.net/a*", "||example.net/#fragment", "||a..b^", "||.com^", "||example.net.^",
      "||-foo.org^", "||foo-.org^", "||127.0.0.1^", "||example.org", "site.org##.ad",
      "/regex/",
    ] {
    assert_true(@moon_adblock.compile(rule) is Err(_))
  }
  let empty = @moon_adblock.compile("\r\n  ! test\n").unwrap()
  assert_true(@moon_adblock.decide(empty, sample()) is NoMatch)
}

///|
test "duplicate is a warning, not a second rule" {
  let text = "||example.net^\n! note\n||example.net^"
  let warnings = @moon_adblock.inspect(text)
  assert_eq(warnings.length(), 1)
  assert_true(warnings[0].severity is Warning)
  assert_true(warnings[0].code is DuplicateRule)
  assert_eq(warnings[0].line, 3)
  let engine = @moon_adblock.compile(text).unwrap()
  assert_eq(@moon_adblock.explain(engine, sample()).block_line, Some(1))
}

///|
test "replay omits line moves and retains input order for actual regressions" {
  let block = "||example.net^$script"
  let old = @moon_adblock.compile(block + "\n@@||cdn.example.net/login").unwrap()
  let new = @moon_adblock.compile("! moved\n" + block).unwrap()
  let batch = [sample(id="b"), sample(id="skip", path="/other"), sample(id="a")]
  let changed = @moon_adblock.compare(old, new, batch)
  assert_eq(changed.map(item => item.id), ["b", "a"])
  assert_true(changed[0].before.decision is Allow)
  assert_true(changed[0].after.decision is Block)
  assert_eq(changed[0].before.allow_line, Some(2))
  assert_eq(changed[0].after.block_line, Some(2))
  assert_true(@moon_adblock.compare(old, old, batch).is_empty())
}

///|
test "invalid requests fail before matching" {
  for
    host in [
      "bad..org", "https://example.org", "example.org:80", "a.b.", "localhost", "广告.example",
    ] {
    let req = @moon_adblock.request(
      id="1",
      host~,
      path="/",
      source="example.org",
      resource=Image,
      party=FirstParty,
    )
    assert_true(req is Err(InvalidHost))
  }
  for path in ["", "login", "/a#part", "/b c", "/a\\b"] {
    let req = @moon_adblock.request(
      id="1",
      host="cdn.example.org",
      path~,
      source="example.org",
      resource=Script,
      party=FirstParty,
    )
    assert_true(req is Err(InvalidPath))
  }
}

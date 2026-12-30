///|
fn hit(text : String, url : String) -> Bool {
  let req = @moon_adblock.request_from_url(
    id="probe",
    url~,
    source_url="https://shop.example.org/Checkout",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  @moon_adblock.decide(@moon_adblock.compile(text).unwrap(), req) is Block
}

///|
test "ordinary patterns work on the complete URL and respect both anchors" {
  let url = "https://Img.Example.net:8443/Ad.js?f=1#fragment"
  for
    rule in [
      "ample.NE", "*", "**Ad**.js", "ad*.js", "Ad*^f^1^", "f^1|", "|https*net^8443^ad.*",
      "||example.net^8443^Ad.js", "||*.example.net^", "||img.example", "||example.net:8443/Ad.js",
      "|https://Img.Example.net:8443/Ad.js?f=1|$match-case",
    ] {
    assert_true(hit(rule, url))
  }
  for
    rule in [
      "|Img", "ad.js|", "||ample.net^", "||example.net/Ad.js", "||example.net^Ad.js",
      "||example.net:8443/ad.js$match-case", "|http://*", "ad^js", "fragment",
    ] {
    assert_false(hit(rule, url))
  }
  assert_true(hit("||example.net^/ad", "https://example.net//ad"))
  assert_false(hit("||example.net^", "https://example.net.org/?u=example.net"))
  assert_false(hit("||example.net^", "https://a.org/?url=https://example.net/"))
  assert_true(hit("||example.net", "https://example.net.org/"))
  assert_true(hit("||127.0.0.1^", "https://127.0.0.1:123/a"))
}

///|
test "separators consume one character or match at end" {
  for char in ["%", "-", ".", "_", "A", "0"] {
    assert_false(hit("alpha^", "https://a.org/alpha" + char))
  }
  for char in ["", "/", "?", "=", "+", "&", ":"] {
    assert_true(hit("alpha^", "https://a.org/alpha" + char))
  }
  assert_true(hit("x^y", "https://a.org/x/y"))
  assert_false(hit("x^y", "https://a.org/x//y"))
  assert_true(hit("a*b*c|", "https://a.org/abbbcababc"))
  assert_false(hit("a*b*c|", "https://a.org/abcd"))
}

///|
test "match-case works with structure, URL glob, DNS path prefix and regex" {
  for rule in ["Login", "L*gin", "||cdn.example.net/Login", "/L(?:og|i)in/"] {
    let strict = @moon_adblock.compile(rule + "$match-case").unwrap()
    let folded = @moon_adblock.compile(rule).unwrap()
    assert_true(@moon_adblock.decide(strict, sample(path="/Login")) is Block)
    assert_true(@moon_adblock.decide(strict, sample(path="/login")) is NoMatch)
    assert_true(@moon_adblock.decide(folded, sample(path="/login")) is Block)
  }
  assert_true(hit("/^https?:\\/\\/a\\.org\\/foo\\d{2}$/", "http://a.org/Foo01"))
  assert_true(hit("/foo\\/$/", "https://a.org/foo/"))
  assert_false(hit("/foo\\/$bar/", "https://a.org/foo/bar"))
  assert_true(hit("/foo\\/$bar|baz/", "https://a.org/baz"))
  assert_true(hit("/[a-z]+\\.js$/$script,third-party", "https://a.org/a.JS"))
  assert_true(hit("/price\\$5/$script", "https://a.org/price$5"))
  assert_false(hit("/foo$/", "https://a.org/foobar"))
}

///|
test "host anchors accept numeric suffixes and non-DNS pattern text" {
  let url = "http://12.34.56.78/a.js"
  for
    text in [
      "||12.34.56.78^", "||56.78^", "||34.56.78/a", "||*.78^", "||78/a.js",
    ] {
    assert_true(hit(text, url))
  }
  for
    text in [
      "||2.34.56.78^", "||6.78^", "||a_b.test^", "||bad..name^", "||256.0.0.1^",
      "||.com^", "||example.net.^", "||-foo.org^", "||foo-.org^",
    ] {
    assert_false(hit(text, url))
  }
  assert_false(hit("||56.78^", "http://156.78.test/56.78/"))
}

///|
test "indexed and fallback rules retain both original evidence lines" {
  let engine = @moon_adblock.compile(
    "/\\/login\\.js\\?v=\\d+$/\n@@*login*^v=1|$script\n||example.net^\n@@||example.net/login",
  ).unwrap()
  let ev = @moon_adblock.explain(engine, sample(path="/login.js?v=1"))
  assert_true(
    ev is { decision: Allow, block_line: Some(1), allow_line: Some(2), },
  )
  let next = @moon_adblock.compile("||example.net^").unwrap()
  let changes = @moon_adblock.compare(engine, next, [
    sample(path="/login.js?v=1"),
  ])
  assert_eq(changes.length(), 1)
  assert_eq(changes[0].before, ev)
  assert_true(changes[0].after.decision is Block)
}

///|
test "regex escape errors identify the class or the offending escape" {
  let diagnostics = @moon_adblock.inspect("/[\\/\n/[\\1]/\n/a\\/")
  assert_true(
    diagnostics
    is [
      { code: InvalidRegex, line: 1, column: 2, .. },
      { code: UnsupportedRegex, line: 2, column: 3, .. },
      { code: InvalidRegex, line: 3, column: 3, .. },
    ],
  )
}

///|
test "lazy quantifiers consume their modifier and still enforce the lower bound" {
  assert_true(hit("/a+?b$/", "https://x.test/aaab"))
  assert_false(hit("/a+?b$/", "https://x.test/b"))
  assert_true(hit("/a*?b$/", "https://x.test/b"))
}

///|
test "regular expression syntax and complexity are rejected before activation" {
  for
    pattern in [
      "(?=ahead)", "(?!negative)", "(?<=look)", "(?<!foo)", "(a)\\1", "(?i)abc",
      "(?<name>abc)", "\\k<name>", "\\p{L}",
    ] {
    let text = "  @@/" + pattern + "/$script"
    assert_true(
      @moon_adblock.compile(text) is Err([{ code: UnsupportedRegex, .. }]),
    )
  }
  for pattern in ["[oops", "(unclosed", "a{3,2}", "a{", "a**", "*x", "x)", ""] {
    assert_true(
      @moon_adblock.compile("/" + pattern + "/")
      is Err([{ code: InvalidRegex, .. }]),
    )
  }
  for
    pattern in [
      "a{513}",
      "(ab{100}){100}",
      "a{9999999999999}",
      "(".repeat(25) + "x" + ")".repeat(25),
      "a".repeat(2049),
      "(a)".repeat(33),
    ] {
    assert_true(
      @moon_adblock.compile("/" + pattern + "/")
      is Err([{ code: RegexTooComplex, .. }]),
    )
  }
  let d = @moon_adblock.inspect("ok\n  @@/abc(?=def)/")
  assert_true(d is [{ code: UnsupportedRegex, line: 2, column: 9, .. }])
}

///|
test "trailing-slash options are never swallowed as bare regexes" {
  for
    line in [
      "@@/ads/$removeparam=/foo/", "@@/ads/$script,removeparam=/a{1,2}/", "@@/ads/$redirect=noop/",
      "@@/ads/$csp=default-src 'self'; img-src https://a.test/", "/ads/$domain=a.test,csp=https://a.test/",
    ] {
    let report = @moon_adblock.compile_list(line)
    assert_false(report.complete)
    assert_true(report.diagnostics is [{ code: UnsupportedAction, .. }])
    assert_eq(
      report.stats.skipped_exceptions,
      if line.has_prefix("@@") {
        1
      } else {
        0
      },
    )
    assert_eq(@moon_adblock.rule_count(report.engine), 0)
  }
  assert_true(
    @moon_adblock.inspect("/ads/$script,domain=a.test/")
    is [{ code: InvalidDomain, .. }],
  )
  assert_true(
    @moon_adblock.inspect("/ads/$unknown=foo/")
    is [{ code: UnsupportedOption, .. }],
  )
  for
    bare in [
      "/foo$/", "/ads/$script/", "/ads/$a=b,script/", "/ads/$=b/", "/ads/$bad opt,a=b/",
    ] {
    assert_true(@moon_adblock.compile(bare) is Ok(_))
  }
}

///|
test "trailing separator pipe drops redundant end anchor like eyeo" {
  let req_sub = @moon_adblock.request_from_url(
    id="sub",
    url="https://cdn.example.net/foo/bar.js",
    source_url="https://shop.example.org/",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let req_end = @moon_adblock.request_from_url(
    id="end",
    url="https://cdn.example.net/foo/",
    source_url="https://shop.example.org/",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let req_word = @moon_adblock.request_from_url(
    id="word",
    url="https://cdn.example.net/fooa",
    source_url="https://shop.example.org/",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let single = @moon_adblock.compile("||example.net/foo^|").unwrap()
  assert_eq(@moon_adblock.decide(single, req_sub), Block)
  assert_eq(@moon_adblock.decide(single, req_end), Block)
  assert_eq(@moon_adblock.decide(single, req_word), NoMatch)
  let restored = @moon_adblock.Engine::from_bytes(single.to_bytes()).unwrap()
  assert_eq(@moon_adblock.decide(restored, req_sub), Block)
  let double = @moon_adblock.compile("foo^^|").unwrap()
  assert_eq(@moon_adblock.decide(double, req_end), Block)
  assert_eq(@moon_adblock.decide(double, req_sub), NoMatch)
}

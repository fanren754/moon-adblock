///|
test "every matching IPv4 anchor reaches evaluation even in promoted buckets" {
  let lines = [
    "||56.78^", "@@||34.56.78/a", "||12.34.56.78^", "||12.34.56.78/a", "||*.78^",
    "||2.34.56.78^", "||12.34.56.78:80/a", "||78/a.js",
  ]
  for i in 0..<40 {
    lines.push("||12.34.56.78/path\{i}")
  }
  let text = lines.iter().join("\n")
  let (rules, _) = parse_list(text)
  let engine = compile(text).unwrap()
  for port in ["", ":80"] {
    let req = request_from_url(
      id="numeric",
      url="http://12.34.56.78" + port + "/a.js",
      source_url="https://doc.test",
      party=ThirdParty,
      resource=Script,
    ).unwrap()
    let visited = []
    candidates(engine, req, r => visited.push(r.line))
    for rule in rules {
      if reference_pattern(rule.pattern, req) {
        assert_true(visited.contains(rule.line))
      }
    }
    assert_eq(explain(engine, req), reference_scan(rules, req))
  }
}

///|
/// Exercise both sides of the promotion threshold with the same requests.
/// Compare candidate lines too: full evidence alone can mask a missing
/// rule when an earlier rule of the same kind already won.
test "path buckets keep all matching prefixes, tied rules and suffix ancestors" {
  for count in [31, 32, 33, 128] {
    let lines = [
      "||cdn.example.net/LOGIN$script", "@@||cdn.example.net/login.js", "||cdn.example.net/login",
      "||cdn.example.net^", "@@||cdn.example.net/login.js?v=2$domain=shop.example.org",
      "||cdn.example.net/", "||cdn.example.net/login.js?v=2&debug", "||cdn.example.net/login.js?v=21",
      "||cdn.example.net/login.js?v=3", "||cdn.example.net/login.js.bak", "@@||cdn.example.net/login$image",
    ]
    for i in lines.length()..<count {
      lines.push("||cdn.example.net/p\{i}/")
    }
    lines.push("||example.net^")
    lines.push("@@||example.net/login.js")
    let text = lines.iter().join("\n")
    let (rules, _) = parse_list(text)
    let engine = compile(text).unwrap()
    assert_eq(rule_count(engine), count + 2)
    for
      path in [
        "/", "/l", "/LOGIN", "/login.js", "/login.js?v=2", "/login.js?v=2x", "/login.js?v=21!",
        "/login.js.bak", "/login.js.old", "/p12/a", "/z",
      ] {
      let req = request(
        id=path,
        host="img.cdn.example.net",
        path~,
        source="shop.example.org",
        party=ThirdParty,
        resource=Script,
      ).unwrap()
      let actual : Array[Int32] = []
      candidates(engine, req, r => actual.push(r.line))
      actual.sort()
      let expected = rules
        .filter(r => {
          count < 32 ||
          req.path.to_lower().has_prefix(r.prefix) ||
          r.host == "example.net"
        })
        .map(r => r.line)
      assert_eq(actual, expected)
      assert_eq(explain(engine, req), reference_scan(rules, req))
    }
  }
}

///|
test "large path buckets agree with independent scans before and after permutation" {
  let gen : Generator = { state: 0xD3C2026U, }
  let paths = [
    "/a", "/ab", "/abc", "/ab-", "/ab.", "/ab/", "/ab?", "/ab%2F", "/ad", "/b", "/b?x=",
  ]
  for n in 0..<50 {
    let lines = []
    for _ in 0..<80 {
      let prefix = gen.pick(paths) + gen.below(16).to_string()
      let marker = if gen.below(3) == 0 { "@@" } else { "" }
      let option = gen.pick([
        "", "$script", "$image", "$third-party", "$domain=shop.example.org",
      ])
      lines.push(marker + "||assets.example.net" + prefix + option)
    }
    // A branch made only of longer paths has no candidate for "/".
    lines.push("||assets.example.net/ab")
    lines.push("@@||assets.example.net/ab?1")
    let requests = (paths + ["/", "/z"]).map(base => {
      let path = if base == "/" {
        "/"
      } else {
        base + gen.below(17).to_string() + gen.pick(["", "/x", "?q=1"])
      }
      request(
        id=n.to_string(),
        host="assets.example.net",
        path~,
        source="news.example.org",
        resource=gen.pick([Script, Image]),
        party=ThirdParty,
      ).unwrap()
    })
    for order in 0..<2 {
      if order == 1 {
        for i = lines.length() - 1; i > 0; i = i - 1 {
          lines.swap(i, gen.below(i + 1))
        }
      }
      let text = lines.iter().join("\n")
      let (rules, _) = parse_list(text)
      let engine = compile(text).unwrap()
      assert_true(rule_count(engine) >= 32)
      for req in requests {
        let actual = []
        candidates(engine, req, r => actual.push(r.line))
        actual.sort()
        let expected = rules
          .filter(r => req.path.to_lower().find(r.prefix) == Some(0))
          .map(r => r.line)
        assert_eq(actual, expected)
        assert_eq(explain(engine, req), reference_scan(rules, req))
      }
    }
  }
}

///|
/// A single prefix can still have many independent source conditions.
/// The last rule is the only applicable exception for this source.
test "a shared path retains all 10000 source-specific rules" {
  let lines = ["||cdn.example.net/login$script"]
  for i in 1..<10000 {
    lines.push("@@||cdn.example.net/login$domain=s\{i}.example.org")
  }
  let text = lines.iter().join("\n")
  let engine = compile(text).unwrap()
  let (rules, _) = parse_list(text)
  assert_eq(rule_count(engine), 10000)
  for source in ["s9999.example.org", "outside.example.org"] {
    let req = request(
      id=source,
      host="cdn.example.net",
      path="/login.js",
      source~,
      resource=Script,
      party=ThirdParty,
    ).unwrap()
    let mut count = 0
    candidates(engine, req, _ => count += 1)
    assert_eq(count, 10000)
    let result = explain(engine, req)
    assert_eq(result, reference_scan(rules, req))
    assert_eq(result.block_line, Some(1))
    if source == "s9999.example.org" {
      assert_true(result.decision is Allow)
      assert_eq(result.allow_line, Some(10000))
    } else {
      assert_true(result.decision is Block)
      assert_eq(result.allow_line, None)
    }
  }
}

///|
/// Untimed oracle checks use explain_linear. The timed scan deliberately
/// shares the production predicates to isolate candidate selection from
/// the reference matcher. Both paths return complete evidence.
fn scan_for_bench(rules : Array[Rule], req : Request) -> Evidence {
  let mut block_line = None
  let mut allow_line = None
  for rule in rules {
    if (rule.host.is_empty() || domain_matches(req.host, rule.host)) &&
      applies(rule, req) {
      if rule.exception {
        allow_line = earlier(allow_line, rule.line)
      } else {
        block_line = earlier(block_line, rule.line)
      }
    }
  }
  let decision : Decision = match (allow_line, block_line) {
    (Some(_), _) => Allow
    (None, Some(_)) => Block
    _ => NoMatch
  }
  { decision, block_line, allow_line, }
}

///|
fn bench_host(pair : Int32, hot : Bool) -> String {
  if hot {
    "static.example.net"
  } else {
    "r\{pair}.example.net"
  }
}

///|
fn bench_input(n : Int32, hot : Bool) -> String {
  let lines = []
  for i in 0..<(n / 2) {
    let base = "||" + bench_host(i, hot) + "/p\{i}/"
    lines.push(
      base + "$script,third-party,domain=example.org|~shop.example.org",
    )
    lines.push("@@" + base + "login$script,domain=news.example.org")
  }
  lines.iter().join("\n")
}

///|
fn bench_batch(n : Int32, hot : Bool, miss : Bool) -> Array[Request] {
  Array::makei(120, i => {
    let pair = 37 * i % (n / 2)
    let host = if miss {
      "outside.example.com"
    } else {
      "img." + bench_host(pair, hot)
    }
    let path = match i % 3 {
      0 => "/p\{pair}/ad.js"
      1 => "/p\{pair}/login.js?v=1"
      _ => "/other.js"
    }
    request(
      id=i.to_string(),
      host~,
      path~,
      source="news.example.org",
      resource=Script,
      party=ThirdParty,
    ).unwrap()
  })
}

///|
fn measure_batch(
  it : @bench.T,
  label : String,
  rules : Array[Rule],
  engine : Engine,
  batch : Array[Request],
  expected_candidates : Array[Int32],
) -> Unit {
  for i, req in batch {
    let truth = explain_linear(rules, req)
    let expected : Decision = if expected_candidates == [0, 0, 0] {
      NoMatch
    } else {
      match i % 3 {
        0 => Block
        1 => Allow
        _ => NoMatch
      }
    }
    guard truth.decision == expected &&
      scan_for_bench(rules, req) == truth &&
      explain(engine, req) == truth else {
      abort("invalid benchmark: \{label} request \{i}")
    }
    let mut count = 0
    candidates(engine, req, _ => count += 1)
    let valid = if expected_candidates.is_empty() {
      count < rules.length()
    } else {
      count == expected_candidates[i % 3]
    }
    guard valid else {
      abort("candidate count mismatch: \{label} request \{i} saw \{count}")
    }
  }
  it.bench(name=label + " linear /120", count=5U, () => {
    for req in batch {
      it.keep(scan_for_bench(rules, req))
    }
  })
  it.bench(name=label + " indexed /120", count=5U, () => {
    for req in batch {
      it.keep(explain(engine, req))
    }
  })
}

///|
fn measure_compile(it : @bench.T, label : String, text : String) -> Unit {
  it.bench(name=label + " parse", count=5U, () => {
    it.keep(read_list(text, false))
  })
  it.bench(name=label + " compile", count=5U, () => {
    it.keep(compile(text).unwrap())
  })
}

///|
/// Construction of the input bytes and the stability check are untimed.
/// Include the exact wire size in both labels for reproducible reports.
fn measure_snapshot(it : @bench.T, label : String, engine : Engine) -> Unit {
  let bytes = engine.to_bytes()
  let restored = Engine::from_bytes(bytes).unwrap()
  guard rule_count(restored) == 10000 && restored.to_bytes() == bytes else {
    abort("snapshot mismatch: \{label}")
  }
  let size = " (\{bytes.length()} bytes)"
  it.bench(name=label + " to_bytes" + size, count=5U, () => {
    it.keep(engine.to_bytes())
  })
  it.bench(name=label + " from_bytes" + size, count=5U, () => {
    it.keep(Engine::from_bytes(bytes).unwrap())
  })
}

///|
test "bench anchored network filters" (it : @bench.T) {
  for n in [1000, 10000] {
    for hot in [false, true] {
      let layout = if hot { "hot" } else { "spread" }
      let text = bench_input(n, hot)
      let engine = compile(text).unwrap()
      let (rules, _) = parse_list(text)
      guard rule_count(engine) == n && rules.length() == n else {
        abort("benchmark rules must be distinct")
      }
      measure_compile(it, "\{n} \{layout}", text)
      if n == 10000 && !hot {
        measure_snapshot(it, "10000 spread", engine)
      }
      measure_batch(
        it,
        "\{n} \{layout}",
        rules,
        engine,
        bench_batch(n, hot, false),
        if hot {
          [1, 2, 0]
        } else {
          [2, 2, 2]
        },
      )
      if !hot {
        measure_batch(
          it,
          "\{n} miss",
          rules,
          engine,
          bench_batch(n, false, true),
          [0, 0, 0],
        )
      }
    }
  }
}

///|
test "bench generic substring and wildcard pairs" (it : @bench.T) {
  for n in [1000, 10000] {
    let lines = []
    for i in 0..<(n / 2) {
      lines.push("p\{i}/")
      lines.push("@@p\{i}/*login")
    }
    let text = lines.iter().join("\n")
    let engine = compile(text).unwrap()
    guard rule_count(engine) == n &&
      engine.network.fallback.is_empty() &&
      engine.network.buckets.is_empty() else {
      abort("expected all generic rules in postings")
    }
    let label = "\{n} generic"
    let (rules, _) = parse_list(text)
    measure_compile(it, label, text)
    if n == 10000 {
      measure_snapshot(it, label, engine)
    }
    measure_batch(it, label, rules, engine, bench_batch(n, true, false), [])
  }
}

///|
/// Same domain predicate and selector reduction as the engine for this
/// directive-free corpus. Visit every rule exactly once.
fn scan_css_for_bench(
  rules : Array[CosmeticRule],
  page : Page,
) -> CosmeticResult {
  let first : Map[String, Int32] = Map([])
  for r in rules {
    if source_matches(r.domains, r.is_specific, page.host) {
      if r.exception {
        first[r.selector] = 0
      } else if !first.contains(r.selector) {
        first[r.selector] = r.line
      }
    }
  }
  let selectors : Array[CosmeticMatch] = []
  for selector, line in first {
    if line != 0 {
      selectors.push({ selector, line, })
    }
  }
  selectors.sort_by((a, b) => a.line.compare(b.line))
  { policy: PagePolicy::none(), selectors, suppressed_by_policy: false, }
}

///|
test "bench scoped selector hits, exceptions and misses" (it : @bench.T) {
  let lines = []
  for i in 0..<5000 {
    lines.push("s\{i}.example.org##.slot-\{i}")
    lines.push("shop.s\{i}.example.org#@#.slot-\{i}")
  }
  let text = lines.iter().join("\n")
  let parsed = read_list(text, false)
  let engine = compile(text).unwrap()
  guard cosmetic_rule_count(engine) == 10000 else {
    abort("expected distinct CSS rules")
  }
  let batch = Array::makei(120, i => {
    let base = "s\{37*i%5000}.example.org"
    let host = match i % 3 {
      0 => "news." + base
      1 => "shop." + base
      _ => "elsewhere.test"
    }
    page(url="https://" + host + "/story").unwrap()
  })
  for i, page in batch {
    let truth = cosmetics_linear(parsed, page)
    guard truth == scan_css_for_bench(parsed.cosmetic, page) &&
      truth == cosmetics(engine, page) &&
      truth.selectors.length() == (if i % 3 == 0 { 1 } else { 0 }) else {
      abort("invalid CSS benchmark result at \{i}")
    }
  }
  measure_compile(it, "10000 CSS", text)
  measure_snapshot(it, "10000 CSS", engine)
  it.bench(name="10000 CSS linear /120", count=5U, () => {
    for page in batch {
      it.keep(scan_css_for_bench(parsed.cosmetic, page))
    }
  })
  it.bench(name="10000 CSS indexed /120", count=5U, () => {
    for page in batch {
      it.keep(cosmetics(engine, page))
    }
  })
}

///|
/// Use the same page-policy lookup on both paths. Scan every CSS rule in
/// source order, retaining the first eligible hide and applying exceptions last.
fn scan_generic_css_for_bench(engine : Engine, page : Page) -> CosmeticResult {
  let policy = page_policy(engine, page)
  let generichide = policy.generichide_allow_line is Some(_)
  let seen = @hashset.HashSet([])
  let allowed = @hashset.HashSet([])
  let hides : Array[CosmeticMatch] = []
  for rule in engine.cosmetic_rules {
    if generichide && !rule.is_specific && !rule.exception {
      continue
    }
    if source_matches(rule.domains, rule.is_specific, page.host) {
      if rule.exception {
        allowed.insert(rule.selector)
      } else if !seen.contains(rule.selector) {
        seen.insert(rule.selector)
        hides.push({ selector: rule.selector, line: rule.line, })
      }
    }
  }
  let selectors = if allowed.is_empty() {
    hides
  } else {
    hides.filter(m => !allowed.contains(m.selector))
  }
  { policy, selectors, suppressed_by_policy: false, }
}

///|
test "bench generic CSS and generichide" (it : @bench.T) {
  let lines = Array::makei(5000, i => "##.g-\{i}")
  for i in 0..<4990 {
    lines.push("s\{i}.example.org##.s-\{i}")
  }
  for i in 0..<10 {
    lines.push("exempt.example.org#@#.g-\{i}")
  }
  lines.push("@@||exempt.example.org^$generichide")
  let text = lines.iter().join("\n")
  let parsed = read_list(text, false)
  let engine = compile(text).unwrap()
  guard cosmetic_rule_count(engine) == 10000 && network_rule_count(engine) == 1 else {
    abort("expected 10000 CSS rules and one page directive")
  }
  let batch = Array::makei(120, i => {
    let host = match i % 4 {
      0 => "news.s\{37*i%4990}.example.org"
      2 => "plain.test"
      _ => "exempt.example.org"
    }
    page(url="https://\{host}/p\{i}").unwrap()
  })
  for i, page in batch {
    let truth = cosmetics_linear(parsed, page)
    let expected = match i % 4 {
      0 => 5001
      2 => 5000
      _ => 0
    }
    guard truth.selectors.length() == expected &&
      truth == scan_generic_css_for_bench(engine, page) &&
      truth == cosmetics(engine, page) else {
      abort("invalid generic CSS benchmark result at \{i}")
    }
  }
  it.bench(name="10000 generic CSS linear /120", count=5U, () => {
    for page in batch {
      it.keep(scan_generic_css_for_bench(engine, page))
    }
  })
  it.bench(name="10000 generic CSS indexed /120", count=5U, () => {
    for page in batch {
      it.keep(cosmetics(engine, page))
    }
  })
}

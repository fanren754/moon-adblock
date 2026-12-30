///|
/// Look at network rules in input order, before the index is built.
fn parse_list(text : String) -> (Array[Rule], Array[Diagnostic]) {
  let parsed = read_list(text, false)
  (parsed.network, parsed.diagnostics)
}

///|
/// Test-only oracle. Share the parser and value types, never the candidate
/// index, predicate helpers or evidence reducer. Walk source ancestors from
/// most specific to least specific instead of ranking matching domains.
fn reference_source(entries : Array[Domain], host : String) -> Bool {
  if entries.is_empty() {
    return true
  }
  let mut part = host[:]
  while true {
    for item in entries {
      if part == item.name[:] {
        return !item.excluded
      }
    }
    match part.split_once(".") {
      Some((_, parent)) => part = parent
      None => break
    }
  }
  entries.all(item => item.excluded)
}

///|
/// Evaluate URL positions by dynamic programming, independent of all
/// candidate indexes, the parser's index hints and the production glob.
/// Only the official regex VM is shared. Its oracle is the external corpus.
fn reference_pattern(pattern : NetworkPattern, req : Request) -> Bool {
  reference_url(pattern, req.url, req.host)
}

///|
fn reference_url(
  pattern : NetworkPattern,
  text : String,
  host : String,
) -> Bool {
  guard pattern is Plain(anchor, body, right, sensitive) else {
    match pattern {
      Regex(_, _, re) => return re.execute(text[:]).matched()
      _ => abort("not a regex")
    }
  }
  let url = if sensitive { text } else { text.to_lower() }
  let n = url.length()
  let start = url.find("://").unwrap() + 3
  let end = start + host.length()
  // Literal host/path rules dominate the independent benchmark corpus.
  if anchor is Host && !body.contains_any(chars="*^") {
    for i in start..<end {
      if (i == start || url[i - 1] == 0x2e) &&
        (!right || i + body.length() == n) &&
        url[i:].has_prefix(body) {
        return true
      }
    }
    return false
  }
  let mut active = Array::makei(n + 1, i => {
    match anchor {
      Anywhere => true
      Start => i == 0
      Host => i >= start && i < end && (i == start || url[i - 1] == 0x2e)
    }
  })
  for c in body {
    if c == '*' {
      for j in 0..<n {
        if active[j] {
          active[j + 1] = true
        }
      }
      continue
    }
    let next = Array::make(n + 1, false)
    for j in 0..<n {
      if !active[j] {
        continue
      }
      let actual = url[j].to_char().unwrap()
      next[j + 1] = if c == '^' {
        !actual.is_ascii_alphabetic() &&
        !actual.is_ascii_digit() &&
        !"-._%".contains_char(actual)
      } else {
        actual == c
      }
    }
    if c == '^' && active[n] {
      next[n] = true
    }
    active = next
  }
  if right {
    active[n]
  } else {
    active.any(v => v)
  }
}

///|
fn page_policy_linear(rules : Array[Rule], page : Page) -> PagePolicy {
  let mut document = None
  let mut elemhide = None
  let mut generichide = None
  let mut genericblock = None
  for r in rules {
    if !r.exception ||
      r.party is Some(ThirdParty) ||
      !reference_source(r.domains, page.host) ||
      !reference_url(r.pattern, page.url, page.host) {
      continue
    }
    if document is None && (r.mask & BIT_DOCUMENT) != 0U {
      document = Some(r.line)
    }
    if elemhide is None && (r.mask & BIT_ELEMHIDE) != 0U {
      elemhide = Some(r.line)
    }
    if generichide is None && (r.mask & BIT_GENERICHIDE) != 0U {
      generichide = Some(r.line)
    }
    if genericblock is None && (r.mask & BIT_GENERICBLOCK) != 0U {
      genericblock = Some(r.line)
    }
  }
  {
    document_allow_line: document,
    elemhide_allow_line: elemhide,
    generichide_allow_line: generichide,
    genericblock_allow_line: genericblock,
  }
}

///|
fn explain_linear(rules : Array[Rule], req : Request) -> Evidence {
  explain_with_policy_linear(rules, req, page_policy_linear(rules, req.page()))
}

///|
fn explain_with_policy_linear(
  rules : Array[Rule],
  req : Request,
  policy : PagePolicy,
) -> Evidence {
  let mut block_line = None
  let mut allow_line = None
  let subrequest = !(req.resource is Document)
  let resource = 1U << resource_order().search(req.resource).unwrap()
  for r in rules {
    if (r.mask & resource) == 0U ||
      (r.party is Some(p) && p != req.party) ||
      !reference_source(r.domains, req.source) ||
      !reference_pattern(r.pattern, req) {
      continue
    }
    if r.exception {
      if allow_line is None {
        allow_line = Some(r.line)
      }
    } else if block_line is None {
      if subrequest &&
        policy.document_allow_line is None &&
        policy.genericblock_allow_line is Some(_) &&
        r.domains.all(d => d.excluded) {
        continue
      }
      block_line = Some(r.line)
    }
  }
  if subrequest && policy.document_allow_line is Some(line) {
    if allow_line is None || line < allow_line.unwrap() {
      allow_line = Some(line)
    }
  }
  let decision : Decision = match (allow_line, block_line) {
    (Some(_), _) => Allow
    (None, Some(_)) => Block
    _ => NoMatch
  }
  { decision, allow_line, block_line, }
}

///|
fn cosmetics_linear(parsed : ParsedList, page : Page) -> CosmeticResult {
  active_result_linear(explain_cosmetics_linear(parsed, page))
}

///|
fn active_result_linear(css : CosmeticExplanation) -> CosmeticResult {
  {
    policy: css.policy,
    selectors: css.active,
    suppressed_by_policy: css.suppressed_by_policy,
  }
}

///|
fn explain_cosmetics_linear(
  parsed : ParsedList,
  page : Page,
) -> CosmeticExplanation {
  explain_cosmetics_with_policy_linear(
    parsed.cosmetic,
    page,
    page_policy_linear(parsed.network, page),
  )
}

///|
/// Two input-order passes need neither index buckets nor a sort. Keep the
/// first eligible hide, then move each selector to its first exception.
fn explain_cosmetics_with_policy_linear(
  rules : Array[CosmeticRule],
  page : Page,
  policy : PagePolicy,
) -> CosmeticExplanation {
  let hides : Array[CosmeticMatch] = []
  let exempted : Array[CosmeticException] = []
  if policy.document_allow_line is Some(_) ||
    policy.elemhide_allow_line is Some(_) {
    return { policy, active: [], exempted, suppressed_by_policy: true, }
  }
  let first : Map[String, Int32] = Map([])
  for rule in rules {
    if rule.exception ||
      !reference_source(rule.domains, page.host) ||
      (
        policy.generichide_allow_line is Some(_) &&
        rule.domains.all(d => d.excluded)
      ) ||
      first.contains(rule.selector) {
      continue
    }
    first[rule.selector] = rule.line
    hides.push({ selector: rule.selector, line: rule.line, })
  }
  let allowed = @hashset.HashSet([])
  for rule in rules {
    if rule.exception &&
      reference_source(rule.domains, page.host) &&
      allowed.insert_and_check(rule.selector) {
      exempted.push({
        selector: rule.selector,
        hide_line: first.get(rule.selector),
        allow_line: rule.line,
      })
    }
  }
  let active = hides.filter(item => !allowed.contains(item.selector))
  { policy, active, exempted, suppressed_by_policy: false, }
}

///|
fn resource_order() -> Array[ResourceType] {
  [
    Script,
    Image,
    Stylesheet,
    Object,
    XmlHttpRequest,
    Subdocument,
    Font,
    Media,
    WebSocket,
    WebRtc,
    Ping,
    WebBundle,
    Other,
    Popup,
    Document,
  ]
}

///|
/// Xorshift32 makes the same choices on each target and does not depend on
/// a stdlib generator version. Each test case gets a reproducible start state.
priv struct Generator {
  mut state : UInt32
}

///|
fn Generator::below(self : Generator, limit : Int32) -> Int32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  (x % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn[T] Generator::pick(self : Generator, values : Array[T]) -> T {
  values[self.below(values.length())]
}

///|
fn generated_case(gen : Generator, n : Int32) -> (Array[String], Request) {
  let host = gen.pick([
    "cdn.example.net", "img.cdn.example.net", "example.net", "ads.test", "badexample.net",
    "12.34.56.78",
  ])
  let source = gen.pick([
    "example.org", "shop.example.org", "a.shop.example.org", "b.a.shop.example.org",
    "outside.test", "12.34.56.78",
  ])
  let path = gen.pick([
    "/x", "/x/y?q=2", "/LOGIN.js", "/api%2Fv2", "/login.js.bak", "/banner42.js",
    "/a/b?a=b",
  ])
  let page_path = gen.pick([
    "/", "/news?v=1", "/news?v=2", "/LOGIN.js", "/ad/zone?x=1",
  ])
  let url = gen.pick(["https", "http", "wss"]) +
    "://" +
    host +
    gen.pick(["", "", ":8080"]) +
    path
  let source_url = "https://" + source + gen.pick(["", "", ":8443"]) + page_path
  let req = request_from_url(
    id=n.to_string(),
    url~,
    source_url~,
    resource=resource_order()[n % 15],
    party=gen.pick([ThirdParty, FirstParty]),
  ).unwrap()
  let lines = [
    "! synthetic", "", "##.slot", "example.org##.slot", "example.org,~shop.example.org,a.shop.example.org##.panel",
  ]
  let pattern = "||" + host + "^"
  match gen.below(6) {
    0 => {
      lines.push(pattern)
      lines.push("@@|" + url + "|")
    }
    1 => lines.push(pattern)
    2 => lines.push("@@" + pattern)
    3 => {
      lines.push("||example.net^")
      lines.push("||cdn.example.net^")
    }
    4 => lines.push(pattern + "$popup,document")
    _ => ()
  }
  let patterns = [
    "login",
    "x^y^q",
    "LOGIN.js$match-case",
    "||example.net^",
    "||56.78^",
    "||12.34.56.78:8080/",
    "|https://*^x*",
    "||*.net^*",
    "a*b",
    "ab",
    "x*y?q=2|",
    "||cdn.example.net/",
    "||ads.test^",
    "login.js|",
    "/banner[0-9]+\\.js$/",
    "/^https?:\\/\\/.*LOGIN/$match-case",
    "*^a^b*",
    "||" + host + "/x",
    "|" + url + "|",
    pattern,
    path,
  ]
  let options = [
    "~image,script", "script,~image", "~image,popup", "document", "script,image",
    "popup", "third-party", "~third-party", "match-case", "domain=example.org|~shop.example.org|a.shop.example.org",
    "domain=a.shop.example.org|~shop.example.org|example.org,third-party", "domain=~example.org",
    "domain=12.34.56.78",
  ]
  for _ in 0..<(3 + gen.below(6)) {
    let marker = gen.pick(["", "", "@@"])
    let pat = gen.pick(patterns)
    let opt = if pat.has_suffix("$match-case") || gen.below(4) == 0 {
      ""
    } else {
      "$" + gen.pick(options)
    }
    lines.push(marker + pat + opt)
  }
  for _ in 0..<(1 + gen.below(3)) {
    let target = gen.pick([
      "|" + source_url + "|",
      "||" + source + page_path,
      "||example.org/news?v=1|",
      "news^v=2|",
      "||56.78^",
      "ad*zone^x",
      "LOGIN.js",
      "/news\\?v=[12]$/",
      "||" + source + "^",
    ])
    let opt = gen.pick([
      "document", "elemhide", "generichide", "genericblock", "generichide,genericblock",
      "document,genericblock", "elemhide,~third-party", "genericblock,domain=example.org|~shop.example.org|a.shop.example.org",
      "document,third-party",
    ])
    lines.push("@@" + target + "$" + opt)
  }
  for _ in 0..<(2 + gen.below(4)) {
    let scope = gen.pick([
      "", source, "example.org", "~shop.example.org", "example.org,~shop.example.org,a.shop.example.org",
      "12.34.56.78",
    ])
    lines.push(
      scope +
      gen.pick(["##", "#@#"]) +
      gen.pick([".slot", ".panel", "#id", "div[data-x='a:b']"]),
    )
  }
  if gen.below(3) == 0 {
    lines.push(gen.pick(lines))
  }
  (lines, req)
}

///|
fn compare_scans(
  text : String,
  req : Request,
  state : UInt32,
) -> Evidence raise {
  let parsed = read_list(text, false)
  guard !parsed.diagnostics.any(d => d.severity == Fatal) else {
    fail(
      "invalid generated rules seed \{state} \{parsed.diagnostics[0]}\n\{text}",
    )
  }
  let engine = build_engine(parsed.network, parsed.cosmetic)
  let rules = parsed.network
  let source = req.page()
  let actual = explain(engine, req)
  let expected = explain_linear(rules, req)
  let expected_css = explain_cosmetics_linear(parsed, source)
  let policy = expected_css.policy
  let css = active_result_linear(expected_css)
  let actual_css = explain_cosmetics(engine, source)
  if actual != expected ||
    page_policy(engine, source) != policy ||
    actual_css != expected_css ||
    cosmetics(engine, source) != css {
    fail(
      "case \{req.id} seed \{state} \{req}\n\{text}\nlinear \{expected} \{expected_css}\nindexed \{actual} \{actual_css}",
    )
  }
  let bytes = engine.to_bytes()
  guard Engine::from_bytes(bytes) is Ok(restored) &&
    restored.to_bytes() == bytes &&
    explain(restored, req) == expected &&
    page_policy(restored, source) == policy &&
    cosmetics(restored, source) == css &&
    explain_cosmetics(restored, source) == expected_css else {
    fail("snapshot mismatch, case \{req.id}, seed \{state}\n\{text}")
  }
  // A clean policy exercises selectors and direct evidence even when
  // automatic evaluation would hide them under a document exception.
  for p in [policy, PagePolicy::none()] {
    let explicit = explain_cosmetics_with_policy_linear(
      parsed.cosmetic,
      source,
      p,
    )
    if explain_with_policy(engine, req, p) !=
      explain_with_policy_linear(rules, req, p) ||
      explain_cosmetics_with_policy(engine, source, p) != explicit ||
      cosmetics_with_policy(engine, source, p) != active_result_linear(explicit) {
      fail("explicit policy \{p}, case \{req.id}, seed \{state}\n\{text}")
    }
  }
  actual
}

///|
test "10000 seeded cases and permutations preserve decisions and exact evidence" {
  let gen : Generator = { state: 0x20261227U, }
  let mut blocks = 0
  let mut allows = 0
  let mut misses = 0
  let mut overrides = 0
  for n in 0..<10000 {
    let state = gen.state
    let (lines, req) = generated_case(gen, n)
    let original = compare_scans(lines.iter().join("\n"), req, state)
    match original.decision {
      Block => blocks += 1
      Allow => allows += 1
      NoMatch => misses += 1
    }
    if original.block_line is Some(_) && original.allow_line is Some(_) {
      overrides += 1
    }
    // Fisher-Yates. Original line numbers can change on permutation.
    for i = lines.length() - 1; i > 0; i = i - 1 {
      lines.swap(i, gen.below(i + 1))
    }
    let shuffled = compare_scans(lines.iter().join("\r\n"), req, state)
    if original.decision != shuffled.decision {
      fail(
        "order changed decision: case \{n}, seed \{state}, \{original} -> \{shuffled}",
      )
    }
  }
  // Freeze the corpus distribution across targets, including cases
  // where an exception and blocking rule both provide evidence.
  assert_eq([blocks, allows, misses, overrides], [2015, 5498, 2487, 3290])
}

///|
test "mixed network patterns agree with all-position scans before and after reversal" {
  let gen : Generator = { state: 0x20261228U, }
  let pieces = ["a", "b", "*", "^", "/", "?", "_", ".", "%", "X", "1", "=", "-"]
  let rules = [
    "||example.net^", "||cdn.example.net/A", "||*.net^*", "||example.net", "@@/\\/B[ab]+$/",
    "|https://cdn.*^ab*", "||example.net^/a", "||exam*net^", "/^https?:\\/\\/.*X/$match-case",
    "A^", "^^", "*/x?|", "@@A*B$match-case",
  ]
  for _ in 0..<400 {
    let host = gen.pick([
      "cdn.example.net", "example.net", "notexample.net", "a.b.example.net", "aa.test",
    ])
    let path = "/" + Array::makei(9, _ => gen.pick(pieces)).iter().join("")
    let port = gen.pick(["", ":8080"])
    let url = gen.pick(["https", "http", "ws"]) + "://" + host + port + path
    let req = request_from_url(
      id="sample",
      url~,
      source_url="https://example.org/test",
      resource=Script,
      party=ThirdParty,
    ).unwrap()
    let lines = Array::makei(9, _ => {
      let pat = Array::makei(5, _ => gen.pick(pieces)).iter().join("")
      gen.pick(["", "@@"]) +
      gen.pick(["", "|https://", "||example.net/", "||a*"]) +
      "a" +
      pat +
      gen.pick(["", "|", "$match-case"])
    })
    for _ in 0..<5 {
      lines.push(gen.pick(rules))
    }
    let a = compare_scans(lines.iter().join("\n"), req, gen.state)
    let b = compare_scans(lines.rev().iter().join("\n"), req, gen.state)
    assert_eq(a.decision, b.decision)
  }
}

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
fn reference_scan(rules : Array[Rule], req : Request) -> Evidence {
  let mut block_line : Int32? = None
  let mut allow_line : Int32? = None
  for r in rules {
    if req.host != r.host && !req.host.has_suffix("." + r.host) {
      continue
    }
    if !r.prefix.is_empty() && req.path.to_lower().find(r.prefix) != Some(0) {
      continue
    }
    if r.party is Some(p) && p != req.party {
      continue
    }
    if !r.resources.is_empty() && !r.resources.any(t => t == req.resource) {
      continue
    }
    if !reference_source(r.domains, req.source) {
      continue
    }
    // parse_list keeps original input order, so the first match wins each slot.
    if r.exception {
      if allow_line is None {
        allow_line = Some(r.line)
      }
    } else if block_line is None {
      block_line = Some(r.line)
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
  let targets = [
    "example.net", "cdn.example.net", "a.cdn.example.net", "ads.test", "img.ads.test",
  ]
  let paths = ["/", "/x", "/x/y?q=2", "/LOGIN.js", "/api%2Fv2", "/login.js.bak"]
  let kinds : Array[ResourceType] = [
    Script,
    Image,
    Stylesheet,
    XmlHttpRequest,
    Subdocument,
    Other,
  ]
  let req = request(
    id=n.to_string(),
    host=gen.pick([
      "cdn.example.net", "a.cdn.example.net", "b.a.cdn.example.net", "ads.test",
      "img.ads.test", "badexample.net", "elsewhere.org",
    ]),
    path=gen.pick(paths),
    source=gen.pick([
      "example.org", "shop.example.org", "a.shop.example.org", "b.a.shop.example.org",
      "badexample.org", "other.test",
    ]),
    resource=gen.pick(kinds),
    party=gen.pick([ThirdParty, FirstParty]),
  ).unwrap()
  let lines : Array[String] = []
  // Seed some lists with two matches and a parent/child collision. Others
  // stay sparse so that NoMatch and isolated exceptions are well exercised.
  match n % 6 {
    0 => {
      lines.push("||" + req.host + "^")
      lines.push("@@||" + req.host + req.path)
    }
    1 => lines.push("||" + req.host + "^")
    2 => lines.push("@@||" + req.host + "^")
    3 => {
      lines.push("||example.net^")
      lines.push("||cdn.example.net^")
    }
    _ => ()
  }
  let selectors = ["^", "^", "/", "/x", "/x/y", "/login.js", "/api%2fv2"]
  let types = [
    "script", "image", "stylesheet", "xmlhttprequest", "subdocument", "script,image",
  ]
  let domains = [
    "example.org", "~shop.example.org", "example.org|~shop.example.org", "a.shop.example.org|~shop.example.org|example.org",
    "~example.org|a.shop.example.org",
  ]
  let count = gen.below(14) + 1
  for _ in 0..<count {
    let choice = gen.below(12)
    if choice == 0 {
      lines.push("! comment")
      continue
    }
    if choice == 1 {
      lines.push("")
      continue
    }
    if choice == 2 && !lines.is_empty() {
      lines.push(gen.pick(lines))
      continue
    }
    let marker = if gen.below(3) == 0 { "@@||" } else { "||" }
    let pattern = marker + gen.pick(targets) + gen.pick(selectors)
    let opts = []
    if gen.below(2) == 0 {
      opts.push(gen.pick(types))
    }
    if gen.below(3) == 0 {
      opts.push(gen.pick(["third-party", "~third-party"]))
    }
    if gen.below(2) == 0 {
      opts.push("domain=" + gen.pick(domains))
    }
    let extra = if opts.is_empty() { "" } else { "$" + opts.iter().join(",") }
    lines.push(pattern + extra)
  }
  (lines, req)
}

///|
fn compare_scans(
  text : String,
  req : Request,
  state : UInt32,
) -> Evidence raise {
  let (rules, _) = parse_list(text)
  let actual = explain(compile(text).unwrap(), req)
  let expected = reference_scan(rules, req)
  if actual != expected {
    fail(
      "case \{req.id} seed \{state} \{req}\n\{text}\nlinear \{expected}\nindexed \{actual}",
    )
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
  assert_eq([blocks, allows, misses, overrides], [2655, 4037, 3308, 2417])
}

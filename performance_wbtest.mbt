///|
/// Untimed oracle checks use explain_linear. The timed scan deliberately
/// shares the production predicates, so it doesn't pay for the test oracle's
/// dot-prefixed strings. Both paths return complete evidence for each request.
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
    let expected : Decision = if expected_candidates[0] == 0 {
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
    guard count == expected_candidates[i % 3] else {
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
      it.bench(name="\{n} \{layout} compile", count=5U, () => {
        it.keep(compile(text).unwrap())
      })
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

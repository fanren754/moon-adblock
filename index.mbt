///|
/// Build only after the entire list passes validation, including exceptions.
pub fn compile(text : String) -> Result[Engine, Array[Diagnostic]] {
  let (rules, diagnostics) = parse_list(text)
  if diagnostics.any(d => d.severity == Fatal) {
    return Err(diagnostics)
  }
  let buckets : Map[String, Array[Rule]] = Map([])
  for rule in rules {
    buckets.get_or_init(rule.host, () => []).push(rule)
  }
  Ok({ buckets, count: rules.length(), })
}

///|
/// The grammar anchors every rule at a DNS label boundary. No token
/// heuristics are needed, and exceptions are indexed like block rules.
fn candidates(engine : Engine, host : String, visit : (Rule) -> Unit) -> Unit {
  let mut suffix = host[:]
  while true {
    if engine.buckets.get_from_string(suffix) is Some(bucket) {
      for rule in bucket {
        visit(rule)
      }
    }
    match suffix.split_once(".") {
      Some((_, rest)) => suffix = rest
      None => break
    }
  }
}

///|
/// Number of active rules, including exceptions, after exact deduplication.
pub fn rule_count(engine : Engine) -> Int32 {
  engine.count
}

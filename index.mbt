///|
/// Build only after the entire list passes validation, including exceptions.
pub fn compile(text : String) -> Result[Engine, Array[Diagnostic]] {
  let (rules, diagnostics) = parse_list(text)
  if diagnostics.any(d => d.severity == Fatal) {
    return Err(diagnostics)
  }
  Ok(build_engine(rules))
}

///|
fn build_engine(rules : Array[Rule]) -> Engine {
  let buckets : Map[String, Bucket] = Map([])
  let fallback = []
  for rule in rules {
    if rule.host.is_empty() {
      fallback.push(rule)
      continue
    }
    let bucket = buckets.get_or_init(rule.host, () => {
      rules: [],
      paths: None,
    })
    bucket.rules.push(rule)
  }
  for _, bucket in buckets {
    if bucket.rules.length() >= 32 {
      bucket.paths = Some(group_paths(bucket.rules))
    }
  }
  { buckets, fallback, count: rules.length(), }
}

///|
/// Keep small buckets flat. For larger buckets, sort rules in place and
/// store one half-open range for each distinct literal path prefix.
priv struct Bucket {
  rules : Array[Rule]
  mut paths : Array[PathGroup]?
}

///|
priv struct PathGroup {
  prefix : String
  start : Int32
  end : Int32
  parent : Int32
}

///|
fn group_paths(rules : Array[Rule]) -> Array[PathGroup] {
  // String.compare orders by length first. The parent links require
  // lexical order here and in binary_search_by below.
  rules.sort_by((a, b) => a.prefix.lexical_compare(b.prefix))
  let groups : Array[PathGroup] = []
  let mut start = 0
  while start < rules.length() {
    let prefix = rules[start].prefix
    let mut end = start + 1
    while end < rules.length() && rules[end].prefix == prefix {
      end += 1
    }
    // All strings sharing a prefix are contiguous. Once a group no
    // longer contains the next path, later paths cannot return to it.
    let mut parent = groups.length() - 1
    while parent >= 0 && !prefix.has_prefix(groups[parent].prefix) {
      parent = groups[parent].parent
    }
    groups.push({ prefix, start, end, parent, })
    start = end
  }
  groups
}

///|
fn Bucket::visit(
  self : Bucket,
  path : StringView,
  visit : (Rule) -> Unit,
) -> Unit {
  guard self.paths is Some(groups) else {
    for rule in self.rules {
      visit(rule)
    }
    return
  }
  // Every matching prefix is <= path and also prefixes its predecessor
  // in the sorted list (or is the exact hit). A predecessor can itself
  // be a non-match, so check before visiting its rules.
  let mut i = match
    groups.binary_search_by(g => g.prefix[:].lexical_compare(path)) {
    Ok(exact) => exact
    Err(insertion) => insertion - 1
  }
  while i >= 0 {
    let group = groups[i]
    if path.has_prefix(group.prefix) {
      for j in group.start..<group.end {
        visit(self.rules[j])
      }
    }
    i = group.parent
  }
}

///|
/// Unconstrained patterns always participate, including exceptions.
fn candidates(engine : Engine, req : Request, visit : (Rule) -> Unit) -> Unit {
  for rule in engine.fallback {
    visit(rule)
  }
  let mut suffix = req.host[:]
  while true {
    if engine.buckets.get_from_string(suffix) is Some(bucket) {
      bucket.visit(req.folded_path(), visit)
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

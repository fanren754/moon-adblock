///|
/// Build only after the entire list passes validation, including exceptions.
pub fn compile(text : String) -> Result[Engine, Array[Diagnostic]] {
  let parsed = read_list(text, false)
  if parsed.diagnostics.any(d => d.severity == Fatal) {
    return Err(parsed.diagnostics)
  }
  Ok(build_engine(parsed))
}

///|
fn build_engine(parsed : ParsedList) -> Engine {
  let rules = parsed.network
  let directives = rules.filter(r => {
    r.exception &&
    (
      r.mask &
      (BIT_DOCUMENT | BIT_ELEMHIDE | BIT_GENERICHIDE | BIT_GENERICBLOCK)
    ) !=
    0U
  })
  {
    network_count: rules.length(),
    network: RuleIndex::build(rules),
    has_page_exceptions: !directives.is_empty(),
    page_exceptions: RuleIndex::build(directives),
    cosmetic: CosmeticIndex::build(parsed.cosmetic),
  }
}

///|
priv struct RuleIndex {
  buckets : Map[String, Bucket]
  fallback : Array[Rule]
}

///|
fn RuleIndex::build(rules : Array[Rule]) -> RuleIndex {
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
  { buckets, fallback, }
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
  engine.network.visit(req.host, req.folded_path(), req.is_ip, visit)
}

///|
fn RuleIndex::visit(
  self : RuleIndex,
  host : String,
  path : StringView,
  exact_host_only : Bool,
  visit : (Rule) -> Unit,
) -> Unit {
  for rule in self.fallback {
    visit(rule)
  }
  let mut suffix = host[:]
  while true {
    if self.buckets.get_from_string(suffix) is Some(bucket) {
      bucket.visit(path, visit)
    }
    // No proper suffix of a canonical IPv4 address can be an index key.
    if exact_host_only {
      break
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
  network_rule_count(engine) + cosmetic_rule_count(engine)
}

///|
/// Number of compiled network rules, including exceptions and directives.
pub fn network_rule_count(engine : Engine) -> Int32 {
  engine.network_count
}

///|
/// Number of compiled hiding and selector exception rules before page filtering.
pub fn cosmetic_rule_count(engine : Engine) -> Int32 {
  engine.cosmetic.count
}

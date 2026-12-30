///|
/// Build only after the entire list passes validation, including exceptions.
pub fn compile(text : String) -> Result[Engine, Array[Diagnostic]] {
  let parsed = read_list(text, false)
  if parsed.diagnostics.any(d => d.severity == Fatal) {
    return Err(parsed.diagnostics)
  }
  Ok(build_engine(parsed.network, parsed.cosmetic))
}

///|
fn build_engine(rules : Array[Rule], cosmetic : Array[CosmeticRule]) -> Engine {
  let directives = rules.filter(r => {
    r.exception &&
    (
      r.mask &
      (BIT_DOCUMENT | BIT_ELEMHIDE | BIT_GENERICHIDE | BIT_GENERICBLOCK)
    ) !=
    0U
  })
  {
    network_rules: rules,
    cosmetic_rules: cosmetic,
    network: RuleIndex::build(rules),
    has_page_exceptions: !directives.is_empty(),
    page_exceptions: RuleIndex::build(directives),
    cosmetic: CosmeticIndex::build(cosmetic),
  }
}

///|
priv struct RuleIndex {
  buckets : Map[String, Bucket]
  trigrams : Map[Int32, Array[Rule]]
  fallback : Array[Rule]
}

///|
fn pack_trigram(a : Int32, b : Int32, c : Int32) -> Int32 {
  (a << 16) | (b << 8) | c
}

///|
/// A plain match must contain every literal run, even after case folding.
/// Star and separator can consume variable text, so restart at either one.
fn mandatory_trigrams(pattern : NetworkPattern, emit : (Int32) -> Unit) -> Unit {
  guard pattern is Plain(_, body, _, _) else { return }
  let mut run = 0
  let mut prev2 = 0
  let mut prev1 = 0
  for i in 0..<body.length() {
    let c = ascii_lower(body[i]).to_int()
    if c == 42 || c == 94 || c >= 128 {
      run = 0
    } else {
      run += 1
      if run >= 3 {
        emit(pack_trigram(prev2, prev1, c))
      }
      prev2 = prev1
      prev1 = c
    }
  }
}

///|
fn RuleIndex::build(rules : Array[Rule]) -> RuleIndex {
  let buckets : Map[String, Bucket] = Map([])
  let trigrams : Map[Int32, Array[Rule]] = Map([])
  let generic : Array[Rule] = []
  // High 32 bits: last source line. Low 32 bits: distinct rule count.
  let stats : Map[Int32, Int64] = Map([])
  let fallback = []
  for rule in rules {
    if rule.host.is_empty() {
      generic.push(rule)
      let line_bits = rule.line.to_int64() << 32
      mandatory_trigrams(rule.pattern, key => {
        match stats.get(key) {
          None => stats[key] = line_bits | 1L
          Some(entry) =>
            if (entry >> 32).to_int() != rule.line {
              stats[key] = line_bits | ((entry & 0xffffffffL) + 1L)
            }
        }
      })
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
  for rule in generic {
    let mut best = -1
    let mut count = generic.length() + 1
    mandatory_trigrams(rule.pattern, key => {
      let hits = (stats[key] & 0xffffffffL).to_int()
      if hits < count || (hits == count && key < best) {
        best = key
        count = hits
      }
    })
    if best < 0 {
      fallback.push(rule)
    } else {
      trigrams.get_or_init(best, () => []).push(rule)
    }
  }
  { buckets, trigrams, fallback, }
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
  engine.network.visit(
    req.host,
    req.folded_path(),
    req.folded_url,
    req.is_ip,
    visit,
  )
}

///|
fn RuleIndex::visit(
  self : RuleIndex,
  host : String,
  path : StringView,
  folded_url : String,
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
  if self.trigrams.is_empty() {
    return
  }
  // Validated URLs are ASCII. Read code units directly, with no substring
  // creation. Only the third and later distinct hits need a set.
  let mut first = -1
  let mut second = -1
  let mut seen : @hashset.HashSet[Int32]? = None
  for i in 2..<folded_url.length() {
    let key = pack_trigram(
      folded_url[i - 2].to_int(),
      folded_url[i - 1].to_int(),
      folded_url[i].to_int(),
    )
    if key == first || key == second {
      continue
    }
    guard self.trigrams.get(key) is Some(rules) else { continue }
    if first < 0 {
      first = key
    } else if second < 0 {
      second = key
    } else if seen is Some(keys) {
      if !keys.insert_and_check(key) {
        continue
      }
    } else {
      seen = Some(@hashset.HashSet([key]))
    }
    for rule in rules {
      visit(rule)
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
  engine.network_rules.length()
}

///|
/// Number of compiled hiding and selector exception rules before page filtering.
pub fn cosmetic_rule_count(engine : Engine) -> Int32 {
  engine.cosmetic_rules.length()
}

///|
/// A surviving selector and its earliest active hiding line.
#derive(Eq, @debug.Debug)
pub struct CosmeticMatch {
  selector : String
  line : Int32
}

///|
/// Selectors in original line order. suppressed_by_policy is true only
/// when document or elemhide disables the entire query.
#derive(Eq, @debug.Debug)
pub struct CosmeticResult {
  policy : PagePolicy
  selectors : Array[CosmeticMatch]
  suppressed_by_policy : Bool
}

///|
/// Earliest matching #@# line and the first eligible ## line for the same
/// selector. The hiding line is absent for a standalone exception.
#derive(Eq, @debug.Debug)
pub struct CosmeticException {
  selector : String
  hide_line : Int32?
  allow_line : Int32
}

///|
/// Active selectors in hiding-line order and exemptions in exception-line
/// order. Whole-page suppression leaves both arrays empty.
#derive(Eq, @debug.Debug)
pub struct CosmeticExplanation {
  policy : PagePolicy
  active : Array[CosmeticMatch]
  exempted : Array[CosmeticException]
  suppressed_by_policy : Bool
}

///|
/// Selector set changes. Added lines belong to the new engine, removed
/// lines to the old one.
#derive(Eq, @debug.Debug)
pub struct CosmeticChange {
  page_url : String
  added : Array[CosmeticMatch]
  removed : Array[CosmeticMatch]
}

///|
priv struct CosmeticRule {
  line : Int32
  selector : String
  domains : Array[Domain]
  is_specific : Bool
  exception : Bool
}

///|
priv struct CosmeticParts {
  scope : StringView
  selector : StringView
  exception : Bool
  extended : Bool
}

///|
/// Split only on the first hash, so an ID or attribute in the selector
/// cannot change the rule kind. Leave URL regexes to the network parser.
fn cosmetic_parts(text : StringView) -> CosmeticParts? {
  guard text.split_once("#") is Some((scope, rest)) &&
    !scope.contains_any(chars="/|!@") else {
    return None
  }
  let exception = rest.has_prefix("@")
  let tail = if exception { rest[1:] } else { rest }
  if tail.has_prefix("#") {
    Some({ scope, selector: tail[1:], exception, extended: false, })
  } else if tail.has_prefix("?#") ||
    tail.has_prefix("$#") ||
    tail.has_prefix("%#") {
    Some({ scope, selector: tail[2:], exception, extended: true, })
  } else {
    None
  }
}

///|
let procedural_names : ReadOnlyArray[String] = [
  "style", "remove", "remove-attr", "remove-class", "has-text", "matches-css", "matches-css-before",
  "matches-css-after", "matches-path", "matches-attr", "matches-prop", "matches-media",
  "min-text-length", "xpath", "upward", "watch-attr", "others", "if", "if-not", "contains",
  "nth-ancestor",
]

///|
fn procedural_selector(op : StringView) -> Bool {
  if has_lower_prefix(op, "-abp-") || has_lower_prefix(op, "-ext-") {
    return true
  }
  let mut end = 0
  while end < op.length() {
    let c = ascii_lower(op[end])
    if c != '-' && (c < 'a' || c > 'z') {
      break
    }
    end += 1
  }
  // Preserve the four whitespace characters accepted by trim_start().
  let mut i = end
  while i < op.length() {
    match op[i] {
      ' ' | '\t' | '\n' | '\r' => i += 1
      '(' => {
        let candidate = op[:end]
        for name in procedural_names {
          if matches_lower(candidate, name) {
            return true
          }
        }
        return false
      }
      _ => return false
    }
  }
  false
}

///|
/// Recognize extensions outside quoted strings and escaped CSS text.
/// This is a dialect guard, not a complete browser CSS grammar.
fn unsupported_selector(selector : StringView) -> Bool {
  if has_lower_prefix(selector, "+js(") || selector.has_prefix("^") {
    return true
  }
  let mut quote : UInt16 = 0
  let mut escaped = false
  for i in 0..<selector.length() {
    let ch = selector[i]
    if escaped {
      escaped = false
    } else if ch == 0x5c {
      escaped = true
    } else if quote != 0 {
      if ch == quote {
        quote = 0
      }
    } else if ch == 0x27 || ch == 0x22 {
      quote = ch
    } else if ch == 0x3a {
      if procedural_selector(selector[i + 1:]) {
        return true
      }
    } else if ch == 0x7b ||
      ch == 0x7d ||
      ch == 0x3b ||
      ch == 0 ||
      (ch == 0x2f && selector[i:].has_prefix("/*")) {
      // Do not return declaration blocks or comment-obfuscated actions.
      return true
    }
  }
  quote != 0 || escaped
}

///|
fn parse_cosmetic(
  parts : CosmeticParts,
  line : Int32,
  column : Int32,
  importing : Bool,
) -> Result[(ParsedRule, Diagnostic?), Diagnostic] {
  let separator = column + parts.scope.length()
  if parts.extended {
    return Err(fatal(UnsupportedCosmetic, line, separator))
  }
  let pos = separator + (if parts.exception { 3 } else { 2 })
  let selector = parts.selector.trim_by(c => c.is_whitespace())
  if selector.is_empty() {
    return Err(fatal(InvalidTarget, line, pos))
  }
  if unsupported_selector(selector) {
    return Err(fatal(UnsupportedCosmetic, line, pos))
  }
  let (domains, warning) = if parts.scope.is_empty() {
    ([], None)
  } else {
    match parse_domains(parts.scope, ",", line, column, importing) {
      Ok(parsed) => parsed
      Err(d) => return Err(d)
    }
  }
  let rule : CosmeticRule = {
    line,
    selector: selector.to_owned(),
    domains,
    is_specific: domains.any(d => !d.excluded),
    exception: parts.exception,
  }
  Ok((Cosmetic(rule), warning))
}

///|
/// Both text compilation and MADB decoding supply rules in line order.
/// Keep the first unconditional hide for each selector in that order.
priv struct CosmeticIndex {
  unconditional_hide : Array[CosmeticMatch]
  unconditional_hide_lines : Map[String, Int32]
  generic_scoped_hide : Array[CosmeticRule]
  generic_allow : Array[CosmeticRule]
  by_domain : Map[String, Array[CosmeticRule]]
}

///|
fn CosmeticIndex::build(rules : Array[CosmeticRule]) -> CosmeticIndex {
  let unconditional_hide : Array[CosmeticMatch] = []
  let unconditional_hide_lines = Map([])
  let generic_scoped_hide = []
  let generic_allow = []
  let by_domain : Map[String, Array[CosmeticRule]] = Map([])
  for rule in rules {
    if rule.is_specific {
      for domain in rule.domains {
        if !domain.excluded {
          by_domain.get_or_init(domain.name, () => []).push(rule)
        }
      }
    } else if rule.exception {
      generic_allow.push(rule)
    } else if rule.domains.is_empty() {
      if !unconditional_hide_lines.contains(rule.selector) {
        unconditional_hide_lines[rule.selector] = rule.line
        unconditional_hide.push({ selector: rule.selector, line: rule.line, })
      }
    } else {
      generic_scoped_hide.push(rule)
    }
  }
  {
    unconditional_hide,
    unconditional_hide_lines,
    generic_scoped_hide,
    generic_allow,
    by_domain,
  }
}

///|
/// Query the page's active basic CSS selectors under its own policy.
pub fn cosmetics(engine : Engine, page : Page) -> CosmeticResult {
  cosmetics_with_policy(engine, page, page_policy(engine, page))
}

///|
/// Apply an explicit policy. Exceptions compare exact selector strings
/// and remain active even when generic hiding is disabled.
pub fn cosmetics_with_policy(
  engine : Engine,
  page : Page,
  policy : PagePolicy,
) -> CosmeticResult {
  query_cosmetics(engine, page, policy, None)
}

///|
/// Explain basic CSS hiding and exceptions under the page's own policy.
pub fn explain_cosmetics(engine : Engine, page : Page) -> CosmeticExplanation {
  explain_cosmetics_with_policy(engine, page, page_policy(engine, page))
}

///|
/// Explain CSS with a precomputed or inherited policy. Generic hiding
/// exceptions skip only generic ## rules, preserving every matching #@#.
pub fn explain_cosmetics_with_policy(
  engine : Engine,
  page : Page,
  policy : PagePolicy,
) -> CosmeticExplanation {
  let exempted : Array[CosmeticException] = []
  let result = query_cosmetics(engine, page, policy, Some(exempted))
  exempted.sort_by((a, b) => {
    if a.allow_line == b.allow_line {
      a.selector.lexical_compare(b.selector)
    } else {
      a.allow_line.compare(b.allow_line)
    }
  })
  {
    policy,
    active: result.selectors,
    exempted,
    suppressed_by_policy: result.suppressed_by_policy,
  }
}

///|
/// Both queries share candidate selection and reduction. Only explanation
/// callers need to materialize and sort the cancelled selectors.
fn query_cosmetics(
  engine : Engine,
  page : Page,
  policy : PagePolicy,
  exempted : Array[CosmeticException]?,
) -> CosmeticResult {
  if policy.document_allow_line is Some(_) ||
    policy.elemhide_allow_line is Some(_) {
    return { policy, selectors: [], suppressed_by_policy: true, }
  }
  // A later domain bucket can contain an earlier line of either kind.
  let index = engine.cosmetic
  let generichide = policy.generichide_allow_line is Some(_)
  let scoped_hide : Map[String, Int32] = Map([])
  let allow_lines : Map[String, Int32] = Map([])
  fn collect(rules : Array[CosmeticRule]) -> Unit {
    for rule in rules {
      if source_matches(rule.domains, rule.is_specific, page.host) {
        let lines = if rule.exception { allow_lines } else { scoped_hide }
        if lines.get(rule.selector) is Some(previous) && previous <= rule.line {
          continue
        }
        lines[rule.selector] = rule.line
      }
    }
  }
  if !generichide {
    collect(index.generic_scoped_hide)
  }
  collect(index.generic_allow)
  let mut suffix = page.host[:]
  while true {
    if index.by_domain.get_from_string(suffix) is Some(rules) {
      collect(rules)
    }
    if page.is_ip {
      break
    }
    match suffix.split_once(".") {
      Some((_, rest)) => suffix = rest
      None => break
    }
  }
  let use_unconditional = !generichide && !index.unconditional_hide.is_empty()
  for selector, allow_line in allow_lines {
    let scoped = scoped_hide.remove_and_get(selector)
    if exempted is Some(items) {
      let hide_line = if use_unconditional &&
        index.unconditional_hide_lines.get(selector) is Some(line) {
        earlier(scoped, line)
      } else {
        scoped
      }
      items.push({ selector, hide_line, allow_line, })
    }
  }
  let scoped_matches : Array[CosmeticMatch] = Array(
    capacity=scoped_hide.length(),
  )
  if !use_unconditional {
    for selector, line in scoped_hide {
      scoped_matches.push({ selector, line, })
    }
    scoped_matches.sort_by((a, b) => a.line.compare(b.line))
    return { policy, selectors: scoped_matches, suppressed_by_policy: false, }
  }
  let overridden = @hashset.HashSet([])
  for selector, line in scoped_hide {
    if index.unconditional_hide_lines.get(selector) is Some(first) {
      if first <= line {
        continue
      }
      overridden.insert(selector)
    }
    scoped_matches.push({ selector, line, })
  }
  let generic = index.unconditional_hide
  if allow_lines.is_empty() && scoped_matches.is_empty() {
    // The public result is mutable. Never expose the engine's array.
    return { policy, selectors: generic.copy(), suppressed_by_policy: false, }
  }
  scoped_matches.sort_by((a, b) => a.line.compare(b.line))
  let selectors = Array(capacity=generic.length() + scoped_matches.length())
  let has_allows = !allow_lines.is_empty()
  let has_overrides = !overridden.is_empty()
  let mut i = 0
  for item in generic {
    if (has_allows && allow_lines.contains(item.selector)) ||
      (has_overrides && overridden.contains(item.selector)) {
      continue
    }
    while i < scoped_matches.length() && scoped_matches[i].line < item.line {
      selectors.push(scoped_matches[i])
      i += 1
    }
    selectors.push(item)
  }
  while i < scoped_matches.length() {
    selectors.push(scoped_matches[i])
    i += 1
  }
  { policy, selectors, suppressed_by_policy: false, }
}

///|
fn selector_difference(
  left : Array[CosmeticMatch],
  right : Array[CosmeticMatch],
) -> Array[CosmeticMatch] {
  let keys = @hashset.HashSet::from_iter(right.iter().map(r => r.selector))
  left.filter(r => !keys.contains(r.selector))
}

///|
/// Compare selector membership in caller page order. Line moves and
/// policy changes with no visible selector change produce no entry.
pub fn compare_cosmetics(
  old : Engine,
  new : Engine,
  pages : Array[Page],
) -> Array[CosmeticChange] {
  let changes = []
  for page in pages {
    let before = cosmetics(old, page).selectors
    let after = cosmetics(new, page).selectors
    let added = selector_difference(after, before)
    let removed = selector_difference(before, after)
    if !added.is_empty() || !removed.is_empty() {
      changes.push({ page_url: page.url, added, removed, })
    }
  }
  changes
}

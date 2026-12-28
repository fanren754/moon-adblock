///|
/// Mutually exclusive line counts. skipped_exceptions is a subset of
/// unsupported + invalid, never an extra line category. A final newline
/// terminates the preceding line and does not manufacture an empty line.
#derive(Eq, @debug.Debug)
pub struct ListStats {
  lines : Int32
  blank : Int32
  comments : Int32
  headers : Int32
  blocking : Int32
  allowing : Int32
  duplicates : Int32
  unsupported : Int32
  invalid : Int32
  skipped_exceptions : Int32
}

///|
pub impl Show for ListStats with fn to_string(self) {
  @debug.to_string(self)
}

///|
/// A partial engine is useful for inspection. Check complete and review
/// all skipped exceptions before choosing whether to activate it.
pub struct ListReport {
  engine : Engine
  stats : ListStats
  diagnostics : Array[Diagnostic]
  complete : Bool
}

///|
/// Explicit subscription import. Unsupported and invalid lines are skipped
/// whole, with fatal diagnostics. Use compile for all-or-nothing behavior.
pub fn compile_list(text : String) -> ListReport {
  let (rules, diagnostics, stats) = read_list(text, true)
  {
    engine: build_engine(rules),
    diagnostics,
    stats,
    complete: stats.unsupported == 0 && stats.invalid == 0,
  }
}

///|
fn list_header(text : StringView) -> Bool {
  if text == "[Adblock Plus]" {
    return true
  }
  guard text.strip_prefix("[Adblock Plus ") is Some(rest) &&
    rest.strip_suffix("]") is Some(version) else {
    return false
  }
  for part in version.split(".") {
    if part.is_empty() || !part.iter().all(c => c.is_ascii_digit()) {
      return false
    }
  }
  true
}

///|
fn is_unsupported(code : DiagnosticCode) -> Bool {
  match code {
    UnsupportedRule
    | UnsupportedOption
    | UnsupportedRegex
    | RegexTooComplex
    | UnsupportedAction
    | UnsupportedCosmetic
    | ConditionalRule => true
    _ => false
  }
}

///|
fn read_list(
  text : String,
  importing : Bool,
) -> (Array[Rule], Array[Diagnostic], ListStats) {
  let rules = []
  let diagnostics : Array[Diagnostic] = []
  let seen : Map[String, Bool] = Map([])
  let mut offset = 0
  let mut line = 0
  let mut blank = 0
  let mut comments = 0
  let mut headers = 0
  let mut allowing = 0
  let mut duplicates = 0
  let mut unsupported = 0
  let mut invalid = 0
  let mut skipped_exceptions = 0
  let mut depth = 0
  for raw in text.split("\n") {
    if offset == text.length() {
      break
    }
    line += 1
    let has_lf = offset + raw.length() < text.length()
    offset += raw.length() + 1
    let end = if has_lf && raw.has_suffix("\r") {
      raw.length() - 1
    } else {
      raw.length()
    }
    let start = if line == 1 && raw.has_prefix("\u{feff}") { 1 } else { 0 }
    let body = raw[start:end]
    let trimmed = body.trim(chars=" \t")
    let column = start +
      1 +
      body.length() -
      body.trim_start(chars=" \t").length()
    let directive = trimmed.has_prefix("!#")
    // Never expose either side of an unevaluated conditional. Track nested
    // groups even when an individual directive is itself over the limit.
    if importing && directive {
      if trimmed.has_prefix("!#if") {
        depth += 1
      } else if trimmed == "!#endif" && depth > 0 {
        depth -= 1
      }
    }
    let result : Result[Rule, Diagnostic] = if body.length() > 65536 {
      Err(fatal(LineTooLong, line, start + 65537))
    } else if body.find("\r") is Some(pos) {
      Err(fatal(InvalidLine, line, start + pos + 1))
    } else if trimmed.is_empty() {
      blank += 1
      continue
    } else if directive {
      Err(fatal(UnsupportedRule, line, column))
    } else if trimmed.has_prefix("!") {
      comments += 1
      continue
    } else if depth > 0 {
      Err(fatal(ConditionalRule, line, column))
    } else if importing && line == 1 && list_header(trimmed) {
      headers += 1
      continue
    } else {
      let key = trimmed.to_owned()
      if seen.contains(key) {
        duplicates += 1
        diagnostics.push({
          severity: Warning,
          code: DuplicateRule,
          line,
          column,
        })
        continue
      }
      match parse_rule(trimmed, line, column, importing) {
        Ok((rule, warning)) => {
          if warning is Some(w) {
            diagnostics.push(w)
          }
          seen[key] = true
          Ok(rule)
        }
        Err(d) => Err(d)
      }
    }
    match result {
      Ok(rule) => {
        if rule.exception {
          allowing += 1
        }
        rules.push(rule)
      }
      Err(d) => {
        diagnostics.push(d)
        if is_unsupported(d.code) {
          unsupported += 1
        } else {
          invalid += 1
        }
        if trimmed.has_prefix("@@") || cosmetic_exception(trimmed) {
          skipped_exceptions += 1
        }
      }
    }
  }
  (
    rules,
    diagnostics,
    {
      lines: line,
      blank,
      comments,
      headers,
      blocking: rules.length() - allowing,
      allowing,
      duplicates,
      unsupported,
      invalid,
      skipped_exceptions,
    },
  )
}

///|
fn cosmetic_exception(text : StringView) -> Bool {
  guard text.split_once("#@") is Some((scope, selector)) else { return false }
  !scope.contains_any(chars="/|!@#") &&
  (
    selector.has_prefix("#") ||
    selector.has_prefix("?#") ||
    selector.has_prefix("$#") ||
    selector.has_prefix("%#")
  )
}

///|
fn cosmetic_rule(text : StringView) -> Bool {
  guard text.split_once("#") is Some((scope, rest)) else { return false }
  !scope.contains_any(chars="/|!@") &&
  (
    rest.has_prefix("#") ||
    rest.has_prefix("?#") ||
    rest.has_prefix("$#") ||
    rest.has_prefix("%#") ||
    cosmetic_exception(text)
  )
}

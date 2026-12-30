///|
/// Inspect without creating an engine. Reports at most one error per line.
pub fn inspect(text : String) -> Array[Diagnostic] {
  read_list(text, false).diagnostics
}

///|
fn fatal(code : DiagnosticCode, line : Int32, column : Int32) -> Diagnostic {
  { severity: Fatal, code, line, column, }
}

///|
priv enum ParsedRule {
  Network(Rule)
  Cosmetic(CosmeticRule)
}

///|
/// Parse sources and cosmetic scopes identically, including the original
/// column of a redefinition. Specificity is computed after replacements.
fn parse_domains(
  text : StringView,
  delimiter : StringView,
  line : Int32,
  column : Int32,
  importing : Bool,
) -> Result[(Array[Domain], Diagnostic?), Diagnostic] {
  let domains = []
  let seen : Map[String, Int32] = Map([])
  let mut warning = None
  let mut pos = column
  for item in text.split(delimiter) {
    let excluded = item.has_prefix("~")
    let domain = if excluded { item[1:] } else { item }
    if domain.contains("*") {
      return Err(fatal(UnsupportedDomain, line, pos))
    }
    // A scope may name a single DNS suffix even though URLs must have
    // multi-label hosts. Numeric suffixes still require a complete IPv4.
    if !valid_host(domain, allow_single=true) {
      return Err(fatal(InvalidDomain, line, pos))
    }
    let name = if is_ascii_lowercase(domain) {
      domain.to_owned()
    } else {
      domain.to_lower().to_owned()
    }
    if seen.get(name) is Some(i) {
      if !importing {
        return Err(fatal(ConflictingOption, line, pos))
      }
      warning = Some({
        severity: Warning,
        code: DomainRedefined,
        line,
        column: pos,
      })
      domains[i] = { name, excluded, }
    } else {
      seen[name] = domains.length()
      domains.push({ name, excluded, })
    }
    pos += item.length() + delimiter.length()
  }
  Ok((domains, warning))
}

///|
fn parse_rule(
  text : StringView,
  line : Int32,
  column : Int32,
  importing : Bool,
) -> Result[(ParsedRule, Diagnostic?), Diagnostic] {
  if cosmetic_parts(text) is Some(parts) {
    return parse_cosmetic(parts, line, column, importing)
  }
  if text.has_prefix("[Adblock") {
    return Err(fatal(UnsupportedRule, line, column))
  }
  let mut warning : Diagnostic? = None
  let exception = text.has_prefix("@@")
  let pattern = if exception { text[2:] } else { text }
  let col = if exception { column + 2 } else { column }
  let (target, options) = split_pattern(pattern)
  if options is Some(raw) && raw.contains("$") {
    return Err(fatal(UnsupportedRule, line, col + target.length()))
  }
  let mut sensitive = false
  let mut mask = DEFAULT_RESOURCE_MASK
  let mut positive = 0U
  let mut negative = 0U
  let mut last_type = 0
  let mut domains : Array[Domain] = []
  let mut party : Party? = None
  if options is Some(tokens) {
    let mut pos = col + target.length() + 1
    for token in tokens.split(",") {
      if token.has_prefix("redirect=") ||
        token.has_prefix("redirect-rule=") ||
        token.has_prefix("csp=") ||
        token.has_prefix("rewrite=") ||
        token.has_prefix("removeparam=") ||
        token == "removeparam" {
        return Err(fatal(UnsupportedAction, line, pos))
      }
      match token {
        "match-case" => {
          if sensitive {
            return Err(fatal(ConflictingOption, line, pos))
          }
          sensitive = true
        }
        "third-party" | "~third-party" => {
          if party is Some(_) {
            return Err(fatal(ConflictingOption, line, pos))
          }
          party = if token == "third-party" {
            Some(ThirdParty)
          } else {
            Some(FirstParty)
          }
        }
        _ if token.has_prefix("domain=") => {
          if !domains.is_empty() {
            return Err(fatal(ConflictingOption, line, pos))
          }
          match parse_domains(token[7:], "|", line, pos + 7, importing) {
            Err(d) => return Err(d)
            Ok((items, w)) => {
              domains = items
              warning = w
            }
          }
        }
        _ => {
          let negated = token.has_prefix("~")
          let name = if negated { token[1:] } else { token }
          guard option_bit(name) is Some(bit) else {
            return Err(fatal(UnsupportedOption, line, pos))
          }
          let seen = if negated { negative } else { positive }
          if !importing && (seen & bit) != 0U {
            return Err(fatal(ConflictingOption, line, pos))
          }
          // Only the first type option chooses the initial mask. A zero
          // reached midway through the list is still an initialized mask.
          if negated {
            negative = negative | bit
            mask = mask & bit.lnot()
          } else {
            positive = positive | bit
            mask = if last_type == 0 { bit } else { mask | bit }
          }
          last_type = pos
        }
      }
      pos += token.length() + 1
    }
  }
  if !importing && mask == 0U {
    return Err(fatal(ConflictingOption, line, last_type))
  }
  // ABP permits a domain-scoped option list with no URL constraint.
  let raw = if target.is_empty() && !domains.is_empty() {
    "*"[:]
  } else {
    target
  }
  let (compiled, host, prefix) = match
    compile_pattern(raw, sensitive, line, col, importing) {
    Ok(value) => value
    Err(d) => return Err(d)
  }
  Ok(
    (
      Network({
        line,
        exception,
        pattern: compiled,
        host,
        prefix,
        mask,
        party,
        domains,
        is_specific: domains.any(d => !d.excluded),
      }),
      warning,
    ),
  )
}

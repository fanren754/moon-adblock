///|
/// Inspect without creating an engine. Reports at most one error per line.
pub fn inspect(text : String) -> Array[Diagnostic] {
  let (_, diagnostics) = parse_list(text)
  diagnostics
}

///|
fn fatal(code : DiagnosticCode, line : Int32, column : Int32) -> Diagnostic {
  { severity: Fatal, code, line, column, }
}

///|
fn parse_list(text : String) -> (Array[Rule], Array[Diagnostic]) {
  let (rules, diagnostics, _) = read_list(text, false)
  (rules, diagnostics)
}

///|
fn parse_rule(
  text : StringView,
  line : Int32,
  column : Int32,
  importing : Bool,
) -> Result[(Rule, Diagnostic?), Diagnostic] {
  if cosmetic_rule(text) {
    return Err(fatal(UnsupportedCosmetic, line, column))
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
  let resources : Array[ResourceType] = []
  let domains : Array[Domain] = []
  let mut party : Party? = None
  if options is Some(tokens) {
    let mut pos = col + target.length() + 1
    for token in tokens.split(",") {
      let option = token.to_owned()
      if token.has_prefix("redirect=") ||
        token.has_prefix("redirect-rule=") ||
        token.has_prefix("csp=") ||
        token.has_prefix("rewrite=") ||
        token.has_prefix("removeparam=") ||
        option == "removeparam" {
        return Err(fatal(UnsupportedAction, line, pos))
      }
      match option {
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
          party = if option == "third-party" {
            Some(ThirdParty)
          } else {
            Some(FirstParty)
          }
        }
        _ if token.has_prefix("domain=") => {
          if !domains.is_empty() {
            return Err(fatal(ConflictingOption, line, pos))
          }
          let mut item_col = pos + 7
          let seen : Map[String, Int32] = Map([])
          for item in token[7:].split("|") {
            let excluded = item.has_prefix("~")
            let domain = if excluded { item[1:] } else { item }
            if !valid_host(domain.to_owned()) {
              return Err(fatal(InvalidDomain, line, item_col))
            }
            let name = domain.to_owned().to_lower()
            if seen.get(name) is Some(i) {
              if !importing {
                return Err(fatal(ConflictingOption, line, item_col))
              }
              warning = Some({
                severity: Warning,
                code: DomainRedefined,
                line,
                column: item_col,
              })
              domains[i] = { name, excluded, }
            } else {
              seen[name] = domains.length()
              domains.push({ name, excluded, })
            }
            item_col += item.length() + 1
          }
        }
        _ => {
          let kind : ResourceType = match option {
            "script" => Script
            "image" => Image
            "stylesheet" => Stylesheet
            "xmlhttprequest" => XmlHttpRequest
            "subdocument" => Subdocument
            _ => return Err(fatal(UnsupportedOption, line, pos))
          }
          if resources.contains(kind) {
            return Err(fatal(ConflictingOption, line, pos))
          }
          resources.push(kind)
        }
      }
      pos += token.length() + 1
    }
  }
  let (compiled, host, prefix) = match
    compile_pattern(target, sensitive, line, col) {
    Ok(value) => value
    Err(d) => return Err(d)
  }
  Ok(
    (
      {
        line,
        exception,
        pattern: compiled,
        host,
        prefix,
        resources,
        party,
        domains,
      },
      warning,
    ),
  )
}

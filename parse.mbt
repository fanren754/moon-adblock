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
  let rules = []
  let diagnostics : Array[Diagnostic] = []
  let seen : Map[String, Bool] = Map([])
  let mut offset = 0
  let mut line = 0
  for raw in text.split("\n") {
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
    if body.length() > 4096 {
      diagnostics.push(fatal(LineTooLong, line, start + 4097))
      continue
    }
    // A bare CR must not hide the next rule inside a comment.
    if body.find("\r") is Some(pos) {
      diagnostics.push(fatal(UnsupportedRule, line, start + pos + 1))
      continue
    }
    let trimmed = body.trim(chars=" \t")
    if trimmed.is_empty() {
      continue
    }
    let column = start +
      1 +
      body.length() -
      body.trim_start(chars=" \t").length()
    // Ignoring a conditional directive would activate both branches.
    // Reserve the whole directive prefix, including unknown extensions.
    if trimmed.has_prefix("!") {
      if trimmed.has_prefix("!#") {
        diagnostics.push(fatal(UnsupportedRule, line, column))
      }
      continue
    }
    let key = trimmed.to_owned()
    if seen.contains(key) {
      diagnostics.push({ severity: Warning, code: DuplicateRule, line, column, })
      continue
    }
    match parse_rule(trimmed, line, column) {
      Ok(rule) => {
        rules.push(rule)
        seen[key] = true
      }
      Err(d) => diagnostics.push(d)
    }
  }
  (rules, diagnostics)
}

///|
fn parse_rule(
  text : StringView,
  line : Int32,
  column : Int32,
) -> Result[Rule, Diagnostic] {
  let exception = text.has_prefix("@@")
  let pattern = if exception { text[2:] } else { text }
  guard pattern.strip_prefix("||") is Some(rest) else {
    return Err(fatal(UnsupportedRule, line, column))
  }
  let target_col = column + text.length() - rest.length()
  let (target, options) = match rest.split_once("$") {
    Some((t, opts)) => (t, Some(opts))
    None => (rest, None)
  }
  if options is Some(raw) && raw.contains("$") {
    return Err(fatal(UnsupportedRule, line, target_col + target.length()))
  }
  let (name, prefix) = match target.split_once("/") {
    Some((host, path)) => (host, "/" + path.to_owned())
    None => {
      guard target.strip_suffix("^") is Some(host) else {
        return Err(fatal(UnsupportedRule, line, target_col))
      }
      (host, "")
    }
  }
  if name.find_by(c => c == '^' || c == '*' || c == '|') is Some(pos) {
    return Err(fatal(UnsupportedRule, line, target_col + pos))
  }
  let host = name.to_owned()
  if !valid_host(host) {
    return Err(fatal(InvalidTarget, line, target_col))
  }
  if !prefix.is_empty() &&
    (!valid_path(prefix) || prefix.contains_any(chars="*^|")) {
    return Err(fatal(UnsupportedRule, line, target_col + name.length()))
  }
  let resources : Array[ResourceType] = []
  let domains : Array[Domain] = []
  let mut party : Party? = None
  if options is Some(tokens) {
    let mut pos = target_col + target.length() + 1
    for token in tokens.split(",") {
      let option = token.to_owned()
      match option {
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
          let seen : Map[String, Bool] = Map([])
          for item in token[7:].split("|") {
            let excluded = item.has_prefix("~")
            let domain = if excluded { item[1:] } else { item }
            if !valid_host(domain.to_owned()) {
              return Err(fatal(InvalidDomain, line, item_col))
            }
            let name = domain.to_owned().to_lower()
            if seen.contains(name) {
              return Err(fatal(ConflictingOption, line, item_col))
            }
            seen[name] = true
            domains.push({ name, excluded, })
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
  Ok({
    line,
    exception,
    host: host.to_lower(),
    prefix: prefix.to_lower(),
    resources,
    party,
    domains,
  })
}

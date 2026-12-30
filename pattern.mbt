///|
priv enum Anchor {
  Anywhere
  Start
  Host
}

///|
priv enum NetworkPattern {
  Plain(Anchor, String, Bool, Bool)
  Regex(String, Bool, @rx.Regexp)
}

///|
fn is_option_name(name : StringView) -> Bool {
  !name.is_empty() &&
  name
  .iter()
  .all(c => {
    c.is_ascii_alphabetic() ||
    c.is_ascii_digit() ||
    c == '-' ||
    c == '_' ||
    c == '~'
  })
}

///|
fn is_action_option(token : StringView) -> Bool {
  token.has_prefix("redirect=") ||
  token.has_prefix("redirect-rule=") ||
  token.has_prefix("csp=") ||
  token.has_prefix("rewrite=") ||
  token.has_prefix("removeparam=")
}

///|
/// A rule framed by slashes can still carry trailing `$options` whose value
/// ends in `/` (such as `$removeparam=/foo/` or `$csp=.../`). Split when all
/// preceding tokens are option-shaped and the tail is a value or action option.
fn has_trailing_value_option(options : StringView) -> Bool {
  let mut last = options
  let mut has_prev = false
  for part in options.split(",") {
    if has_prev {
      let name = match last.split_once("=") {
        Some((n, _)) => n
        None => last
      }
      if !is_option_name(name) {
        return false
      }
    }
    if is_action_option(part) {
      return true
    }
    last = part
    has_prev = true
  }
  match last.split_once("=") {
    Some((name, _)) => is_option_name(name)
    None => false
  }
}

///|
/// A dollar inside a regex body can be an end assertion. Only a dollar
/// introducing real options splits a slash-framed rule.
fn split_pattern(text : StringView) -> (StringView, StringView?) {
  if text.has_prefix("/") && text.length() > 1 {
    if text.has_suffix("/") {
      for i = text.length() - 1; i > 0; i = i - 1 {
        if text[i] == '$' && has_trailing_value_option(text[i + 1:]) {
          return (text[:i], Some(text[i + 1:]))
        }
      }
      return (text, None)
    }
    if text.rev_find("/$") is Some(i) && i > 0 && !text[i + 2:].has_prefix("/") {
      return (text[:i + 1], Some(text[i + 2:]))
    }
  }
  match text.split_once("$") {
    Some((pattern, options)) => (pattern, Some(options))
    None => (text, None)
  }
}

///|
/// Host and prefix are conservative hints only. The complete pattern still
/// checks the original URL including any explicit port or trailing anchor.
fn compile_pattern(
  raw : StringView,
  sensitive : Bool,
  line : Int32,
  column : Int32,
  importing : Bool,
) -> Result[(NetworkPattern, String, String), Diagnostic] {
  if raw.length() > 1 && raw.has_prefix("/") && raw.has_suffix("/") {
    return match
      compile_regex(raw[1:raw.length() - 1], sensitive, line, column + 1) {
      Ok(re) => Ok((re, "", ""))
      Err(d) => Err(d)
    }
  }
  let (anchor, offset) : (Anchor, Int32) = if raw.has_prefix("||") {
    (Host, 2)
  } else if raw.has_prefix("|") {
    (Start, 1)
  } else {
    (Anywhere, 0)
  }
  let has_pipe = raw.length() > offset && raw.has_suffix("|")
  let end = if has_pipe { raw.length() - 1 } else { raw.length() }
  let body = raw[offset:end]
  // ABP drops a redundant end anchor immediately following a separator placeholder.
  let right = has_pipe && !body.has_suffix("^")
  if body.is_empty() {
    return Err(fatal(UnsupportedRule, line, column))
  }
  if invalid_plain_unit(body, importing) is Some(pos) {
    return Err(fatal(UnsupportedRule, line, column + offset + pos))
  }
  let text = if sensitive {
    body.to_owned()
  } else {
    body.to_lower().to_owned()
  }
  let pattern : NetworkPattern = Plain(anchor, text, right, sensitive)
  let (host, prefix) = index_hints(anchor, text[:])
  Ok((pattern, host, prefix))
}

///|
/// Imported filters may use literal pipes between URL characters.
fn invalid_plain_unit(body : StringView, importing : Bool) -> Int32? {
  let literal_pipes = importing &&
    !body.has_prefix("|") &&
    !body.has_suffix("|")
  body.find_by(c => {
    !c.is_ascii_graphic() ||
    (c == '|' && !literal_pipes) ||
    c == '#' ||
    c == '\\' ||
    c == '$'
  })
}

///|
fn ascii_lower(u : UInt16) -> UInt16 {
  if u >= 'A' && u <= 'Z' {
    u + 32
  } else {
    u
  }
}

///|
fn is_ascii_lowercase(s : StringView) -> Bool {
  for i in 0..<s.length() {
    if s[i] >= 'A' && s[i] <= 'Z' {
      return false
    }
  }
  true
}

///|
/// Fold only the input. A stored key must already be canonical.
fn has_lower_prefix(text : StringView, key : String) -> Bool {
  guard text.length() >= key.length() else { return false }
  for i in 0..<key.length() {
    if ascii_lower(text[i]) != key[i] {
      return false
    }
  }
  true
}

///|
fn matches_lower(text : StringView, key : String) -> Bool {
  text.length() == key.length() && has_lower_prefix(text, key)
}

///|
/// A host anchor can match a partial IPv4 address or a wildcard label.
/// Only a complete, delimited host can safely restrict candidate lookup.
fn hint_host_length(anchor : Anchor, body : StringView) -> Int32 {
  guard anchor is Host else { return 0 }
  for i in 0..<body.length() {
    match body[i] {
      '*' => return 0
      '^' | '/' | ':' => return if valid_host(body[:i]) { i } else { 0 }
      _ => ()
    }
  }
  0
}

///|
fn hint_prefix(suffix : StringView) -> StringView {
  guard suffix.has_prefix("/") else { return "" }
  for i in 1..<suffix.length() {
    if suffix[i] == '^' || suffix[i] == '*' {
      return suffix[:i]
    }
  }
  suffix
}

///|
fn index_hints(anchor : Anchor, body : StringView) -> (String, String) {
  let n = hint_host_length(anchor, body)
  guard n > 0 else { return ("", "") }
  (body[:n].to_lower().to_owned(), hint_prefix(body[n:]).to_lower().to_owned())
}

///|
/// Verify both hints against the same slices used by the compiler, without
/// copying either slice. A forged empty hint must also fail for indexed rules.
fn matches_index_hints(
  anchor : Anchor,
  body : String,
  host : String,
  prefix : String,
) -> Bool {
  let n = hint_host_length(anchor, body)
  guard n > 0 else { return host.is_empty() && prefix.is_empty() }
  matches_lower(body[:n], host) && matches_lower(hint_prefix(body[n:]), prefix)
}

///|
/// ABP separators are ASCII punctuation except percent, underscore, dot
/// and hyphen. End-of-input is handled separately as a zero-width match.
fn is_separator(unit : UInt16) -> Bool {
  let c = unit.to_int()
  c < 128 &&
  !((c >= 48 && c <= 57) ||
  (c >= 65 && c <= 90) ||
  (c >= 97 && c <= 122) ||
  c == 37 ||
  c == 95 ||
  c == 46 ||
  c == 45)
}

///|
/// Iterative wildcard matching. Only the most recent star needs a retry
/// position. An unanchored start acts as an implicit leading star.
fn glob(
  pattern : String,
  text : String,
  start : Int32,
  search : Bool,
  right : Bool,
) -> Bool {
  let n = text.length()
  let mut i = start
  let mut j = 0
  let mut retry = if search { 0 } else { -1 }
  let mut next = start
  while true {
    if j == pattern.length() {
      if !right || i == n {
        return true
      }
    } else if pattern[j] == 0x2a {
      j += 1
      retry = j
      next = i
      continue
    } else if pattern[j] == 0x5e {
      if i == n || is_separator(text[i]) {
        if i < n {
          i += 1
        }
        j += 1
        continue
      }
    } else if i < n && pattern[j] == text[i] {
      i += 1
      j += 1
      continue
    }
    if retry < 0 || next == n {
      break
    }
    next += 1
    i = next
    j = retry
  }
  false
}

///|
fn pattern_matches(
  pattern : NetworkPattern,
  original : String,
  folded : String,
  host_start : Int32,
  host_length : Int32,
) -> Bool {
  match pattern {
    Regex(_, _, re) => regex_matches(re, original)
    Plain(anchor, body, right, sensitive) => {
      let url = if sensitive { original } else { folded }
      match anchor {
        Start => glob(body, url, 0, false, right)
        Anywhere =>
          if !body.contains_any(chars="*^") {
            if right {
              url.has_suffix(body)
            } else {
              url.contains(body)
            }
          } else {
            glob(body, url, 0, true, right)
          }
        Host => {
          let end = host_start + host_length
          for i in host_start..<end {
            if (i == host_start || url[i - 1] == 0x2e) &&
              glob(body, url, i, false, right) {
              return true
            }
          }
          false
        }
      }
    }
  }
}

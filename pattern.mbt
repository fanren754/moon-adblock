///|
priv enum Anchor {
  Anywhere
  Start
  Host
}

///|
priv enum NetworkPattern {
  Plain(Anchor, String, Bool, Bool)
  Regex(@rx.Regexp)
}

///|
/// A dollar inside a regex body can be an end assertion. Only the closing
/// slash followed by a dollar introduces options on these rules.
fn split_pattern(text : StringView) -> (StringView, StringView?) {
  if text.has_prefix("/") && text.length() > 1 {
    if text.rev_find("/$") is Some(i) && i > 0 && !text[i + 2:].has_prefix("/") {
      return (text[:i + 1], Some(text[i + 2:]))
    }
    if text.has_suffix("/") {
      return (text, None)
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
  let right = raw.length() > offset && raw.has_suffix("|")
  let end = if right { raw.length() - 1 } else { raw.length() }
  let body = raw[offset:end]
  if body.is_empty() {
    return Err(fatal(UnsupportedRule, line, column))
  }
  if body.find_by(c => {
      !c.is_ascii_graphic() || c == '|' || c == '#' || c == '\\'
    })
    is Some(pos) {
    return Err(fatal(UnsupportedRule, line, column + offset + pos))
  }
  let text = if sensitive {
    body.to_owned()
  } else {
    body.to_lower().to_owned()
  }
  let pattern : NetworkPattern = Plain(anchor, text, right, sensitive)
  if anchor is Host {
    let n = body
      .find_by(c => c == '^' || c == '/' || c == ':' || c == '*')
      .unwrap_or(body.length())
    let suffix = body[n:]
    if !suffix.is_empty() && !suffix.has_prefix("*") {
      let key = body[:n].to_lower().to_owned()
      if key.is_empty() || (key.contains(".") && !valid_host(key)) {
        return Err(fatal(InvalidTarget, line, column + offset))
      }
      // Only a literal host followed by a boundary can use exact DNS keys.
      if valid_host(key) {
        let prefix = if suffix.has_prefix("/") {
          let k = suffix
            .find_by(c => c == '^' || c == '*')
            .unwrap_or(suffix.length())
          suffix[:k].to_lower().to_owned()
        } else {
          ""
        }
        return Ok((pattern, key, prefix))
      }
    }
  }
  Ok((pattern, "", ""))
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
fn pattern_matches(pattern : NetworkPattern, req : Request) -> Bool {
  match pattern {
    Regex(re) => regex_matches(re, req.url)
    Plain(anchor, body, right, sensitive) => {
      let url = if sensitive { req.url } else { req.folded_url }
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
          let end = req.host_start + req.host.length()
          for i in req.host_start..<end {
            if (i == req.host_start || url[i - 1] == 0x2e) &&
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

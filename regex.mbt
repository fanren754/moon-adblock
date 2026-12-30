///|
/// Restrict the VM to a bounded regular subset. Budget the expanded tree,
/// including repetitions of whole groups, before calling the compiler.
fn regex_check(
  p : StringView,
  line : Int32,
  col : Int32,
  budget : Ref[Int32]?,
) -> Diagnostic? {
  let n = p.length()
  if n == 0 {
    return Some(fatal(InvalidRegex, line, col))
  }
  if n > 2048 {
    return Some(fatal(RegexTooComplex, line, col + 2048))
  }
  if p.find_by(c => !c.is_ascii_graphic() && c != ' ') is Some(pos) {
    return Some(fatal(UnsupportedRegex, line, col + pos))
  }
  let frames : Array[Int32] = []
  let mut cost = 0
  let mut last = 0
  let mut captures = 0
  let mut alternations = 0
  let mut i = 0
  while i < n {
    let at = i
    let c = p[i].to_char().unwrap()
    i += 1
    match c {
      '(' => {
        if p[i:].has_prefix("?:") {
          i += 2
        } else if p[i:].has_prefix("?") {
          return Some(fatal(UnsupportedRegex, line, col + at))
        } else {
          captures += 1
        }
        if frames.length() >= 24 || captures > 32 {
          return Some(fatal(RegexTooComplex, line, col + at))
        }
        frames.push(cost)
        last = 0
        cost += 1
      }
      ')' => {
        guard frames.pop() is Some(start) else {
          return Some(fatal(InvalidRegex, line, col + at))
        }
        cost += 1
        last = cost - start
      }
      '[' => {
        let mut closed = false
        while i < n {
          let next = p[i].to_char().unwrap()
          i += 1
          if next == ']' {
            closed = true
            break
          }
          if next == '\\' {
            if i >= n {
              return Some(fatal(InvalidRegex, line, col + at))
            }
            if forbidden_escape(p[i].to_char().unwrap()) {
              return Some(fatal(UnsupportedRegex, line, col + i - 1))
            }
            i += 1
          }
        }
        if !closed {
          return Some(fatal(InvalidRegex, line, col + at))
        }
        last = 1
        cost += 1
      }
      '\\' => {
        if i >= n {
          return Some(fatal(InvalidRegex, line, col + at))
        }
        let escaped = p[i].to_char().unwrap()
        if forbidden_escape(escaped) {
          return Some(fatal(UnsupportedRegex, line, col + at))
        }
        i += 1
        last = if escaped == 'b' || escaped == 'B' { 0 } else { 1 }
        cost += 1
      }
      '{' | '*' | '+' | '?' => {
        if last == 0 {
          return Some(fatal(InvalidRegex, line, col + at))
        }
        let mut copies = 1
        if c == '{' {
          let mut low = 0
          let mut high = 0
          let mut comma = false
          let mut digits = 0
          while i < n && !p[i:].has_prefix("}") {
            let ch = p[i].to_char().unwrap()
            if ch == ',' && !comma && digits > 0 {
              low = high
              high = 0
              comma = true
              digits = 0
            } else if ch.is_ascii_digit() {
              high = high * 10 + (ch.to_int() - 48)
              digits += 1
              if high > 512 || digits > 6 {
                return Some(fatal(RegexTooComplex, line, col + at))
              }
            } else {
              return Some(fatal(InvalidRegex, line, col + at))
            }
            i += 1
          }
          if i >= n || (!comma && digits == 0) || (digits > 0 && high < low) {
            return Some(fatal(InvalidRegex, line, col + at))
          }
          i += 1
          copies = if digits == 0 { low + 1 } else { high }
        }
        // No discount for {0}. The parser still has to build its operand.
        if copies > 1 {
          cost += (copies - 1) * last
        }
        cost += 1
        if p[i:].has_prefix("?") {
          i += 1
        }
        last = 0
      }
      '^' | '$' | '|' => {
        // The VM compiler recursively descends a left-associated tree
        // even for flat alternatives. Parenthesis depth alone cannot bound it.
        if c == '|' {
          alternations += 1
          if alternations > 128 {
            return Some(fatal(RegexTooComplex, line, col + at))
          }
        }
        cost += 1
        last = 0
      }
      _ => {
        cost += 1
        last = 1
      }
    }
    if cost > 4096 {
      return Some(fatal(RegexTooComplex, line, col + at))
    }
  }
  if !frames.is_empty() {
    return Some(fatal(InvalidRegex, line, col))
  }
  if budget is Some(remaining) {
    remaining.val -= cost
    if remaining.val < 0 {
      return Some(fatal(RegexTooComplex, line, col))
    }
  }
  None
}

///|
/// Never enable the VM's backreference mode. Also exclude named references,
/// property escapes and dialect-specific escapes outside the tested subset.
fn forbidden_escape(c : Char) -> Bool {
  c.is_ascii_digit() ||
  (c.is_ascii_alphabetic() && !"dDsSwWbBfnrtv".contains_char(c))
}

///|
fn compile_regex(
  body : StringView,
  sensitive : Bool,
  line : Int32,
  column : Int32,
  budget? : Ref[Int32],
) -> Result[NetworkPattern, Diagnostic] {
  if regex_check(body, line, column, budget) is Some(d) {
    return Err(d)
  }
  let flags : StringView = if sensitive { "" } else { "i" }
  let re = @rx.compile(body, flags~) catch {
    _ => return Err(fatal(InvalidRegex, line, column))
  }
  Ok(Regex(body.to_owned(), sensitive, re))
}

///|
/// Regex predicates operate on URL text, including protocol and query.
fn regex_matches(re : @rx.Regexp, text : String) -> Bool {
  re.execute(text[:]).matched()
}

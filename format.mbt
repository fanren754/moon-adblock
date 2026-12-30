///|
/// Render only bounded views. The numeric location includes the first BOM
/// just as in read_list. In the excerpt it has zero width, and a tab is one
/// space so caret offsets stay in UTF-16 code units on every backend.
fn render_diagnostic(d : Diagnostic, raw : StringView?) -> String {
  let header = "\{d.line}:\{d.column}: \{d.severity}[\{d.code}]"
  guard raw is Some(line) else { return header + "\n  | <source unavailable>" }
  let bom = if d.line == 1 && line.has_prefix("\u{feff}") { 1 } else { 0 }
  let body = line[bom:]
  let n = body.length()
  let caret = (d.column - 1 - bom).clamp(min=0, max=n)
  // Reserve both ellipses. Move a cut inward if it would split a pair.
  let mut start = 0
  let mut end = n
  if n > 120 {
    start = (caret - 57).clamp(min=0, max=n - 114)
    end = start + 114
    if start > 0 && body[start] >= 0xdc00 && body[start] <= 0xdfff {
      start += 1
    }
    if end < n && body[end] >= 0xdc00 && body[end] <= 0xdfff {
      end -= 1
    }
  }
  let left = if start > 0 { "..." } else { "" }
  let right = if end < n { "..." } else { "" }
  let excerpt = StringBuilder()
  for c in body[start:end] {
    excerpt.write_char(if c.is_control() { ' ' } else { c })
  }
  let indent = " ".repeat(left.length() + caret - start)
  "\{header}\n  | \{left}\{excerpt.to_string()}\{right}\n  | \{indent}^"
}

///|
/// Scan the source once, retaining only the requested lines. Output follows
/// diagnostic order even if a caller reordered the array.
fn diagnostic_lines(
  source : String,
  diagnostics : Array[Diagnostic],
  count : Int32,
) -> Map[Int32, StringView] {
  let wanted : @hashset.HashSet[Int32] = @hashset.HashSet([])
  let mut last = 0
  for i in 0..<count {
    let number = diagnostics[i].line
    last = last.max(number)
    wanted.insert(number)
  }
  let lines = Map([])
  let mut number = 0
  let mut offset = 0
  for raw in source.split("\n") {
    if number >= last || offset == source.length() {
      break
    }
    number += 1
    offset += raw.length()
    if wanted.contains(number) {
      lines[number] = if offset < source.length() && raw.has_suffix("\r") {
        raw[:raw.length() - 1]
      } else {
        raw
      }
    }
    offset += 1
  }
  lines
}

///|
/// Format a diagnostic with a windowed source line and UTF-16 column caret.
pub fn format_diagnostic(source : String, diagnostic : Diagnostic) -> String {
  let lines = diagnostic_lines(source, [diagnostic], 1)
  render_diagnostic(diagnostic, lines.get(diagnostic.line))
}

///|
/// Format an import audit, including skipped exceptions and up to
/// max_diagnostics excerpts. Nonpositive limits show only the summary.
pub fn format_report(
  source : String,
  report : ListReport,
  max_diagnostics~ : Int32 = 20,
) -> String {
  let s = report.stats
  let rows = [
    "lines=\{s.lines} complete=\{report.complete}",
    "blank=\{s.blank} comments=\{s.comments} headers=\{s.headers}",
    "blocking=\{s.blocking} allowing=\{s.allowing} cosmetic_hiding=\{s.cosmetic_hiding} cosmetic_allowing=\{s.cosmetic_allowing}",
    "duplicates=\{s.duplicates} unsupported=\{s.unsupported} invalid=\{s.invalid}",
    "Subsets: regex_rules=\{s.regex_rules} skipped_exceptions=\{s.skipped_exceptions}",
  ]
  if s.skipped_exceptions > 0 {
    rows.push(
      "WARNING: Skipped exceptions may cause overblocking. Review before activation.",
    )
  }
  let total = report.diagnostics.length()
  let count = max_diagnostics.clamp(min=0, max=total)
  if count > 0 {
    let lines = diagnostic_lines(source, report.diagnostics, count)
    for i in 0..<count {
      let d = report.diagnostics[i]
      rows.push(render_diagnostic(d, lines.get(d.line)))
    }
  }
  if total > count {
    rows.push("Diagnostics omitted: \{total - count}")
  }
  rows.iter().join("\n")
}

///|
fn format_evidence(e : Evidence) -> String {
  let lines = []
  if e.block_line is Some(line) {
    lines.push("block L\{line}")
  }
  if e.allow_line is Some(line) {
    lines.push("allow L\{line}")
  }
  if lines.is_empty() {
    Show::to_string(e.decision)
  } else {
    Show::to_string(e.decision) + " (" + lines.iter().join(", ") + ")"
  }
}

///|
/// Format decision changes with the original and revised evidence lines.
pub fn format_changes(changes : Array[Change]) -> String {
  if changes.is_empty() {
    return "No decision changes."
  }
  changes
  .iter()
  .map(c => {
    "\{c.id}: \{format_evidence(c.before)} -> \{format_evidence(c.after)}"
  })
  .join("\n")
}

///|
/// Render page controls, active selectors and #@# exceptions with their
/// original lines. A standalone exception has only an allow line.
pub fn format_cosmetic_explanation(explanation : CosmeticExplanation) -> String {
  let rows = []
  let policy = explanation.policy
  if policy.document_allow_line is Some(line) {
    rows.push("Hiding disabled by $document L\{line}")
  }
  if policy.elemhide_allow_line is Some(line) {
    rows.push("Hiding disabled by $elemhide L\{line}")
  }
  if policy.generichide_allow_line is Some(line) {
    rows.push("Generic hiding disabled by $generichide L\{line}")
  }
  for item in explanation.active {
    rows.push("Active \{item.selector} (hide L\{item.line})")
  }
  for item in explanation.exempted {
    let evidence = match item.hide_line {
      Some(line) => "hide L\{line} -> allow L\{item.allow_line}"
      None => "allow L\{item.allow_line}"
    }
    rows.push("Exempted \{item.selector} (\{evidence})")
  }
  if rows.is_empty() {
    return "No cosmetic matches."
  }
  rows.iter().join("\n")
}

///|
/// Show removals with old line numbers and additions with new line numbers.
pub fn format_cosmetic_changes(changes : Array[CosmeticChange]) -> String {
  if changes.is_empty() {
    return "No cosmetic changes."
  }
  let rows = []
  for change in changes {
    rows.push(change.page_url)
    for item in change.removed {
      rows.push("  - L\{item.line} \{item.selector}")
    }
    for item in change.added {
      rows.push("  + L\{item.line} \{item.selector}")
    }
  }
  rows.iter().join("\n")
}

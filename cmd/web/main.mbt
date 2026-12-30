///|
/// Version of the engine compiled into the browser module.
#export_name("version")
pub fn version() -> String {
  "0.2.2"
}

///|
#derive(FromJson)
priv struct Input {
  old_rules : String
  new_rules : String
  url : String
  source_url : String
  resource : String
  party_mode : String
  psl_rules : String
  strict_mode : Bool
  iframe_url : String?
  iframe_party_mode : String?
}

///|
priv struct Frame {
  parent : @adblock.Page
  page : @adblock.Page
  party : @adblock.Party
}

///|
fn Input::frame(
  self : Input,
  suffixes : @adblock.SuffixTable,
) -> Result[Frame?, String] {
  let url = self.iframe_url
    .unwrap_or("")
    .trim_by(c => c.is_whitespace())
    .to_owned()
  if url.is_empty() {
    return Ok(None)
  }
  guard @adblock.page(url=self.source_url) is Ok(parent) else {
    return Err("InvalidSourceUrl")
  }
  guard @adblock.page(url~) is Ok(page) else { return Err("InvalidIframeUrl") }
  let party : @adblock.Party = match self.iframe_party_mode.unwrap_or("auto") {
    "auto" => {
      guard @adblock.derive_party(url~, source_url=self.source_url, suffixes)
        is Ok(party) else {
        return Err("InvalidIframeUrl")
      }
      party
    }
    "first" => FirstParty
    "third" => ThirdParty
    _ => return Err("Invalid iframe_party_mode")
  }
  Ok(Some({ parent, page, party, }))
}

///|
fn Frame::own_policy(self : Frame, engine : @adblock.Engine) -> Json {
  policy_json(
    @adblock.page_policy_with_context(
      engine,
      self.page,
      source=self.parent,
      party=self.party,
    ),
  )
}

///|
fn Input::request(
  self : Input,
  source_url : String,
  suffixes : @adblock.SuffixTable,
) -> Result[@adblock.Request, String] {
  let resource : @adblock.ResourceType = match self.resource.to_lower() {
    "script" => Script
    "image" => Image
    "stylesheet" => Stylesheet
    "object" => Object
    "xmlhttprequest" => XmlHttpRequest
    "subdocument" => Subdocument
    "font" => Font
    "media" => Media
    "websocket" => WebSocket
    "webrtc" => WebRtc
    "ping" => Ping
    "webbundle" => WebBundle
    "other" => Other
    "popup" => Popup
    "document" => Document
    _ => return Err("Invalid resource")
  }
  let url = self.url
  let id = "request"
  let req = match self.party_mode {
    "auto" =>
      @adblock.request_from_url_with_psl(
        id~,
        url~,
        source_url~,
        resource~,
        suffixes,
      )
    "first" | "third" =>
      @adblock.request_from_url(
        id~,
        url~,
        source_url~,
        resource~,
        party=if self.party_mode == "first" { FirstParty } else { ThirdParty },
      )
    _ => return Err("Invalid party_mode")
  }
  req.map_err(e => Show::to_string(e))
}

///|
fn stats_json(s : @adblock.ListStats) -> Json {
  {
    "lines": Json(s.lines),
    "blank": Json(s.blank),
    "comments": Json(s.comments),
    "headers": Json(s.headers),
    "blocking": Json(s.blocking),
    "allowing": Json(s.allowing),
    "cosmetic_hiding": Json(s.cosmetic_hiding),
    "cosmetic_allowing": Json(s.cosmetic_allowing),
    "duplicates": Json(s.duplicates),
    "unsupported": Json(s.unsupported),
    "invalid": Json(s.invalid),
    "skipped_exceptions": Json(s.skipped_exceptions),
    "regex_rules": Json(s.regex_rules),
  }
}

///|
fn diagnostic_json(d : @adblock.Diagnostic) -> Json {
  {
    "severity": Json(Show::to_string(d.severity)),
    "code": Json(Show::to_string(d.code)),
    "line": Json(d.line),
    "column": Json(d.column),
  }
}

///|
/// ListStats always describes the subscription audit. Strict compilation may
/// reject additional lines (e.g. a header). Never replay a rejected list.
fn compile_revision(source : String, strict : Bool) -> (@adblock.Engine?, Json) {
  let audit = @adblock.compile_list(source)
  let mut diagnostics = audit.diagnostics
  let mut report = @adblock.format_report(source, audit)
  let engine = if strict {
    match @adblock.compile(source) {
      Ok(engine) => Some(engine)
      Err(errors) => {
        diagnostics = errors
        if errors != audit.diagnostics {
          let excerpts = errors
            .iter()
            .take(20)
            .map(d => @adblock.format_diagnostic(source, d))
            .join("\n")
          report = "Strict compile failed\n" +
            excerpts +
            "\n\nImport audit\n" +
            report
        }
        None
      }
    }
  } else {
    Some(audit.engine)
  }
  let info : Json = {
    "complete": Json(engine is Some(_) && audit.complete),
    "stats": stats_json(audit.stats),
    "report_text": Json(report),
    "diagnostics": Json(diagnostics.map(diagnostic_json)),
    "rule_count": Json(engine.map(@adblock.rule_count).unwrap_or(0)),
    "network_rule_count": Json(
      engine.map(@adblock.network_rule_count).unwrap_or(0),
    ),
    "cosmetic_rule_count": Json(
      engine.map(@adblock.cosmetic_rule_count).unwrap_or(0),
    ),
  }
  (engine, info)
}

///|
fn line_json(line : Int32?) -> Json {
  match line {
    Some(n) => Json(n)
    None => Json::null()
  }
}

///|
fn evidence_json(e : @adblock.Evidence) -> Json {
  {
    "decision": Json(Show::to_string(e.decision)),
    "block_line": line_json(e.block_line),
    "allow_line": line_json(e.allow_line),
  }
}

///|
fn policy_json(p : @adblock.PagePolicy) -> Json {
  {
    "document": line_json(p.document_allow_line),
    "elemhide": line_json(p.elemhide_allow_line),
    "generichide": line_json(p.generichide_allow_line),
    "genericblock": line_json(p.genericblock_allow_line),
  }
}

///|
fn css_json(c : @adblock.CosmeticExplanation) -> Json {
  let active : Array[Json] = c.active.map(m => {
    "selector": Json(m.selector),
    "line": Json(m.line),
  })
  let exempted : Array[Json] = c.exempted.map(m => {
    "selector": Json(m.selector),
    "hide_line": line_json(m.hide_line),
    "allow_line": Json(m.allow_line),
  })
  {
    "suppressed_by_policy": Json(c.suppressed_by_policy),
    "active": Json(active),
    "exempted": Json(exempted),
    "formatted_text": Json(@adblock.format_cosmetic_explanation(c)),
  }
}

///|
fn header_hex(bytes : Bytes) -> String {
  Array::makei(12, i => bytes[i].to_hex()).iter().join(" ")
}

///|
fn snapshot_json(
  engine : @adblock.Engine,
  restore_session : (@adblock.Engine) -> @adblock.PageSession,
  req : @adblock.Request,
  evidence : @adblock.Evidence,
  css : @adblock.CosmeticExplanation,
) -> Json {
  let bytes = engine.to_bytes()
  let bytes_hex = if bytes.length() <= 65536 {
    Json(bytes.iter().map(b => b.to_hex()).join(""))
  } else {
    Json::null()
  }
  let (same_bytes, same_network, same_css) = match
    @adblock.Engine::from_bytes(bytes) {
    Err(_) => (false, false, false)
    Ok(restored) => {
      let session = restore_session(restored)
      (
        bytes == restored.to_bytes(),
        evidence == session.explain(req),
        css == session.explain_cosmetics(),
      )
    }
  }
  {
    "bytes_length": Json(bytes.length()),
    "header_hex": Json(header_hex(bytes)),
    "bytes_hex": bytes_hex,
    "roundtrip_ok": Json(same_bytes && same_network && same_css),
    "bytes_identical": Json(same_bytes),
    "evidence_identical": Json(same_network),
    "cosmetics_identical": Json(same_css),
  }
}

///|
fn failure(message : String) -> Json {
  { "ok": false, "error": Json(message) }
}

///|
fn inspect_hex(hex : String) -> Json {
  let data : Array[Byte] = []
  let mut high = None
  for c in hex {
    let digit = match c {
      ' ' | '\t'..<='\r' => continue
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      'A'..<='F' => c.to_int() - 'A'.to_int() + 10
      _ => return failure("InvalidHex")
    }
    match high {
      None => high = Some(digit)
      Some(n) => {
        data.push(((n << 4) | digit).to_byte())
        high = None
      }
    }
  }
  if high is Some(_) {
    return failure("InvalidHex")
  }
  let bytes = Bytes::from_array(data)
  match @adblock.Engine::from_bytes(bytes) {
    Err(err) => failure(Show::to_string(err))
    Ok(engine) =>
      {
        "ok": true,
        "error": Json::null(),
        "bytes_length": Json(bytes.length()),
        "header_hex": Json(header_hex(bytes)),
        "rule_count": Json(@adblock.rule_count(engine)),
        "network_rule_count": Json(@adblock.network_rule_count(engine)),
        "cosmetic_rule_count": Json(@adblock.cosmetic_rule_count(engine)),
      }
  }
}

///|
/// Decode a hex dump with the same MADB reader used for round trips.
#export_name("inspect_snapshot_hex")
pub fn inspect_snapshot_hex(hex : String) -> String {
  inspect_hex(hex).stringify()
}

///|
/// The library's compare functions re-evaluate a top-level page. Format
/// changes directly from the effective session evidence, including ancestors.
fn evidence_text(e : @adblock.Evidence) -> String {
  let decision = Show::to_string(e.decision)
  let lines = []
  if e.block_line is Some(n) {
    lines.push("block L\{n}")
  }
  if e.allow_line is Some(n) {
    lines.push("allow L\{n}")
  }
  if lines.is_empty() {
    decision
  } else {
    decision + " (" + lines.iter().join(", ") + ")"
  }
}

///|
fn difference(
  left : Array[@adblock.CosmeticMatch],
  right : Array[@adblock.CosmeticMatch],
) -> Array[@adblock.CosmeticMatch] {
  let keys = Map::from_iter(right.iter().map(m => (m.selector, true)))
  left.filter(m => !keys.contains(m.selector))
}

///|
fn evaluate(input : String) -> Json {
  let data = @json.parse(input, reject_duplicate_keys=true) catch {
    _ => return failure("Invalid JSON")
  }
  // Derived optional fields accept missing keys. Treat explicit nulls alike.
  if data is Object(fields) {
    for key in ["iframe_url", "iframe_party_mode"] {
      if fields.get(key) is Some(Null) {
        fields.remove(key)
      }
    }
  }
  let params : Input = @json.from_json(data) catch {
    e => return failure(Show::to_string(e))
  }
  let suffixes = @adblock.SuffixTable::parse(params.psl_rules)
  let frame = match params.frame(suffixes) {
    Err(message) => return failure(message)
    Ok(frame) => frame
  }
  let source_url = match frame {
    Some(f) => f.page.url
    None => params.source_url
  }
  let req = match params.request(source_url, suffixes) {
    Err(message) => return failure(message)
    Ok(req) => req
  }
  let (baseline, old_compile) = compile_revision(
    params.old_rules,
    params.strict_mode,
  )
  let (candidate, new_compile) = compile_revision(
    params.new_rules,
    params.strict_mode,
  )
  guard baseline is Some(old) && candidate is Some(new) else {
    return {
      "ok": false,
      "error": "Strict compilation failed",
      "resolved_party": Json(Show::to_string(req.party)),
      "old_compile": old_compile,
      "new_compile": new_compile,
    }
  }
  let root_page = match frame {
    None => req.page()
    Some(f) => f.parent
  }
  fn effective(parent : @adblock.PageSession) -> @adblock.PageSession {
    match frame {
      None => parent
      Some(f) => parent.child(f.page, party=f.party)
    }
  }
  let old_parent = old.session(root_page)
  let new_parent = new.session(root_page)
  let before = effective(old_parent)
  let after = effective(new_parent)
  let iframe = match frame {
    None => Json::null()
    Some(f) =>
      {
        "url": Json(f.page.url),
        "resolved_party": Json(Show::to_string(f.party)),
        "parent_policy_before": policy_json(old_parent.policy),
        "parent_policy_after": policy_json(new_parent.policy),
        "child_own_policy_before": f.own_policy(old),
        "child_own_policy_after": f.own_policy(new),
      }
  }
  let original = before.explain(req)
  let evidence = after.explain(req)
  let old_css = before.explain_cosmetics()
  let css = after.explain_cosmetics()
  let decision_changed = original.decision != evidence.decision
  let network_text = if decision_changed {
    "\{req.id}: \{evidence_text(original)} -> \{evidence_text(evidence)}"
  } else {
    @adblock.format_changes([])
  }
  let added = difference(css.active, old_css.active)
  let removed = difference(old_css.active, css.active)
  let cosmetic_changed = !added.is_empty() || !removed.is_empty()
  let cosmetic_text = if cosmetic_changed {
    let rows = [after.page.url]
    for m in removed {
      rows.push("  - L\{m.line} \{m.selector}")
    }
    for m in added {
      rows.push("  + L\{m.line} \{m.selector}")
    }
    rows.iter().join("\n")
  } else {
    @adblock.format_cosmetic_changes([])
  }
  {
    "ok": true,
    "error": Json::null(),
    "resolved_party": Json(Show::to_string(req.party)),
    "iframe": iframe,
    "old_compile": old_compile,
    "new_compile": new_compile,
    "before_evidence": evidence_json(original),
    "after_evidence": evidence_json(evidence),
    "page_policy_before": policy_json(before.policy),
    "page_policy_after": policy_json(after.policy),
    "cosmetics_before": css_json(old_css),
    "cosmetics_after": css_json(css),
    "network_changes_text": Json(network_text),
    "cosmetic_changes_text": Json(cosmetic_text),
    "decision_changed": Json(decision_changed),
    "cosmetic_changed": Json(cosmetic_changed),
    "snapshot": snapshot_json(
      new,
      restored => effective(restored.session(root_page)),
      req,
      evidence,
      css,
    ),
  }
}

///|
/// Evaluate two revisions locally. User input and errors cross the same JSON
/// boundary on every backend. Only the final string is exposed to JavaScript.
#export_name("evaluate_playground")
pub fn evaluate_playground(input : String) -> String {
  evaluate(input).stringify()
}

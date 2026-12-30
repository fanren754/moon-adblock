///|
/// Version of the engine compiled into the browser module.
#export_name("version")
pub fn version() -> String {
  "0.2.1"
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
}

///|
fn Input::request(self : Input) -> Result[@adblock.Request, String] {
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
  let source_url = self.source_url
  let id = "request"
  let req = match self.party_mode {
    "auto" =>
      @adblock.request_from_url_with_psl(
        id~,
        url~,
        source_url~,
        resource~,
        @adblock.SuffixTable::parse(self.psl_rules),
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
fn snapshot_json(
  engine : @adblock.Engine,
  req : @adblock.Request,
  evidence : @adblock.Evidence,
  css : @adblock.CosmeticExplanation,
) -> Json {
  let bytes = engine.to_bytes()
  // The twelve-byte header includes the FNV-1a checksum of this payload.
  let header = Array::makei(12, i => bytes[i].to_hex()).iter().join(" ")
  let (same_bytes, same_network, same_css) = match
    @adblock.Engine::from_bytes(bytes) {
    Err(_) => (false, false, false)
    Ok(restored) => {
      let session = restored.session(req.page())
      (
        bytes == restored.to_bytes(),
        evidence == session.explain(req),
        css == session.explain_cosmetics(),
      )
    }
  }
  {
    "bytes_length": Json(bytes.length()),
    "header_hex": Json(header),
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
fn evaluate(input : String) -> Json {
  let data = @json.parse(input, reject_duplicate_keys=true) catch {
    _ => return failure("Invalid JSON")
  }
  let params : Input = @json.from_json(data) catch {
    e => return failure(Show::to_string(e))
  }
  let req = match params.request() {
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
  let page = req.page()
  let before = old.session(page)
  let after = new.session(page)
  let evidence = after.explain(req)
  let css = after.explain_cosmetics()
  let network_changes = @adblock.compare(old, new, [req])
  let cosmetic_changes = @adblock.compare_cosmetics(old, new, [page])
  {
    "ok": true,
    "error": Json::null(),
    "resolved_party": Json(Show::to_string(req.party)),
    "old_compile": old_compile,
    "new_compile": new_compile,
    "before_evidence": evidence_json(before.explain(req)),
    "after_evidence": evidence_json(evidence),
    "page_policy_before": policy_json(before.policy),
    "page_policy_after": policy_json(after.policy),
    "cosmetics_before": css_json(before.explain_cosmetics()),
    "cosmetics_after": css_json(css),
    "network_changes_text": Json(@adblock.format_changes(network_changes)),
    "cosmetic_changes_text": Json(
      @adblock.format_cosmetic_changes(cosmetic_changes),
    ),
    "decision_changed": Json(!network_changes.is_empty()),
    "cosmetic_changed": Json(!cosmetic_changes.is_empty()),
    "snapshot": snapshot_json(new, req, evidence, css),
  }
}

///|
/// Evaluate two revisions locally. User input and errors cross the same JSON
/// boundary on every backend. Only the final string is exposed to JavaScript.
#export_name("evaluate_playground")
pub fn evaluate_playground(input : String) -> String {
  evaluate(input).stringify()
}

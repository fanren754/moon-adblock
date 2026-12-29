///|
fn domain_matches(host : String, domain : String) -> Bool {
  // DNS names are validated ASCII. Compare in place without constructing
  // a dot-prefixed string or slicing either operand.
  let start = host.length() - domain.length()
  if start == 0 {
    return host == domain
  }
  if start < 0 || host[start - 1] != 0x2e {
    return false
  }
  for i in 0..<domain.length() {
    if host[start + i] != domain[i] {
      return false
    }
  }
  true
}

///|
/// A more specific source wins even if its parent is listed first.
/// A negative-only list permits other domains by default.
fn source_matches(
  domains : Array[Domain],
  is_specific : Bool,
  source : String,
) -> Bool {
  let mut longest = 0
  let mut allowed = false
  for domain in domains {
    if domain.name.length() > longest && domain_matches(source, domain.name) {
      longest = domain.name.length()
      allowed = !domain.excluded
    }
  }
  if longest == 0 {
    !is_specific
  } else {
    allowed
  }
}

///|
fn Rule::matches_context(self : Rule, source : String, party : Party) -> Bool {
  (self.party is None || self.party == Some(party)) &&
  source_matches(self.domains, self.is_specific, source)
}

///|
fn applies(rule : Rule, req : Request) -> Bool {
  (rule.mask & req.resource.bit()) != 0U &&
  rule.matches_context(req.source, req.party) &&
  pattern_matches(
    rule.pattern,
    req.url,
    req.folded_url,
    req.host_start,
    req.host.length(),
  )
}

///|
/// Evaluate a request without exposing the internal index.
pub fn decide(engine : Engine, req : Request) -> Decision {
  explain(engine, req).decision
}

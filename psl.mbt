///|
/// Caller-supplied public suffix strategy. Given a lowercase validated
/// DNS host, return its registrable domain (eTLD+1), or None for public
/// suffixes, IP addresses and unknown results.
pub(open) trait PublicSuffix {
  fn registrable_domain(Self, String) -> String?
}

///|
/// A caller-loaded suffix table. No suffix data is bundled. As with URL
/// hosts, internationalized names should be supplied in ASCII form.
/// rule_count counts distinct entries excluding the implicit default *.
#derive(Eq, @debug.Debug)
pub struct SuffixTable {
  rule_count : Int32
  priv exact : Map[String, Bool]
  priv wildcard : Map[String, Bool]
  priv exceptions : Map[String, Bool]
}

///|
/// Load the first whitespace-delimited token on each non-comment line.
/// Ordinary, *.wildcard and !exception rules may occur in any order.
pub fn SuffixTable::parse(text : String) -> SuffixTable {
  let exact = Map([])
  let wildcard = Map([])
  let exceptions = Map([])
  let body = text.strip_prefix("\u{feff}").unwrap_or(text[:])
  for line in body.split("\n") {
    let trimmed = line.trim_start_by(c => c.is_whitespace())
    if trimmed.is_empty() || trimmed.has_prefix("//") {
      continue
    }
    let end = trimmed
      .find_by(c => c.is_whitespace())
      .unwrap_or(trimmed.length())
    let token = trimmed[:end].to_lower()
    let (table, name) = if token.has_prefix("!") {
      (exceptions, token[1:])
    } else if token.has_prefix("*.") {
      (wildcard, token[2:])
    } else {
      (exact, token[:])
    }
    let key = name.strip_prefix(".").unwrap_or(name)
    if !key.is_empty() && !key.has_prefix(".") && key != "*" {
      table[key.to_owned()] = true
    }
  }
  {
    exact,
    wildcard,
    exceptions,
    rule_count: exact.length() + wildcard.length() + exceptions.length(),
  }
}

///|
/// Try longest suffixes first, but keep checking for exceptions after
/// finding a match. The suffix just visited adds exactly one DNS label.
pub impl PublicSuffix for SuffixTable with fn registrable_domain(self, host) {
  if !valid_host(host) || valid_ipv4(host) {
    return None
  }
  let mut suffix = host.to_lower()[:]
  let mut previous : StringView? = None
  let mut winner = None
  let mut matched = false
  while true {
    if self.exceptions.get_from_string(suffix) is Some(_) {
      // !foo.bar makes bar the public suffix and foo.bar registrable.
      return Some(suffix.to_owned())
    }
    let parent = suffix.split_once(".")
    if !matched &&
      (
        parent is None ||
        self.exact.get_from_string(suffix) is Some(_) ||
        (
          parent is Some((_, rest)) &&
          self.wildcard.get_from_string(rest) is Some(_)
        )
      ) {
      // The implicit * matches the final label even for an empty table.
      matched = true
      winner = previous
    }
    guard parent is Some((_, next)) else { break }
    previous = Some(suffix)
    suffix = next
  }
  winner.map(s => s.to_owned())
}

///|
pub extend SuffixTable with PublicSuffix::{registrable_domain}

///|
fn[P : PublicSuffix] party_for_hosts(
  target : String,
  source : String,
  psl : P,
) -> Party {
  if target == source {
    return FirstParty
  }
  if valid_ipv4(target) || valid_ipv4(source) {
    return ThirdParty
  }
  match (psl.registrable_domain(target), psl.registrable_domain(source)) {
    (Some(a), Some(b)) if a == b => FirstParty
    _ => ThirdParty
  }
}

///|
/// Compare validated hosts, ignoring scheme, port and path. Identical hosts
/// are first-party. Distinct IPs and indeterminate DNS pairs are third-party.
pub fn[P : PublicSuffix] derive_party(
  url~ : String,
  source_url~ : String,
  psl : P,
) -> Result[Party, RequestError] {
  match parse_url_pair(url, source_url) {
    Err(err) => Err(err)
    Ok((target, source)) => Ok(party_for_hosts(target.host, source.host, psl))
  }
}

///|
/// Construct a request with a caller-supplied public suffix strategy.
/// Validate the ID and each URL once, in the same order as request_from_url.
pub fn[P : PublicSuffix] request_from_url_with_psl(
  id~ : String,
  url~ : String,
  source_url~ : String,
  resource~ : ResourceType,
  psl : P,
) -> Result[Request, RequestError] {
  if validate_id(id) is Some(err) {
    return Err(err)
  }
  match parse_url_pair(url, source_url) {
    Err(err) => Err(err)
    Ok((target, source)) => {
      let party = party_for_hosts(target.host, source.host, psl)
      Ok(make_request(id, target, source, resource, party))
    }
  }
}

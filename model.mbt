///|
/// Network resource kind, supplied by the caller. Unqualified filters
/// cover the thirteen ordinary types. Popup and Document require opt-in.
#derive(Eq, @debug.Debug)
pub(all) enum ResourceType {
  Script
  Image
  Stylesheet
  Object
  XmlHttpRequest
  Subdocument
  Font
  Media
  WebSocket
  WebRtc
  Ping
  WebBundle
  Other
  Popup
  Document
}

///|
/// Party is supplied directly or derived with a caller's PublicSuffix strategy.
#derive(Eq, @debug.Debug)
pub(all) enum Party {
  FirstParty
  ThirdParty
}

///|
/// A matching exception wins over a block. NoMatch leaves the request undecided.
#derive(Eq, @debug.Debug)
pub(all) enum Decision {
  Block
  Allow
  NoMatch
}

///|
/// Validation failures distinguish the request target from its source.
#derive(Eq, @debug.Debug)
pub(all) enum RequestError {
  EmptyId
  InvalidId
  InvalidHost
  InvalidSource
  InvalidPath
  InvalidUrl
  InvalidSourceUrl
}

///|
/// Validated request. URL and path preserve case. Host fields are DNS keys.
#derive(Eq, @debug.Debug)
pub struct Request {
  id : String
  url : String
  source_url : String
  priv folded_url : String
  priv is_ip : Bool
  priv host_start : Int32
  priv source_start : Int32
  priv source_path : String
  host : String
  path : String
  source : String
  resource : ResourceType
  party : Party
}

///|
/// Structured requests use HTTPS and a root page path. Use request_from_url
/// when the scheme, port or source page path matters.
pub fn request(
  id~ : String,
  host~ : String,
  path~ : String,
  source~ : String,
  resource~ : ResourceType,
  party~ : Party,
) -> Result[Request, RequestError] {
  if validate_id(id) is Some(err) {
    return Err(err)
  }
  if !valid_host(host) {
    return Err(InvalidHost)
  }
  if !valid_host(source) {
    return Err(InvalidSource)
  }
  if !valid_path(path) {
    return Err(InvalidPath)
  }
  let url = "https://" + host + path
  Ok({
    id,
    url,
    folded_url: url.to_lower(),
    is_ip: valid_ipv4(host),
    source_url: "https://" + source + "/",
    source_start: 8,
    source_path: "/",
    host_start: 8,
    host: host.to_lower(),
    path,
    source: source.to_lower(),
    resource,
    party,
  })
}

///|
fn valid_host(name : StringView, allow_single~ : Bool = false) -> Bool {
  if name.length() > 253 {
    return false
  }
  let mut start = 0
  let mut final_has_letter = false
  for i = 0; i <= name.length(); i = i + 1 {
    if i == name.length() || name[i] == '.' {
      if i == start ||
        i - start > 63 ||
        name[start] == '-' ||
        name[i - 1] == '-' {
        return false
      }
      if i == name.length() {
        break
      }
      start = i + 1
      final_has_letter = false
    } else {
      let c = name[i]
      if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
        final_has_letter = true
      } else if (c < '0' || c > '9') && c != '-' {
        return false
      }
    }
  }
  (allow_single || start > 0) && (final_has_letter || valid_ipv4(name))
}

///|
fn valid_path(path : String) -> Bool {
  path.has_prefix("/") &&
  path.iter().all(c => c.is_ascii_graphic() && c != '#' && c != '\\')
}

///|
/// Machine-readable cause of a filter list diagnostic.
#derive(Eq, @debug.Debug)
pub(all) enum DiagnosticCode {
  UnsupportedRule
  InvalidLine
  UnsupportedCosmetic
  UnsupportedAction
  ConditionalRule
  DomainRedefined
  UnsupportedRegex
  InvalidRegex
  RegexTooComplex
  UnsupportedOption
  UnsupportedDomain
  InvalidTarget
  InvalidDomain
  ConflictingOption
  LineTooLong
  DuplicateRule
}

///|
/// Fatal diagnostics prevent strict compilation. Warnings preserve a usable rule.
#derive(Eq, @debug.Debug)
pub(all) enum Severity {
  Warning
  Fatal
}

///|
/// Locations are one-based UTF-16 code units in the input list.
#derive(Eq, @debug.Debug)
pub struct Diagnostic {
  severity : Severity
  code : DiagnosticCode
  line : Int32
  column : Int32
}

///|
/// A matching exception takes precedence. Each line is the earliest match
/// of its own kind in the original text, including blank and comment lines.
#derive(Eq, @debug.Debug)
pub struct Evidence {
  decision : Decision
  block_line : Int32?
  allow_line : Int32?
}

///|
/// Evidence for a request whose decision changed between two engines.
#derive(Eq, @debug.Debug)
pub struct Change {
  id : String
  before : Evidence
  after : Evidence
}

///|
priv struct Domain {
  name : String
  excluded : Bool
}

///|
priv struct Rule {
  line : Int32
  exception : Bool
  pattern : NetworkPattern
  host : String
  prefix : String
  mask : UInt32
  party : Party?
  domains : Array[Domain]
  is_specific : Bool
}

///|
/// Opaque compiled rule set. Construct with `compile`.
struct Engine {
  // Source order, sharing rule objects with the indexes. Buckets may be
  // sorted by path or contain the same CSS rule under multiple domains.
  network_rules : Array[Rule]
  cosmetic_rules : Array[CosmeticRule]
  network : RuleIndex
  has_page_exceptions : Bool
  page_exceptions : RuleIndex
  cosmetic : CosmeticIndex
}

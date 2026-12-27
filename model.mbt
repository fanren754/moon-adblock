///|
/// Network resource kind, supplied by the caller.
#derive(Eq, @debug.Debug)
pub(all) enum ResourceType {
  Script
  Image
  Stylesheet
  XmlHttpRequest
  Subdocument
  Other
}

///|
/// Party is explicit. The library does not infer registrable domains.
#derive(Eq, @debug.Debug)
pub(all) enum Party {
  FirstParty
  ThirdParty
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Decision {
  Block
  Allow
  NoMatch
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum RequestError {
  EmptyId
  InvalidId
  InvalidHost
  InvalidSource
  InvalidPath
}

///|
/// Validated request. Path includes any query string and is case-folded.
#derive(Eq, @debug.Debug)
pub struct Request {
  id : String
  host : String
  path : String
  source : String
  resource : ResourceType
  party : Party
}

///|
/// Normalize ASCII inputs once, before evaluating either rule set.
pub fn request(
  id~ : String,
  host~ : String,
  path~ : String,
  source~ : String,
  resource~ : ResourceType,
  party~ : Party,
) -> Result[Request, RequestError] {
  if id.iter().all(c => c.is_whitespace()) {
    return Err(EmptyId)
  }
  if id.iter().any(c => c.is_control()) {
    return Err(InvalidId)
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
  Ok({
    id,
    host: host.to_lower(),
    path: path.to_lower(),
    source: source.to_lower(),
    resource,
    party,
  })
}

///|
fn valid_host(name : String) -> Bool {
  if name.length() > 253 || !name.contains(".") {
    return false
  }
  let mut final_has_letter = false
  for label in name.split(".") {
    if label.is_empty() ||
      label.length() > 63 ||
      label.has_prefix("-") ||
      label.has_suffix("-") {
      return false
    }
    final_has_letter = false
    for c in label {
      if c.is_ascii_alphabetic() {
        final_has_letter = true
      } else if !c.is_ascii_digit() && c != '-' {
        return false
      }
    }
  }
  final_has_letter
}

///|
fn valid_path(path : String) -> Bool {
  path.has_prefix("/") &&
  path.iter().all(c => c.is_ascii_graphic() && c != '#' && c != '\\')
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum DiagnosticCode {
  UnsupportedRule
  UnsupportedOption
  InvalidTarget
  InvalidDomain
  ConflictingOption
  LineTooLong
  DuplicateRule
}

///|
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
  host : String
  prefix : String
  resources : Array[ResourceType]
  party : Party?
  domains : Array[Domain]
}

///|
/// Opaque compiled rule set. Construct with `compile`.
struct Engine {
  count : Int32
  buckets : Map[String, Array[Rule]]
}

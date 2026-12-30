///|
/// Only ASCII HTTP(S) and WS(S) URLs are accepted. Keep the spelling of
/// the URL for case-sensitive rules. DNS comparisons use a separate key.
priv struct ParsedUrl {
  text : String
  host : String
  start : Int32
  path : String
}

///|
fn valid_ipv4(host : StringView) -> Bool {
  let mut count = 0
  let mut start = 0
  let mut value = 0
  for i = 0; i <= host.length(); i = i + 1 {
    if i == host.length() || host[i] == '.' {
      if i == start || (i - start > 1 && host[start] == '0') || value > 255 {
        return false
      }
      count += 1
      start = i + 1
      value = 0
    } else {
      let c = host[i]
      if i - start >= 3 || c < '0' || c > '9' {
        return false
      }
      value = value * 10 + (c.to_int() - 48)
    }
  }
  count == 4
}

///|
fn parse_url(input : String) -> ParsedUrl? {
  if !input.iter().all(c => c.is_ascii_graphic() && c != '\\') {
    return None
  }
  let text = match input.split_once("#") {
    Some((base, _)) => base
    None => input[:]
  }
  guard text.split_once("://") is Some((scheme, rest)) else { return None }
  match scheme.to_lower() {
    "http" | "https" | "ws" | "wss" => ()
    _ => return None
  }
  let i = rest.find_by(c => c == '/' || c == '?').unwrap_or(rest.length())
  let authority = rest[:i]
  let host = match authority.split_once(":") {
    Some((name, port)) => {
      if port.is_empty() || port.length() > 5 {
        return None
      }
      let mut number = 0
      for c in port {
        if !c.is_ascii_digit() {
          return None
        }
        number = number * 10 + (c.to_int() - 48)
      }
      if number < 1 || number > 65535 {
        return None
      }
      name.to_owned()
    }
    None => authority.to_owned()
  }
  if !valid_host(host) {
    return None
  }
  let suffix = rest[i:]
  let path = if suffix.has_prefix("/") {
    suffix.to_owned()
  } else {
    "/" + suffix.to_owned()
  }
  let start = scheme.length() + 3
  Some({
    text: text[:start + i].to_owned() + path,
    host: host.to_lower(),
    start,
    path,
  })
}

///|
fn validate_id(id : String) -> RequestError? {
  if id.iter().all(c => c.is_whitespace()) {
    Some(EmptyId)
  } else if id.iter().any(c => c.is_control()) {
    Some(InvalidId)
  } else {
    None
  }
}

///|
/// Construct a request from the target and embedding page. A missing path
/// becomes "/", fragments are removed and ports remain in the URL. Party
/// is supplied by the caller. No implicit suffix or origin heuristic.
pub fn request_from_url(
  id~ : String,
  url~ : String,
  source_url~ : String,
  resource~ : ResourceType,
  party~ : Party,
) -> Result[Request, RequestError] {
  if validate_id(id) is Some(err) {
    return Err(err)
  }
  match parse_url_pair(url, source_url) {
    Err(err) => Err(err)
    Ok((target, page)) => Ok(make_request(id, target, page, resource, party))
  }
}

///|
fn parse_url_pair(
  url : String,
  source_url : String,
) -> Result[(ParsedUrl, ParsedUrl), RequestError] {
  guard parse_url(url) is Some(target) else { return Err(InvalidUrl) }
  guard parse_url(source_url) is Some(page) else {
    return Err(InvalidSourceUrl)
  }
  Ok((target, page))
}

///|
fn make_request(
  id : String,
  target : ParsedUrl,
  page : ParsedUrl,
  resource : ResourceType,
  party : Party,
) -> Request {
  {
    id,
    url: target.text,
    source_url: page.text,
    source_start: page.start,
    source_path: page.path,
    host: target.host,
    is_ip: valid_ipv4(target.host),
    path: target.path,
    source: page.host,
    resource,
    party,
    folded_url: target.text.to_lower(),
    host_start: target.start,
  }
}

///|
fn Request::folded_path(self : Request) -> StringView {
  self.folded_url[self.url.length() - self.path.length():]
}

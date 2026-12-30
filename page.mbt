///|
/// Validated page URL, including its path and query. Only the host key
/// is lowercased. Construction strips the fragment and supplies a root path.
#derive(Eq, @debug.Debug)
pub struct Page {
  url : String
  host : String
  path : String
  priv folded_url : String
  priv host_start : Int32
  priv is_ip : Bool
}

///|
fn ParsedUrl::to_page(self : ParsedUrl) -> Page {
  {
    url: self.text,
    host: self.host,
    path: self.path,
    folded_url: self.text.to_lower(),
    host_start: self.start,
    is_ip: valid_ipv4(self.host),
  }
}

///|
/// Validate a standalone page using the same URL rules as request_from_url.
pub fn page(url~ : String) -> Result[Page, RequestError] {
  guard parse_url(url) is Some(parsed) else { return Err(InvalidUrl) }
  Ok(parsed.to_page())
}

///|
/// Reuse the validated source fields without parsing a second time.
pub fn Request::page(self : Request) -> Page {
  let source : ParsedUrl = {
    text: self.source_url,
    host: self.source,
    path: self.source_path,
    start: self.source_start,
  }
  source.to_page()
}

///|
/// Earliest matching exception per directive, in original list line numbers.
#derive(Eq, @debug.Debug)
pub struct PagePolicy {
  document_allow_line : Int32?
  elemhide_allow_line : Int32?
  generichide_allow_line : Int32?
  genericblock_allow_line : Int32?
}

///|
/// Empty policy for evaluating a request or page without inherited exceptions.
pub fn PagePolicy::none() -> PagePolicy {
  {
    document_allow_line: None,
    elemhide_allow_line: None,
    generichide_allow_line: None,
    genericblock_allow_line: None,
  }
}

///|
fn merge_line(parent : Int32?, child : Int32?) -> Int32? {
  match child {
    Some(n) => earlier(parent, n)
    None => parent
  }
}

///|
/// Compose frame policies from the same engine, keeping the lowest line
/// per directive regardless of which frame matched it.
pub fn PagePolicy::merge(self : PagePolicy, child : PagePolicy) -> PagePolicy {
  {
    document_allow_line: merge_line(
      self.document_allow_line,
      child.document_allow_line,
    ),
    elemhide_allow_line: merge_line(
      self.elemhide_allow_line,
      child.elemhide_allow_line,
    ),
    generichide_allow_line: merge_line(
      self.generichide_allow_line,
      child.generichide_allow_line,
    ),
    genericblock_allow_line: merge_line(
      self.genericblock_allow_line,
      child.genericblock_allow_line,
    ),
  }
}

///|
/// Evaluate a top-level page in its own first-party context.
pub fn page_policy(engine : Engine, page : Page) -> PagePolicy {
  page_policy_with_context(engine, page, source=page, party=FirstParty)
}

///|
/// Match the full frame URL. The initiating page supplies the host for
/// domain restrictions and the caller supplies the frame's party.
pub fn page_policy_with_context(
  engine : Engine,
  page : Page,
  source~ : Page,
  party~ : Party,
) -> PagePolicy {
  if !engine.has_page_exceptions {
    return PagePolicy::none()
  }
  let mut document = None
  let mut elemhide = None
  let mut generichide = None
  let mut genericblock = None
  let path = page.folded_url[page.url.length() - page.path.length():]
  engine.page_exceptions.visit(page.host, path, page.folded_url, page.is_ip, rule => {
    if rule.matches_context(source.host, party) &&
      pattern_matches(
        rule.pattern,
        page.url,
        page.folded_url,
        page.host_start,
        page.host.length(),
      ) {
      if (rule.mask & BIT_DOCUMENT) != 0U {
        document = earlier(document, rule.line)
      }
      if (rule.mask & BIT_ELEMHIDE) != 0U {
        elemhide = earlier(elemhide, rule.line)
      }
      if (rule.mask & BIT_GENERICHIDE) != 0U {
        generichide = earlier(generichide, rule.line)
      }
      if (rule.mask & BIT_GENERICBLOCK) != 0U {
        genericblock = earlier(genericblock, rule.line)
      }
    }
  })
  {
    document_allow_line: document,
    elemhide_allow_line: elemhide,
    generichide_allow_line: generichide,
    genericblock_allow_line: genericblock,
  }
}

///|
/// A page and its effective policy bound to one engine. Supply requests
/// originating from this page, preserving their own source URL and party.
pub struct PageSession {
  priv engine : Engine
  page : Page
  policy : PagePolicy
}

///|
/// Compute the top-level page policy once for all queries on this page.
pub fn Engine::session(self : Engine, page : Page) -> PageSession {
  { engine: self, page, policy: page_policy(self, page), }
}

///|
/// Evaluate a child frame in its immediate parent's context and inherit
/// the earliest matching line per directive from the entire ancestor chain.
pub fn PageSession::child(
  self : PageSession,
  page : Page,
  party~ : Party,
) -> PageSession {
  let child_policy = page_policy_with_context(
    self.engine,
    page,
    source=self.page,
    party~,
  )
  { engine: self.engine, page, policy: self.policy.merge(child_policy), }
}

///|
/// Decide using this session's policy. Document navigations remain independent.
pub fn PageSession::decide(self : PageSession, req : Request) -> Decision {
  decide_with_policy(self.engine, req, self.policy)
}

///|
/// Explain a request with this session's effective policy.
pub fn PageSession::explain(self : PageSession, req : Request) -> Evidence {
  explain_with_policy(self.engine, req, self.policy)
}

///|
/// Query the active selectors for this page with its effective policy.
pub fn PageSession::cosmetics(self : PageSession) -> CosmeticResult {
  cosmetics_with_policy(self.engine, self.page, self.policy)
}

///|
/// Explain hiding, selector exceptions and inherited page controls.
pub fn PageSession::explain_cosmetics(
  self : PageSession,
) -> CosmeticExplanation {
  explain_cosmetics_with_policy(self.engine, self.page, self.policy)
}

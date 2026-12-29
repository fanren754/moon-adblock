///|
fn earlier(previous : Int32?, line : Int32) -> Int32? {
  match previous {
    Some(n) if n <= line => previous
    _ => Some(line)
  }
}

///|
/// Apply the source page's policy to subrequests, including popups.
/// A Document navigation is always evaluated against its own target.
pub fn explain(engine : Engine, req : Request) -> Evidence {
  if engine.has_page_exceptions && !(req.resource is Document) {
    return explain_with_policy(engine, req, page_policy(engine, req.page()))
  }
  evaluate(engine, req, None, false)
}

///|
/// Use a previously computed or inherited policy. A document exception
/// retains both direct evidence lines and takes precedence over genericblock.
/// Document navigations ignore inherited policy.
pub fn explain_with_policy(
  engine : Engine,
  req : Request,
  policy : PagePolicy,
) -> Evidence {
  if req.resource is Document {
    return evaluate(engine, req, None, false)
  }
  evaluate(
    engine,
    req,
    policy.document_allow_line,
    policy.document_allow_line is None &&
    policy.genericblock_allow_line is Some(_),
  )
}

///|
/// Decide using the same policy and navigation semantics as explain_with_policy.
pub fn decide_with_policy(
  engine : Engine,
  req : Request,
  policy : PagePolicy,
) -> Decision {
  explain_with_policy(engine, req, policy).decision
}

///|
fn evaluate(
  engine : Engine,
  req : Request,
  document : Int32?,
  skip_generic : Bool,
) -> Evidence {
  let mut block_line = None
  let mut allow_line = document
  candidates(engine, req, rule => {
    if (!skip_generic || rule.exception || rule.is_specific) &&
      applies(rule, req) {
      if rule.exception {
        allow_line = earlier(allow_line, rule.line)
      } else {
        block_line = earlier(block_line, rule.line)
      }
    }
  })
  let decision : Decision = if allow_line is Some(_) {
    Allow
  } else if block_line is Some(_) {
    Block
  } else {
    NoMatch
  }
  { decision, block_line, allow_line, }
}

///|
fn earlier(previous : Int32?, line : Int32) -> Int32? {
  match previous {
    Some(n) if n <= line => previous
    _ => Some(line)
  }
}

///|
/// Return the winning decision plus the first blocking and allowing lines.
pub fn explain(engine : Engine, req : Request) -> Evidence {
  let mut block_line = None
  let mut allow_line = None
  candidates(engine, req.host, rule => {
    if applies(rule, req) {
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

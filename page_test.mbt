///|
fn make_page(url : String) -> @moon_adblock.Page {
  @moon_adblock.page(url~).unwrap()
}

///|
test "validated source pages preserve spelling and never need a second parse" {
  let source_url = "HTTPS://Shop.Example.Org:080?Q=1#tab"
  let p = make_page(source_url)
  assert_eq(p.url, "HTTPS://Shop.Example.Org:080/?Q=1")
  assert_eq(p.path, "/?Q=1")
  assert_eq(p.host, "shop.example.org")
  assert_true(@moon_adblock.page(url="https://shop.test:0") is Err(InvalidUrl))
  let req = @moon_adblock.request_from_url(
    id="q",
    url="https://asset.test",
    source_url~,
    resource=Font,
    party=ThirdParty,
  ).unwrap()
  assert_eq(req.page(), p)
  assert_eq(sample(source="Site.Test").page(), make_page("https://Site.Test"))
}

///|
test "page policy matches full URLs and reduces each directive independently" {
  let engine = @moon_adblock.compile(
    [
      "||example.org^$genericblock,elemhide,generichide,document", "@@||shop.example.org:8443/Check*?A=1|$elemhide,match-case,~third-party",
      "@@/Checkout\\?A=1$/$generichide,domain=example.org|~other.example.org", "@@||example.org^$genericblock,elemhide,domain=shop.example.org",
      "@@||example.org^$document,third-party", "@@||example.org^$generichide,document,domain=other.example.org",
      "@@||example.org^$document,~document,script", "@@||example.org^$~generichide",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let p = make_page("https://shop.example.org:8443/Checkout?A=1#ignore")
  assert_true(
    @moon_adblock.page_policy(engine, p)
    is {
      document_allow_line: None,
      elemhide_allow_line: Some(2),
      generichide_allow_line: Some(3),
      genericblock_allow_line: Some(4),
    },
  )
  let lower = make_page("https://shop.example.org:8443/checkout?A=1")
  assert_eq(
    @moon_adblock.page_policy(engine, lower).elemhide_allow_line,
    Some(4),
  )
  let query = make_page("https://shop.example.org:8443/Checkout?A=10")
  assert_eq(
    @moon_adblock.page_policy(engine, query).generichide_allow_line,
    None,
  )
  let block = @moon_adblock.compile(
    "*$document,elemhide,generichide,genericblock",
  ).unwrap()
  assert_eq(
    @moon_adblock.page_policy(block, p),
    @moon_adblock.PagePolicy::none(),
  )
}

///|
test "frame context and inherited lines use first matching original line per field" {
  let engine = @moon_adblock.compile(
    [
      "@@||56.78^$generichide,third-party,domain=parent.test", "@@||parent.test^$document,elemhide",
      "@@||12.34.56.78/frame$genericblock,elemhide,third-party", "@@||parent.test^$generichide",
      "@@||12.34.56.78^$document,third-party",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let parent = make_page("https://parent.test")
  let frame = make_page("http://12.34.56.78/frame")
  let a = @moon_adblock.page_policy(engine, parent)
  let b = @moon_adblock.page_policy_with_context(
    engine,
    frame,
    source=parent,
    party=ThirdParty,
  )
  let none = @moon_adblock.PagePolicy::none()
  assert_eq(@moon_adblock.page_policy(engine, frame), none)
  assert_eq(none.merge(a), a)
  assert_eq(a.merge(none), a)
  assert_eq(a.merge(b), b.merge(a))
  assert_true(
    b
    is {
      document_allow_line: Some(5),
      elemhide_allow_line: Some(3),
      generichide_allow_line: Some(1),
      genericblock_allow_line: Some(3),
    },
  )
  assert_true(
    a.merge(b)
    is {
      document_allow_line: Some(2),
      elemhide_allow_line: Some(2),
      generichide_allow_line: Some(1),
      genericblock_allow_line: Some(3),
    },
  )
}

///|
test "direct document navigation ignores page overrides and unqualified filters" {
  let req = sample(kind=Document)
  let engine = @moon_adblock.compile(
    "@@||example.org^$document\n@@||example.net^\n||example.net^$document",
  ).unwrap()
  let policy = @moon_adblock.page_policy(engine, req.page())
  assert_eq(policy.document_allow_line, Some(1))
  let ev = @moon_adblock.explain(engine, req)
  assert_true(ev is { decision: Block, block_line: Some(3), allow_line: None, })
  assert_eq(@moon_adblock.explain_with_policy(engine, req, policy), ev)
  let allowed = @moon_adblock.compile(
    "||example.net^$document\n@@||example.net^$document",
  ).unwrap()
  assert_true(
    @moon_adblock.explain(allowed, req)
    is { decision: Allow, block_line: Some(1), allow_line: Some(2), },
  )
  assert_true(
    @moon_adblock.decide(allowed, sample(kind=Subdocument)) is NoMatch,
  )
}

///|
test "document overrides retain direct evidence for every non-navigation resource" {
  let engine = @moon_adblock.compile(
    [
      "@@||example.net^$script", "||example.net^$script,popup,subdocument", "@@||example.org^$document,genericblock",
      "@@||example.net^$popup",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  for (_, kind) in resource_options() {
    if kind is Document {
      continue
    }
    let req = sample(kind~)
    let policy = @moon_adblock.page_policy(engine, req.page())
    let ev = @moon_adblock.explain(engine, req)
    assert_eq(ev, @moon_adblock.explain_with_policy(engine, req, policy))
    assert_true(ev.decision is Allow)
    assert_eq(ev.allow_line, if kind is Script { Some(1) } else { Some(3) })
    assert_eq(
      ev.block_line,
      if kind is Script || kind is Popup || kind is Subdocument {
        Some(2)
      } else {
        None
      },
    )
  }
  let none = @moon_adblock.PagePolicy::none()
  assert_true(
    @moon_adblock.decide_with_policy(engine, sample(kind=Subdocument), none)
    is Block,
  )
  assert_true(
    @moon_adblock.decide_with_policy(engine, sample(kind=Image), none)
    is NoMatch,
  )
}

///|
test "genericblock suppresses only blocking rules without positive domains" {
  let base = "@@||example.org^$genericblock\n||example.net^\n||example.net^$domain=~other.test"
  let generic = @moon_adblock.compile(base).unwrap()
  let specific = @moon_adblock.compile(
    base + "\n||example.net^$domain=~other.test|example.org",
  ).unwrap()
  let allow = @moon_adblock.compile(base + "\n@@||example.net^").unwrap()
  let req = sample()
  assert_true(
    @moon_adblock.explain(generic, req)
    is { decision: NoMatch, block_line: None, allow_line: None, },
  )
  assert_true(
    @moon_adblock.explain(specific, req)
    is { decision: Block, block_line: Some(4), allow_line: None, },
  )
  assert_true(
    @moon_adblock.explain(allow, req)
    is { decision: Allow, block_line: None, allow_line: Some(4), },
  )
  assert_true(
    @moon_adblock.decide(generic, sample(source="outside.test")) is Block,
  )
  let redefined = @moon_adblock.compile_list(
    base + "\n||example.net^$domain=other.test|~other.test",
  )
  assert_true(@moon_adblock.decide(redefined.engine, req) is NoMatch)
  assert_eq(@moon_adblock.compare(generic, specific, [req]).length(), 1)
}

///|
test "automatic policy uses the complete source URL even for fallback regexes" {
  let engine = @moon_adblock.compile(
    "||example.net^\n@@/\\/View\\?key=ABC$/$document,match-case",
  ).unwrap()
  for (query, allowed) in [("ABC", true), ("abc", false)] {
    let req = @moon_adblock.request_from_url(
      id=query,
      url="https://cdn.example.net/",
      source_url="https://portal.test:9443/View?key=" + query + "#a",
      resource=Script,
      party=ThirdParty,
    ).unwrap()
    assert_eq(@moon_adblock.decide(engine, req) is Allow, allowed)
  }
}

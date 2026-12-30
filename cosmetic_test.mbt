///|
test "a single hash stays in the network parser and reports its original column" {
  let text = "example.org#foo\nexample.org###foo"
  let report = @moon_adblock.compile_list(text)
  assert_true(
    report.diagnostics is [{ code: UnsupportedRule, line: 1, column: 12, .. }],
  )
  assert_eq(selector_names(report.engine, "https://example.org"), ["#foo"])
}

///|
fn selector_names(e : @moon_adblock.Engine, url : String) -> Array[String] {
  @moon_adblock.cosmetics(e, make_page(url)).selectors.map(item => item.selector)
}

///|
test "unconditional hides keep the first trimmed selector and return a private copy" {
  let engine = @moon_adblock.compile("##.ad\n## .ad\n##.footer").unwrap()
  let page = make_page("https://news.test")
  let matches = @moon_adblock.cosmetics(engine, page).selectors
  assert_true(
    matches
    is [{ selector: ".ad", line: 1, }, { selector: ".footer", line: 3, }],
  )
  matches[0] = matches[1]
  matches.clear()
  assert_eq(@moon_adblock.cosmetics(engine, page).selectors.map(m => m.line), [
    1, 3,
  ])
}

///|
test "scoped hides merge before, between and after generic hides by earliest line" {
  let engine = @moon_adblock.compile(
    [
      "news.test##.first", "##.a", "news.test##.middle", "##.first", "##.b", "news.test##.a",
      "news.test##.last",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let css = @moon_adblock.cosmetics(engine, make_page("https://news.test"))
  assert_eq(css.selectors.map(m => (m.selector, m.line)), [
    (".first", 1),
    (".a", 2),
    (".middle", 3),
    (".b", 5),
    (".last", 7),
  ])
}

///|
test "exceptions trace the earliest eligible hide across both generic and domain rules" {
  let engine = @moon_adblock.compile(
    [
      "##.ad", "news.test##.both", "##.both", "#@#.ad", "#@#.both", "~other.test##.negative",
      "news.test##.local", "@@||news.test/private$generichide",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let open = @moon_adblock.explain_cosmetics(
    engine,
    make_page("https://news.test"),
  )
  assert_eq(open.active.map(m => m.line), [6, 7])
  assert_true(
    open.exempted
    is [
      { selector: ".ad", hide_line: Some(1), allow_line: 4, },
      { selector: ".both", hide_line: Some(2), allow_line: 5, },
    ],
  )
  let limited = @moon_adblock.explain_cosmetics(
    engine,
    make_page("https://news.test/private"),
  )
  assert_true(limited.active is [{ selector: ".local", line: 7, }])
  assert_true(
    limited.exempted
    is [
      { selector: ".ad", hide_line: None, allow_line: 4, },
      { selector: ".both", hide_line: Some(2), allow_line: 5, },
    ],
  )
}

///|
test "native CSS survives both compilers with exact text, order and earliest lines" {
  let css = [
    ".card:has(> [data-ad]):not(.pinned)", "section :is(.a, .b) + :where(aside, footer)",
    "#badge ~ [href^='https://a.test/#id']", "[title=\":remove()\"]", ".label\\:style",
    ".标记[data-emoji='😀']", "a[title=':ReMoVe()']", ".label\\:STYLE(x)", "div:REMOVE-more(x)",
    ".Ad:HAS(.X)", "span:if", "div:if1(x)",
  ]
  let rules = css.map(s => "##  " + s)
  rules.push("shop.test##" + css[0])
  rules.push("shop.test#@#.Card:has(> [data-ad]):not(.pinned)")
  rules.push("##  " + css[1])
  let text = rules.iter().join("\n")
  let report = @moon_adblock.compile_list(text)
  assert_true(report.complete)
  assert_eq(report.stats.duplicates, 1)
  let restored = @moon_adblock.Engine::from_bytes(report.engine.to_bytes()).unwrap()
  for engine in [@moon_adblock.compile(text).unwrap(), report.engine, restored] {
    let result = @moon_adblock.cosmetics(engine, make_page("https://shop.test"))
    assert_eq(result.selectors.map(s => s.selector), css)
    assert_eq(
      result.selectors.map(s => s.line),
      Array::makei(css.length(), i => i + 1),
    )
    assert_false(result.suppressed_by_policy)
    assert_eq(@moon_adblock.rule_count(engine), css.length() + 2)
    assert_eq(@moon_adblock.network_rule_count(engine), 0)
    assert_eq(@moon_adblock.cosmetic_rule_count(engine), css.length() + 2)
  }
}

///|
test "hiding and exceptions use exact selectors and longest matching scope" {
  let engine = @moon_adblock.compile(
    [
      "example.test,~shop.example.test,vip.shop.example.test##.offer", "##.offer",
      "##.Offer", "~example.test##.outside", "shop.example.test,~vip.shop.example.test#@#.offer",
      "##.offer > img", "#@#.global", "##.global", "vip.shop.example.test,example.test##.multi",
      "example.test,~shop.example.test,vip.shop.example.test##.nested",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let vip = make_page("https://a.vip.shop.example.test")
  let result = @moon_adblock.cosmetics(engine, vip)
  assert_eq(result.selectors.map(s => s.line), [1, 3, 6, 9, 10])
  assert_eq(selector_names(engine, "https://shop.example.test"), [
    ".Offer", ".offer > img", ".multi",
  ])
  assert_eq(selector_names(engine, "https://elsewhere.test"), [
    ".offer", ".Offer", ".outside", ".offer > img",
  ])
  assert_eq(selector_names(engine, "https://example.test"), [
    ".offer", ".Offer", ".offer > img", ".multi", ".nested",
  ])
}

///|
test "generichide preserves scoped hiding and all active selector exceptions" {
  let engine = @moon_adblock.compile(
    [
      "##.generic", "~elsewhere.test##.negative", "##.both", "shop.test##.both",
      "shop.test##.scoped", "shop.test##.excepted", "#@#.excepted", "@@||shop.test/private$generichide",
      "@@||shop.test/quiet$elemhide", "@@||shop.test/all$document", "@@||shop.test/open$genericblock",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let private_page = make_page("https://shop.test/private")
  let result = @moon_adblock.cosmetics(engine, private_page)
  assert_eq(result.policy.generichide_allow_line, Some(8))
  assert_false(result.suppressed_by_policy)
  assert_eq(result.selectors.map(s => s.line), [4, 5])
  let open = make_page("https://shop.test/open")
  assert_eq(@moon_adblock.cosmetics(engine, open).selectors.map(s => s.line), [
    1, 2, 3, 5,
  ])
  assert_eq(
    @moon_adblock.cosmetics_with_policy(engine, open, result.policy),
    result,
  )
  for path in ["quiet", "all"] {
    let p = make_page("https://shop.test/" + path)
    let hidden = @moon_adblock.cosmetics(engine, p)
    assert_true(hidden.suppressed_by_policy)
    assert_true(hidden.selectors.is_empty())
    assert_eq(
      @moon_adblock.cosmetics_with_policy(engine, open, hidden.policy),
      hidden,
    )
    let reset = @moon_adblock.cosmetics_with_policy(
      engine,
      p,
      @moon_adblock.PagePolicy::none(),
    )
    assert_eq(reset.selectors.length(), 4)
  }
}

///|
test "CSS evidence takes independent minima across buckets and retains standalone exceptions" {
  let engine = @moon_adblock.compile(
    [
      "test.example##.z", "test.example#@#.z", "test.example#@#.standalone", "shop.test.example#@#.a",
      "shop.test.example##.a", "test.example##.visible", "##.z", "#@#.z", "##.second",
      "shop.test.example##.z", "shop.test.example#@#.z", "##.visible", "elsewhere.test##.standalone",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let page = make_page("https://shop.test.example")
  let css = @moon_adblock.explain_cosmetics(engine, page)
  assert_true(
    css.active
    is [{ selector: ".visible", line: 6, }, { selector: ".second", line: 9, }],
  )
  assert_true(
    css.exempted
    is [
      { selector: ".z", hide_line: Some(1), allow_line: 2, },
      { selector: ".standalone", hide_line: None, allow_line: 3, },
      { selector: ".a", hide_line: Some(5), allow_line: 4, },
    ],
  )
  assert_true(Show::to_string(css.exempted[0]).contains("hide_line: Some(1)"))
  assert_true(Show::to_string(css).contains("allow_line: 3"))
  assert_eq(css.policy, @moon_adblock.PagePolicy::none())
  assert_false(css.suppressed_by_policy)
  assert_eq(@moon_adblock.cosmetics(engine, page).selectors, css.active)
}

///|
test "generichide filters the hide evidence but never the matching exceptions" {
  let engine = @moon_adblock.compile(
    [
      "##.generic", "~other.test##.both", "#@#.generic", "~other.test#@#.both", "example.org##.both",
      "shop.example.org##.both", "shop.example.org##.local", "@@||shop.example.org/private$generichide",
    ]
    .iter()
    .join("\n"),
  ).unwrap()
  let page = make_page("https://shop.example.org/private")
  let css = @moon_adblock.explain_cosmetics(engine, page)
  assert_eq(css.policy.generichide_allow_line, Some(8))
  assert_false(css.suppressed_by_policy)
  assert_true(css.active is [{ selector: ".local", line: 7, }])
  assert_true(
    css.exempted
    is [
      { selector: ".generic", hide_line: None, allow_line: 3, },
      { selector: ".both", hide_line: Some(5), allow_line: 4, },
    ],
  )
  let open = make_page("https://shop.example.org/")
  assert_eq(
    @moon_adblock.explain_cosmetics_with_policy(engine, open, css.policy),
    css,
  )
  let reset = @moon_adblock.explain_cosmetics_with_policy(
    engine,
    page,
    @moon_adblock.PagePolicy::none(),
  )
  assert_eq(reset, @moon_adblock.explain_cosmetics(engine, open))
  assert_eq(reset.exempted.map(e => e.hide_line), [Some(1), Some(2)])
}

///|
test "document and elemhide suppress active and exempted selectors together" {
  let engine = @moon_adblock.compile(
    "##.ad\n##.card\n#@#.card\n#@#.unused\n@@||shop.test/pay$document\n@@||shop.test/read$elemhide",
  ).unwrap()
  for
    (path, document, elemhide) in [
      ("pay", Some(5), None),
      ("read", None, Some(6)),
    ] {
    let page = make_page("https://shop.test/" + path)
    let css = @moon_adblock.explain_cosmetics(engine, page)
    assert_true(
      css is { active: [], exempted: [], suppressed_by_policy: true, .. },
    )
    assert_eq(css.policy.document_allow_line, document)
    assert_eq(css.policy.elemhide_allow_line, elemhide)
    let result = @moon_adblock.cosmetics_with_policy(engine, page, css.policy)
    assert_eq(result.policy, css.policy)
    assert_eq(result.selectors, css.active)
    assert_eq(result.suppressed_by_policy, css.suppressed_by_policy)
  }
}

///|
test "a three-layer exception excludes the child and re-includes its VIP subtree" {
  let engine = @moon_adblock.compile(
    "##.ad\nexample.org,~shop.example.org,vip.shop.example.org,other.test#@#.ad",
  ).unwrap()
  for
    host in [
      "example.org", "vip.shop.example.org", "a.vip.shop.example.org", "other.test",
    ] {
    let css = @moon_adblock.explain_cosmetics(
      engine,
      make_page("https://" + host),
    )
    assert_true(css.active.is_empty())
    assert_true(
      css.exempted is [{ selector: ".ad", hide_line: Some(1), allow_line: 2, }],
    )
  }
  for host in ["shop.example.org", "a.shop.example.org", "outside.test"] {
    let css = @moon_adblock.explain_cosmetics(
      engine,
      make_page("https://" + host),
    )
    assert_true(css.active is [{ selector: ".ad", line: 1, }])
    assert_true(css.exempted.is_empty())
  }
}

///|
test "selector diff ignores moved lines, preserves page order and uses each engine's lines" {
  let old = @moon_adblock.compile("##.same\none.test##.old\n##.shared").unwrap()
  let new = @moon_adblock.compile(
    "##.shared\n##.same\none.test##.new\n@@||two.test/hide$document",
  ).unwrap()
  let pages = [
    "https://two.test/hide#fragment", "https://skip.test", "https://one.test",
  ].map(make_page)
  let changes = @moon_adblock.compare_cosmetics(old, new, pages)
  assert_true(
    changes
    is [
      {
        page_url: "https://two.test/hide",
        added: [],
        removed: [
          { selector: ".same", line: 1, },
          { selector: ".shared", line: 3, },
        ],
      },
      {
        page_url: "https://one.test/",
        added: [{ selector: ".new", line: 3, }],
        removed: [{ selector: ".old", line: 2, }],
      },
    ],
  )
  assert_true(@moon_adblock.compare_cosmetics(old, old, pages).is_empty())
}

///|
test "procedural selectors, scriptlets, actions and extended separators never reach CSS" {
  let selectors = [
    "+js(stub)", "^script", "^responseheader(x-test)", "div:-abp-has(.x)", "div:HAS-TEXT(a)",
    ":is(a:remove())", "div{display:none}", "div:remove/**/()", "+Js(stub)", "p:-AbP-foo",
    "p:-eXT-foo", ".标记:ReMoVe \t(x)",
  ]
  for
    name in [
      "style", "remove", "remove-attr", "remove-class", "has-text", "matches-css",
      "matches-css-before", "matches-css-after", "matches-path", "matches-attr",
      "matches-prop", "matches-media", "min-text-length", "xpath", "upward", "watch-attr",
      "others", "if", "if-not", "contains", "nth-ancestor",
    ] {
    selectors.push("div:" + name + "(x)")
    selectors.push("div:" + name.to_upper() + "(x)")
  }
  let lines = []
  for selector in selectors {
    lines.push("##  " + selector)
    lines.push("site.test#@#" + selector)
  }
  for sep in ["#?#", "#@?#", "#$#", "#@$#", "#%#", "#@%#"] {
    lines.push("site.test" + sep + "body")
  }
  let text = lines.iter().join("\n")
  let diagnostics = @moon_adblock.compile(text).unwrap_err()
  assert_eq(diagnostics.length(), lines.length())
  for d in diagnostics {
    assert_true(d is { severity: Fatal, code: UnsupportedCosmetic, .. })
  }
  let report = @moon_adblock.compile_list(text)
  assert_eq(report.diagnostics, diagnostics)
  assert_eq(report.stats.unsupported, lines.length())
  assert_eq(report.stats.invalid, 0)
  assert_eq(report.stats.skipped_exceptions, selectors.length() + 3)
  assert_eq(@moon_adblock.rule_count(report.engine), 0)
  assert_true(
    @moon_adblock.cosmetics(report.engine, make_page("https://site.test")).selectors.is_empty(),
  )
}

///|
test "domain redefinitions, entity names and missing selectors report original columns" {
  let text = "  Shop.test,~SHOP.TEST##.one\n~shop.test,SHOP.test##.two"
  let diagnostics = @moon_adblock.compile(text).unwrap_err()
  assert_true(
    diagnostics
    is [
      { code: ConflictingOption, line: 1, column: 13, .. },
      { code: ConflictingOption, line: 2, column: 12, .. },
    ],
  )
  let report = @moon_adblock.compile_list(text)
  assert_true(report.complete)
  assert_true(
    report.diagnostics.all(d => {
      d is { severity: Warning, code: DomainRedefined, .. }
    }),
  )
  assert_eq(selector_names(report.engine, "https://shop.test"), [".two"])
  assert_eq(selector_names(report.engine, "https://other.test"), [".one"])
  for
    line in [
      "site.*##.x", "~site.*#@#.x", "probe$domain=brand.*", "@@probe$domain=shop.test|~brand.*",
    ] {
    assert_true(
      @moon_adblock.compile(line) is Err([{ code: UnsupportedDomain, .. }]),
    )
    let r = @moon_adblock.compile_list(line)
    assert_eq(r.stats.invalid, 0)
    assert_eq(r.stats.unsupported, 1)
  }
  for line in ["##", "site.test#@# \t", "##\u{3000}"] {
    assert_true(
      @moon_adblock.compile(line) is Err([{ code: InvalidTarget, .. }]),
    )
  }
  for line in ["bad..test##.x", "site.test,##.x", ",site.test##.x"] {
    assert_true(
      @moon_adblock.compile(line) is Err([{ code: InvalidDomain, .. }]),
    )
  }
}

///|
test "line accounting includes only successful unique regex and cosmetic rules" {
  let text = [
      "[Adblock Plus]", "! note", "", "/probe/", "@@/probe/", "/probe/", "||site.test^",
      "##.x", "##.x", "site.test#@#.x", "site.*#@#.x", "#@# ", "@@/[/", "!#if test",
      "site.test#@#.y", "!#endif", "@@bad$domain=x.*",
    ]
    .iter()
    .join("\n")
  let r = @moon_adblock.compile_list(text)
  let s = r.stats
  assert_eq(s.lines, 17)
  assert_eq(
    s.lines,
    s.blank +
    s.comments +
    s.headers +
    s.blocking +
    s.allowing +
    s.cosmetic_hiding +
    s.cosmetic_allowing +
    s.duplicates +
    s.unsupported +
    s.invalid,
  )
  assert_eq([s.blocking, s.allowing, s.cosmetic_hiding, s.cosmetic_allowing], [
    2, 1, 1, 1,
  ])
  assert_eq([s.duplicates, s.unsupported, s.invalid], [2, 5, 2])
  assert_eq([s.skipped_exceptions, s.regex_rules], [5, 2])
  assert_eq(@moon_adblock.rule_count(r.engine), 5)
}

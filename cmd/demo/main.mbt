///|
fn asset(
  host : String,
  kind : @adblock.ResourceType,
  page~ : String = "/",
) -> @adblock.Request {
  let suffixes = @adblock.SuffixTable::parse("uk\nco.uk")
  @adblock.request_from_url_with_psl(
    id="banner",
    url="https://" + host + "/assets/banner42.js",
    source_url="https://shop.co.uk" + page,
    resource=kind,
    suffixes,
  ).unwrap()
}

///|
fn party_and_masks() -> Unit {
  let pattern = "assets^ban*js|"
  let broad = @adblock.compile(pattern + "$~image,script,third-party").unwrap()
  let narrow = @adblock.compile(pattern + "$script,~image,third-party").unwrap()
  let cdn = asset("cdn.shop.co.uk", Script)
  let remote = asset("ads.other.co.uk", Script)
  let font = asset("ads.other.co.uk", Font)
  guard cdn.party is FirstParty &&
    remote.party is ThirdParty &&
    @adblock.decide(broad, cdn) is NoMatch &&
    @adblock.decide(narrow, remote) is Block &&
    @adblock.decide(broad, asset("ads.other.co.uk", Image)) is NoMatch &&
    @adblock.decide(broad, font) is Block &&
    @adblock.decide(narrow, font) is NoMatch else {
    abort("party or ordered resource mask changed")
  }
  println("1  CDN script NoMatch (first-party), ad script Block (third-party)")
  println("   Font with $~image,script Block, with $script,~image NoMatch")
}

///|
fn regex_exception(engine : @adblock.Engine, req : @adblock.Request) -> Unit {
  let ev = @adblock.explain(engine, req)
  guard ev
    is { decision: Allow, block_line: Some(block), allow_line: Some(allow), } &&
    block == 1 &&
    allow == 2 else {
    abort("missing regex exception evidence")
  }
  println(
    "2  banner42.js \{ev.decision} (regex line \{allow} overrides block line \{block})",
  )
}

///|
fn page_controls() -> Unit {
  let rules = [
      "banner42", "##.promo", "shop.co.uk##.local", "shop.co.uk##.account", "shop.co.uk#@#.account",
      "@@||shop.co.uk/pay?step=1|$document",
    ]
    .iter()
    .join("\n")
  let before = @adblock.compile(rules).unwrap()
  let after = @adblock.compile(
    rules + "\n@@||shop.co.uk/news?view=1|$generichide,genericblock",
  ).unwrap()
  let news = asset("ads.other.co.uk", Script, page="/news?view=1")
  let pay = asset("ads.other.co.uk", Script, page="/pay?step=1")
  let session = after.session(news.page())
  let checkout = after.session(pay.page())
  let css = session.explain_cosmetics()
  let changes = @adblock.compare_cosmetics(before, after, [
    session.page,
    checkout.page,
  ])
  guard session.policy.genericblock_allow_line == Some(7) &&
    session.policy.generichide_allow_line == Some(7) &&
    @adblock.decide(before, news) is Block &&
    session.decide(news) is NoMatch &&
    css.active is [{ selector: ".local", line: 3, }] &&
    css.exempted
    is [{ selector: ".account", hide_line: Some(4), allow_line: 5, }] &&
    changes is [{ removed: [{ selector: ".promo", .. }], added: [], .. }] &&
    checkout.explain(pay) is { decision: Allow, allow_line: Some(6), .. } &&
    checkout.cosmetics().suppressed_by_policy else {
    abort("unexpected page permissions or selector changes")
  }
  println("3  News PageSession Block -> NoMatch, removed .promo")
  for row in @adblock.format_cosmetic_explanation(css).split("\n") {
    println("   \{row}")
  }
  println("   Checkout Allow, hiding disabled by $document L6")
}

///|
fn replay(
  old : @adblock.Engine,
  block : String,
  req : @adblock.Request,
) -> Unit {
  let updated = @adblock.compile(block).unwrap()
  let diff = @adblock.compare(old, updated, [
    req,
    asset("cdn.shop.co.uk", Image),
  ])
  guard diff
    is [
      {
        id: "banner",
        before: { decision: Allow, .. },
        after: { decision: Block, .. },
      },
    ] else {
    abort("expected one regression after removing the exception")
  }
  let report = @adblock.compile_list(
    [
      "[Adblock Plus 2.0]", "! audit", "", block, block, "##.slot", "@@banner42$redirect=noop",
      "banner42$domain=bad..test",
    ]
    .iter()
    .join("\n"),
  )
  let s = report.stats
  let total = s.blank +
    s.comments +
    s.headers +
    s.blocking +
    s.allowing +
    s.cosmetic_hiding +
    s.cosmetic_allowing +
    s.duplicates +
    s.unsupported +
    s.invalid
  guard !report.complete &&
    s.skipped_exceptions == 1 &&
    s.lines == 8 &&
    s.lines == total &&
    s.duplicates == 1 &&
    s.invalid == 1 &&
    s.unsupported == 1 &&
    @adblock.rule_count(report.engine) == 2 else {
    abort("unexpected import partition")
  }
  println("4  Removed exception, \{diff[0].id} Allow -> Block")
  println(
    "   \{s.lines} lines, 2 active, 1 duplicate, 1 unsupported, 1 invalid, 3 metadata/blank",
  )
  println(
    "   complete=\{report.complete}, skipped_exceptions=\{s.skipped_exceptions}",
  )
}

///|
fn main {
  party_and_masks()
  let block = "||ads.other.co.uk^$script"
  let old = @adblock.compile(
    block + "\n@@/banner[0-9]+\\.js$/$script,match-case",
  ).unwrap()
  let req = asset("ads.other.co.uk", Script)
  regex_exception(old, req)
  page_controls()
  replay(old, block, req)
}

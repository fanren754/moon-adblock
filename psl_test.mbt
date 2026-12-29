///|
test "empty suffix markers are ignored and a leading dot is optional" {
  let psl = @moon_adblock.SuffixTable::parse(
    "!\n*.\n.\n!.\n*..\n*\n..\n.  comment",
  )
  assert_eq(psl.rule_count, 0)
  assert_eq(psl, @moon_adblock.SuffixTable::parse(""))
  assert_eq(
    @moon_adblock.SuffixTable::parse(".co.uk\nco.uk\n*..ck\n!.www.ck"),
    @moon_adblock.SuffixTable::parse("co.uk\n*.ck\n!www.ck"),
  )
}

///|
test "suffix table normalizes tokens and uses the longest applicable suffix" {
  let psl = @moon_adblock.SuffixTable::parse(
    "\u{feff}  // test table\r\n\r\n uk\tignored\r\nCO.UK  note\nco.uk\nio\n github.io\t// private\n*.ck\n!www.ck\n*",
  )
  assert_eq(psl.rule_count, 6)
  assert_eq(
    psl,
    @moon_adblock.SuffixTable::parse("uk\nco.uk\nio\ngithub.io\n*.ck\n!www.ck"),
  )
  for
    host in [
      "co.uk", "github.io", "uk", "com", "a.ck", "127.0.0.1", "bad..test", "",
    ] {
    assert_eq(psl.registrable_domain(host), None)
  }
  for
    (host, expected) in [
      ("example.com", "example.com"),
      ("a.b.EXAMPLE.com", "example.com"),
      ("x.alpha.co.uk", "alpha.co.uk"),
      ("alpha.co.uk", "alpha.co.uk"),
      ("user.github.io", "user.github.io"),
      ("pages.user.github.io", "user.github.io"),
      ("b.a.ck", "b.a.ck"),
      ("sub.b.a.ck", "b.a.ck"),
      ("www.ck", "www.ck"),
      ("a.b.www.ck", "www.ck"),
      ("example.unknown", "example.unknown"),
    ] {
    assert_eq(psl.registrable_domain(host), Some(expected))
  }
  let empty = @moon_adblock.SuffixTable::parse("")
  assert_eq(empty.registrable_domain("a.b.example"), Some("b.example"))
  assert_eq(empty.registrable_domain("user.github.io"), Some("github.io"))
}

///|
test "PSL exceptions outrank longer exact and wildcard matches" {
  for
    input in [
      "!www.ck\n*.ck\nshop.www.ck\n*.www.ck", "*.www.ck\nshop.www.ck\n*.ck\n!www.ck",
    ] {
    let psl = @moon_adblock.SuffixTable::parse(input)
    assert_eq(psl.registrable_domain("shop.www.ck"), Some("www.ck"))
    assert_eq(psl.registrable_domain("img.shop.www.ck"), Some("www.ck"))
    assert_eq(psl.registrable_domain("else.ck"), None)
  }
}

///|
test "PSL party derivation and the URL constructor agree on every request field" {
  let psl = @moon_adblock.SuffixTable::parse("co.uk\ngithub.io\n*.ck\n!www.ck")
  for
    (target, source, same) in [
      ("cdn.A.co.uk", "news.a.co.uk", true),
      ("cdn.a.co.uk", "b.co.uk", false),
      ("co.uk", "a.co.uk", false),
      ("co.uk", "CO.UK", true),
      ("co.uk", "github.io", false),
      ("one.github.io", "two.github.io", false),
      ("one.github.io", "a.one.github.io", true),
      ("a.www.ck", "b.www.ck", true),
      ("a.other.ck", "b.other.ck", false),
      ("cdn.site.test", "mail.site.test", true),
      ("10.0.0.1", "10.0.0.1", true),
      ("10.0.0.1", "10.0.0.2", false),
      ("10.0.0.1", "cdn.site.test", false),
      ("cdn.site.test", "10.0.0.1", false),
    ] {
    let url = "wss://" + target + ":8443/Asset?Key=1#part"
    let source_url = "https://" + source + "?Page=2#node"
    let expected : @moon_adblock.Party = if same {
      FirstParty
    } else {
      ThirdParty
    }
    assert_eq(@moon_adblock.derive_party(url~, source_url~, psl), Ok(expected))
    let explicit = @moon_adblock.request_from_url(
      id="id",
      url~,
      source_url~,
      resource=WebSocket,
      party=expected,
    )
    assert_eq(
      @moon_adblock.request_from_url_with_psl(
        id="id",
        url~,
        source_url~,
        resource=WebSocket,
        psl,
      ),
      explicit,
    )
  }
}

///|
priv struct CallerSuffix {
  calls : Array[String]
}

///|
impl @moon_adblock.PublicSuffix for CallerSuffix with fn registrable_domain(
  self,
  host,
) {
  self.calls.push(host)
  match host {
    "assets.tenant.test" | "www.tenant.test" => Some("tenant.test")
    _ => None
  }
}

///|
test "caller strategies see lowercase DNS only and None never equates distinct hosts" {
  let strategy : CallerSuffix = { calls: [], }
  for
    (url, source_url) in [
      ("https://Same.Test", "http://same.test:123"),
      ("http://10.0.0.1", "https://10.0.0.2"),
      ("https://tenant.test", "http://10.0.0.1"),
    ] {
    assert_true(
      @moon_adblock.derive_party(url~, source_url~, strategy) is Ok(_),
    )
  }
  assert_true(strategy.calls.is_empty())
  let req = @moon_adblock.request_from_url_with_psl(
    id="x",
    url="https://Assets.Tenant.Test",
    source_url="http://WWW.Tenant.Test",
    resource=WebBundle,
    strategy,
  ).unwrap()
  assert_true(req.party is FirstParty)
  assert_eq(strategy.calls, ["assets.tenant.test", "www.tenant.test"])
  for source_url in ["https://unknown.test", "https://www.tenant.test"] {
    assert_true(
      @moon_adblock.derive_party(
        url="https://other.test",
        source_url~,
        strategy,
      )
      is Ok(ThirdParty),
    )
  }
}

///|
test "PSL validation errors take precedence over domain lookups" {
  let strategy : CallerSuffix = { calls: [], }
  let good = "https://valid.test"
  let bad = "https://invalid.test:0"
  assert_true(
    @moon_adblock.derive_party(url=bad, source_url=bad, strategy)
    is Err(InvalidUrl),
  )
  assert_true(
    @moon_adblock.derive_party(url=good, source_url=bad, strategy)
    is Err(InvalidSourceUrl),
  )
  for
    (id, url, source_url) in [
      ("", bad, bad),
      ("id", bad, good),
      ("a\nb", good, good),
      ("id", good, bad),
    ] {
    assert_eq(
      @moon_adblock.request_from_url_with_psl(
        id~,
        url~,
        source_url~,
        resource=Other,
        strategy,
      ),
      @moon_adblock.request_from_url(
        id~,
        url~,
        source_url~,
        resource=Other,
        party=FirstParty,
      ),
    )
  }
  assert_true(strategy.calls.is_empty())
}

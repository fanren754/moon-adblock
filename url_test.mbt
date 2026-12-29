///|
test "URLs retain case, query and port while DNS keys are normalized" {
  let r = @moon_adblock.request_from_url(
    id="raw",
    url="WSS://CDN.Example.Net:8443/Path?A=%2F#foo",
    source_url="https://Shop.Example.org?Q=1#tab",
    resource=Script,
    party=FirstParty,
  ).unwrap()
  assert_eq(r.url, "WSS://CDN.Example.Net:8443/Path?A=%2F")
  assert_eq(r.path, "/Path?A=%2F")
  assert_eq(r.host, "cdn.example.net")
  assert_eq(r.source_url, "https://Shop.Example.org/?Q=1")
  assert_eq(r.source, "shop.example.org")
  assert_true(r.party is FirstParty)
  let ip = @moon_adblock.request_from_url(
    id="ip",
    url="http://127.0.0.1:8080",
    source_url="ws://10.0.0.1",
    resource=Other,
    party=ThirdParty,
  ).unwrap()
  assert_eq(ip.url, "http://127.0.0.1:8080/")
  assert_eq(ip.source_url, "ws://10.0.0.1/")
  assert_eq(sample(path="/LOGIN?Ab").url, "https://cdn.example.net/LOGIN?Ab")
}

///|
test "raw target and page validation are independent" {
  let ok = "https://valid.test/"
  for
    invalid in [
      "", "https:///path", "file://a.org", "http://alice@a.org/", "https://a.org:65536",
      "https://a.org:0", "http://a.org:00000", "https://a.org:8x", "http://a.org:",
      "http://a.org:1:2", "http://a.org\\b", "http://a.org/a b", "http://256.1.1.1/",
      "http://1.2.3/", "https://01.2.3.4", "http://[::1]/", "https://a.org/\nother",
    ] {
    assert_true(
      @moon_adblock.request_from_url(
        id="x",
        url=invalid,
        source_url=ok,
        resource=Other,
        party=FirstParty,
      )
      is Err(InvalidUrl),
    )
    assert_true(
      @moon_adblock.request_from_url(
        id="x",
        url=ok,
        source_url=invalid,
        resource=Other,
        party=FirstParty,
      )
      is Err(InvalidSourceUrl),
    )
  }
  assert_true(
    @moon_adblock.request_from_url(
      id=" ",
      url=ok,
      source_url=ok,
      resource=Other,
      party=FirstParty,
    )
    is Err(EmptyId),
  )
}

///|
test "decimal ports include both endpoints and preserve leading zeros" {
  for port in ["1", "080", "65535"] {
    let url = "http://port.test:" + port
    let req = @moon_adblock.request_from_url(
      id="p",
      url~,
      source_url=url,
      resource=Other,
      party=FirstParty,
    ).unwrap()
    assert_eq(req.url, url + "/")
    assert_eq(req.source_url, url + "/")
  }
}

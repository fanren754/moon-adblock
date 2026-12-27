///|
test "DNS label boundaries agree with literal dot suffixes" {
  for domain in ["a.org", "shop.example.org", "xn--fsq.com", "a-b.co.uk"] {
    for prefix in ["", "x.", "a.b.", "not", "x-", "a.b"] {
      for suffix in ["", ".other.org"] {
        let host = prefix + domain + suffix
        let expected = host == domain || host.has_suffix("." + domain)
        assert_eq(domain_matches(host, domain), expected)
      }
    }
    assert_false(domain_matches("x.y", domain))
  }
}

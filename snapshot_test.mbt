///|
fn reload(engine : @moon_adblock.Engine) -> @moon_adblock.Engine raise {
  let first = engine.to_bytes()
  let restored = @moon_adblock.Engine::from_bytes(first).unwrap()
  assert_eq(first, restored.to_bytes())
  assert_eq(
    @moon_adblock.network_rule_count(restored),
    @moon_adblock.network_rule_count(engine),
  )
  assert_eq(
    @moon_adblock.cosmetic_rule_count(restored),
    @moon_adblock.cosmetic_rule_count(engine),
  )
  restored
}

///|
test "MADB v1 golden bytes are identical on every backend" {
  let empty = @moon_adblock.compile("").unwrap()
  assert_eq(
    empty.to_bytes(),
    b"MADB\x00\x01\x00\x00\x4a\xb0\xf7\xb7\x00\x00\x00",
  )
  assert_eq(@moon_adblock.rule_count(reload(empty)), 0)
  let engine = @moon_adblock.compile("x$script\n##.é").unwrap()
  assert_eq(
    engine.to_bytes(),
    b"MADB\x00\x01\x00\x00\xba\xb1\x6f\xf4\x02\x01x\x03.\xc3\xa9\x01\x01\x00\x01\x01\x00\x00\x00\x01\x02\x00\x02\x00",
  )
  assert_eq(
    reload(engine).to_bytes(),
    @moon_adblock.compile("x$script\r\n##.é").unwrap().to_bytes(),
  )
}

///|
test "round trip preserves evidence, ordered options, policies and scoped selector exceptions" {
  let text = [
      "! preserved gap", "||CDN.Example.net/ban*^$~image,script,third-party", "@@/Banner[0-9]+\\.js$/$match-case,domain=example.org|~pay.example.org",
      "|https://cdn.example.net/a*b|$~third-party", "/ad[s]?/", "@@||news.example.org^$genericblock,generichide",
      "@@||pay.example.org^$document", "@@||mail.example.org^$elemhide", "##.ad",
      "example.org,news.example.org##.内容😀", "shop.example.org#@#.ad", "~shop.example.org##.extra",
      "#@#.extra", "##.重复", "##.重复",
    ]
    .iter()
    .join("\n")
  let original = @moon_adblock.compile(text).unwrap()
  let engine = reload(original)
  for
    source in [
      "shop.example.org", "news.example.org", "pay.example.org", "mail.example.org",
      "other.test",
    ] {
    let page = @moon_adblock.page(url="https://" + source).unwrap()
    assert_eq(
      @moon_adblock.page_policy(engine, page),
      @moon_adblock.page_policy(original, page),
    )
    assert_eq(
      @moon_adblock.cosmetics(engine, page),
      @moon_adblock.cosmetics(original, page),
    )
    for path in ["/Banner42.js", "/banner42.js", "/ADS", "/axb"] {
      for kind in [@moon_adblock.ResourceType::Script, Image, Font, Document] {
        for party in [@moon_adblock.Party::ThirdParty, FirstParty] {
          let req = sample(source~, path~, party~, kind~)
          assert_eq(
            @moon_adblock.explain(engine, req),
            @moon_adblock.explain(original, req),
          )
        }
      }
    }
  }
  assert_true(
    @moon_adblock.explain(engine, sample(path="/Banner42.js"))
    is { decision: Allow, block_line: Some(2), allow_line: Some(3), },
  )
  assert_true(
    @moon_adblock.decide(engine, sample(path="/banner42.js")) is Block,
  )
}

///|
test "subscription-only forms, shared domains and sorted path buckets survive reload" {
  let lines = [
    "x$script,~script", "a|b", "$domain=~org|org", "org,net##.same", "test#@#.same",
  ]
  for i in 0..<150 {
    lines.push("||cdn.example.net/P\{149-i}*$match-case")
  }
  let report = @moon_adblock.compile_list(lines.iter().join("\n"))
  assert_true(report.complete)
  let engine = reload(report.engine)
  for path in ["/P120", "/p120", "/P2", "/x"] {
    let req = sample(path~, source="other.test")
    assert_eq(
      @moon_adblock.explain(engine, req),
      @moon_adblock.explain(report.engine, req),
    )
  }
  assert_true(
    @moon_adblock.decide(engine, sample(path="/x", source="other.test"))
    is NoMatch,
  )
}

///|
fn expect_snapshot_error(
  data : Bytes,
  expected : @moon_adblock.SnapshotError,
) -> Unit raise {
  match @moon_adblock.Engine::from_bytes(data) {
    Ok(_) => fail("unexpectedly accepted \{data.length()} bytes")
    Err(actual) => assert_eq(actual, expected)
  }
}

///|
test "every proper prefix, header fields and a flipped payload bit" {
  assert_eq(
    Show::to_string(@moon_adblock.SnapshotError::ChecksumMismatch),
    "ChecksumMismatch",
  )
  let bytes = @moon_adblock.compile(
      "||example.net^$script\n@@/ad[0-9]+/\n##.slot",
    )
    .unwrap()
    .to_bytes()
  for end in 0..<bytes.length() {
    expect_snapshot_error(
      bytes[:end].to_owned(),
      if end < 12 {
        Truncated
      } else {
        ChecksumMismatch
      },
    )
  }
  fn flip(i : Int32) -> Bytes {
    Bytes::makei(bytes.length(), j => {
      if i == j {
        bytes[j] ^ 1
      } else {
        bytes[j]
      }
    })
  }
  expect_snapshot_error(flip(0), InvalidMagic)
  expect_snapshot_error(flip(5), UnsupportedVersion)
  expect_snapshot_error(flip(6), CorruptPayload)
  expect_snapshot_error(flip(8), ChecksumMismatch)
  expect_snapshot_error(flip(14), ChecksumMismatch)
}

///|
/// Independently checksum synthetic payloads so the structural checks run.
fn framed(payload : Bytes) -> Bytes {
  let mut h = 0x811c9dc5U
  for b in payload {
    h = (h ^ b.to_uint()) * 0x01000193U
  }
  b"MADB\x00\x01\x00\x00" +
  Bytes::from_array([
    (h >> 24).to_byte(),
    (h >> 16).to_byte(),
    (h >> 8).to_byte(),
    h.to_byte(),
  ]) +
  payload
}

///|
test "noncanonical varints, overflow, impossible counts, invalid UTF-8 and trailing data" {
  for
    bad in [
      b"\x80\x00", b"\xff\xff\xff\xff\x08", b"\x80\x80\x80\x80\x80\x00", b"\xff\xff\xff\xff\x07",
      b"\x00\xff\xff\xff\xff\x07", b"\x01\x00\x00\x00", b"\x01\x01\xff\x00\x00",
      b"\x01\x03\xed\xa0\x80\x00\x00", b"\x02\x01x\x01x\x00\x00", b"\x01\x01x\x00\x00",
      b"\x00\x00\x00\x01",
    ] {
    expect_snapshot_error(framed(bad), CorruptPayload)
  }
  for short in [b"", b"\x80", b"\x01\x04a", b"\x00\x01\x01", b"\x00\x00\x01"] {
    expect_snapshot_error(framed(short), Truncated)
  }
}

///|
test "valid checksum cannot forge indices, tags, line numbers, masks or index hints" {
  let pool = b"\x01\x01x"
  for
    bad in [
      b"\x01\x01\x00\x01\x02\x00\x00\x00\x00", // unknown index
       b"\x01\x01\xc0\x01\x01\x00\x00\x00\x00", // party
       b"\x01\x00\x00\x01\x01\x00\x00\x00\x00", // zero line
       b"\x01\x01\x00\x80\x80\x10\x01\x00\x00\x00\x00", // mask bit 18
       b"\x01\x01\x20\x01\x01\x01\x00\x00\x00", // forged host
       b"\x01\x01\x00\x01\x01\x00\x01\x00\x00", // forged prefix
       b"\x01\x01\x38\x01\x01\x00\x00\x00\x00", // regex with right anchor flag
       b"\x01\x01\x02\x01\x01\x00\x00\x00\x00", // inconsistent specificity
       b"\x01\x01\x00\x01\x01\x00\x00\x00\x01\x01\x00\x01\x00", // shared line
       b"\x00\x01\x01\x04\x01\x00", // unknown CSS flag
       b"\x00\x01\x01\x00\x01\x01\x01\x02", // domain sign
       b"\x00\x01\x01\x02\x01\x02\x01\x00\x01\x01", // duplicate domain
       b"\x00\x01\x01\x00\x00\x00", // empty selector
    ] {
    expect_snapshot_error(framed(pool + bad), CorruptPayload)
  }
  expect_snapshot_error(
    framed(b"\x01\x03a.b\x01\x01\x20\x01\x01\x01\x00\x00\x00"),
    CorruptPayload,
  )
  expect_snapshot_error(
    framed(b"\x01\x02.x\x00\x01\x01\x02\x01\x01\x01\x00"),
    CorruptPayload,
  )
  expect_snapshot_error(
    framed(b"\x01\x06+js(x)\x00\x01\x01\x00\x01\x00"),
    CorruptPayload,
  )
  for
    payload in [
      b"\x01\x06+Js(x)\x00\x01\x01\x00\x01\x00", // mixed-case scriptlet
       b"\x01\x03A.b\x00\x01\x01\x02\x01\x01\x01\x00", // uppercase scope
       b"\x01\x01Z\x01\x01\x00\x01\x01\x00\x00\x00\x00", // insensitive body
       b"\x01\x02a^\x01\x01\x08\x01\x01\x00\x00\x00\x00", // right-anchored separator
       b"\x03\x05A.B/X\x03a.b\x02/X\x01\x01\x24\x01\x01\x02\x03\x00\x00", // noncanonical hint
    ] {
    expect_snapshot_error(framed(payload), CorruptPayload)
  }
}

///|
test "regex source always goes through the syntax and expansion budgets" {
  expect_snapshot_error(
    framed(
      b"\x01\x81\x10" +
      b"a".repeat(2049) +
      b"\x01\x01\x30\x01\x01\x00\x00\x00\x00",
    ),
    InvalidRegex,
  )
  for
    body in [
      b"(?=a)", b"(a)\\1", b"(?i:abc)", b"a{513}", b"(a{512}){512}", b"[", b"[z-a]",
      b"\x00",
    ] {
    let pool = b"\x01" + Bytes::from_array([body.length().to_byte()]) + body
    expect_snapshot_error(
      framed(pool + b"\x01\x01\x30\x01\x01\x00\x00\x00\x00"),
      InvalidRegex,
    )
  }
}

///|
/// Repeat one record with increasing physical lines and a shared pool entry.
fn repeated_records(count : Int32, fields : Bytes) -> Bytes {
  let records = @buffer.Buffer()
  records.write_leb128(count.reinterpret_as_uint())
  for i in 0..<count {
    records.write_leb128((i + 1).reinterpret_as_uint())
    records.write_bytesview(fields)
  }
  records.to_bytes()
}

///|
test "regex expansion budget counts every use of the same valid pattern" {
  // Each group costs 512 (508 copies, two parentheses, two quantifiers).
  // The outer {0} keeps the compiled VM tiny without discounting the precheck.
  let body = b"(?:a{508}){0}".repeat(8)
  let pool = b"\x01" + Bytes::from_array([body.length().to_byte()]) + body
  fn snapshot(n : Int32) -> Bytes {
    framed(pool + repeated_records(n, b"\x30\x01\x01\x00\x00\x00") + b"\x00")
  }
  let engine = @moon_adblock.Engine::from_bytes(snapshot(256)).unwrap()
  assert_eq(@moon_adblock.network_rule_count(engine), 256)
  expect_snapshot_error(snapshot(257), InvalidRegex)
}

///|
test "expanded references accept exactly 2^26 UTF-16 units and reject the next use" {
  // One 2^16-unit selector, zero network rules, five bytes per CSS rule at most.
  let pool = b"\x01\x80\x80\x04" + b"x".repeat(65536) + b"\x00"
  fn snapshot(n : Int32) -> Bytes {
    framed(pool + repeated_records(n, b"\x00\x01\x00"))
  }
  let engine = @moon_adblock.Engine::from_bytes(snapshot(1024)).unwrap()
  assert_eq(@moon_adblock.cosmetic_rule_count(engine), 1024)
  expect_snapshot_error(snapshot(1025), CorruptPayload)
}

///|
test "a maximum-length regex and the largest valid line do not overflow the reader" {
  let record = b"\x01\xff\xff\xff\xff\x07\x30\x01\x01\x00\x00\x00\x00"
  let bytes = framed(b"\x01\x80\x10" + b"a".repeat(2048) + record)
  assert_eq(@moon_adblock.Engine::from_bytes(bytes).unwrap().to_bytes(), bytes)
  expect_snapshot_error(
    framed(b"\x01\x80\x10" + b"|".repeat(2048) + record),
    InvalidRegex,
  )
  assert_true(
    @moon_adblock.compile("/" + "a|".repeat(129) + "z/")
    is Err([{ code: RegexTooComplex, .. }]),
  )
  let edge = @moon_adblock.compile("/" + "a|".repeat(128) + "[|]\\|/").unwrap()
  ignore(reload(edge))
}

///|
test "checksum-correct byte mutations either fail or round-trip canonically" {
  let bytes = @moon_adblock.compile(
      "||cdn.example.net/x$script,domain=example.org\n@@/ad[0-9]+/\nexample.org##.slot",
    )
    .unwrap()
    .to_bytes()
  let payload = bytes[12:]
  for i in 0..<payload.length() {
    for bit in 0..<8 {
      let mutated = framed(
        Bytes::makei(payload.length(), j => {
          if i == j {
            payload[j] ^ (1 << bit).to_byte()
          } else {
            payload[j]
          }
        }),
      )
      if @moon_adblock.Engine::from_bytes(mutated) is Ok(engine) {
        assert_eq(engine.to_bytes(), mutated)
      }
    }
  }
}

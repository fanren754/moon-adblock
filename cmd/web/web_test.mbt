///|
fn play(
  old~ : String = "",
  new~ : String = "",
  url~ : String = "https://cdn.other.co.uk/login.js",
  page~ : String = "https://shop.co.uk/checkout",
  resource~ : String = "Script",
  party~ : String = "auto",
  psl~ : String = "uk\nco.uk",
  strict~ : Bool = false,
  iframe? : String,
  iframe_party? : String,
) -> Json raise {
  let data : Json = {
    "old_rules": Json(old),
    "new_rules": Json(new),
    "url": Json(url),
    "source_url": Json(page),
    "resource": Json(resource),
    "party_mode": Json(party),
    "psl_rules": Json(psl),
    "strict_mode": Json(strict),
  }
  if data is Object(fields) {
    if iframe is Some(url) {
      fields["iframe_url"] = Json(url)
    }
    if iframe_party is Some(mode) {
      fields["iframe_party_mode"] = Json(mode)
    }
  }
  @json.parse(@web.evaluate_playground(data.stringify()))
}

///|
test "omitted and blank iframe URLs keep the original top-level replay" {
  let old = "login$third-party\n##.banner"
  let original = play(old~)
  assert_true(original is { "ok": true, "iframe": Null, .. })
  for iframe in ["", " \t\n\u{3000}"] {
    assert_eq(play(old~, iframe~, iframe_party="unused"), original)
  }
}

///|
test "iframe sessions combine parent and child directives for diffs and MADB replay" {
  let iframe = "https://embed.other.co.uk/widget"
  let old = "login$script,~third-party\n##.banner\nembed.other.co.uk##.note\nembed.other.co.uk#@#.note"
  let new = old +
    "\n@@||shop.co.uk^$genericblock\n@@||embed.other.co.uk^$generichide,third-party,domain=shop.co.uk"
  let result = play(old~, new~, iframe~)
  assert_true(
    result
    is {
      "ok": true,
      "resolved_party": "FirstParty",
      "iframe": {
        "url": "https://embed.other.co.uk/widget",
        "resolved_party": "ThirdParty",
        "parent_policy_before": { "genericblock": Null, .. },
        "parent_policy_after": { "genericblock": 5, "generichide": Null, .. },
        "child_own_policy_before": { "generichide": Null, .. },
        "child_own_policy_after": { "generichide": 6, "genericblock": Null, .. },
        ..
      },
      "page_policy_before": { "generichide": Null, "genericblock": Null, .. },
      "page_policy_after": { "generichide": 6, "genericblock": 5, .. },
      "before_evidence": { "decision": "Block", "block_line": 1, .. },
      "after_evidence": { "decision": "NoMatch", .. },
      "cosmetics_before": { "active": [{ "line": 2, .. }], .. },
      "cosmetics_after": {
        "active": [],
        "exempted": [
          { "selector": ".note", "hide_line": 3, "allow_line": 4, .. },
        ],
        ..
      },
      "decision_changed": true,
      "cosmetic_changed": true,
      "network_changes_text": "request: Block (block L1) -> NoMatch",
      "cosmetic_changes_text": "https://embed.other.co.uk/widget\n  - L2 .banner",
      "snapshot": {
        "roundtrip_ok": true,
        "evidence_identical": true,
        "cosmetics_identical": true,
        ..
      },
      ..
    },
  )
  assert_eq(play(old~, new~, iframe~, iframe_party="auto"), result)
  assert_true(
    play(old=new, new=old, iframe~)
    is {
      "network_changes_text": "request: NoMatch -> Block (block L1)",
      "cosmetic_changes_text": "https://embed.other.co.uk/widget\n  + L2 .banner",
      ..
    },
  )
}

///|
test "an inherited policy can suppress changes in both revisions" {
  let old = "@@||shop.co.uk^$genericblock,generichide"
  let new = "login$script\n##.ad\n" + old
  assert_true(
    play(old~, new~, iframe="https://embed.other.co.uk/widget")
    is {
      "page_policy_before": { "genericblock": 1, "generichide": 1, .. },
      "page_policy_after": { "genericblock": 3, "generichide": 3, .. },
      "decision_changed": false,
      "cosmetic_changed": false,
      "network_changes_text": "No decision changes.",
      "cosmetic_changes_text": "No cosmetic changes.",
      "snapshot": { "roundtrip_ok": true, .. },
      ..
    },
  )
}

///|
test "iframe party overrides are independent and merged policy keeps the earliest line" {
  let iframe = "https://embed.other.co.uk/widget"
  let new = "@@||embed.other.co.uk^$generichide,third-party\n@@||shop.co.uk^$generichide"
  assert_true(
    play(new~, iframe~, iframe_party="first", party="third")
    is {
      "resolved_party": "ThirdParty",
      "iframe": {
        "resolved_party": "FirstParty",
        "child_own_policy_after": { "generichide": Null, .. },
        ..
      },
      "page_policy_after": { "generichide": 2, .. },
      ..
    },
  )
  assert_true(
    play(new~, iframe~, psl="uk", iframe_party="third")
    is {
      "resolved_party": "FirstParty",
      "iframe": {
        "resolved_party": "ThirdParty",
        "parent_policy_after": { "generichide": 2, .. },
        ..
      },
      "page_policy_after": { "generichide": 1, .. },
      ..
    },
  )
  assert_true(
    play(iframe~, psl="uk")
    is { "iframe": { "resolved_party": "FirstParty", .. }, .. },
  )
}

///|
test "iframe errors identify the parent, child, party or request" {
  let iframe = "https://embed.other.co.uk/widget"
  assert_true(
    play(iframe~, page="bad")
    is { "ok": false, "error": "InvalidSourceUrl", .. },
  )
  assert_true(
    play(iframe="file:///tmp")
    is { "ok": false, "error": "InvalidIframeUrl", .. },
  )
  assert_true(
    play(iframe~, iframe_party="guess")
    is { "ok": false, "error": "Invalid iframe_party_mode", .. },
  )
  assert_true(
    play(iframe~, url="bad") is { "ok": false, "error": "InvalidUrl", .. },
  )
}

///|
test "removed exception retains both original lines" {
  let block = "||cdn.other.co.uk^$script,third-party"
  let result = play(old=block + "\n@@login.js", new=block, strict=true)
  assert_true(
    result
    is {
      "ok": true,
      "error": Null,
      "resolved_party": "ThirdParty",
      "before_evidence": {
        "decision": "Allow",
        "block_line": 1,
        "allow_line": 2,
        ..
      },
      "after_evidence": {
        "decision": "Block",
        "block_line": 1,
        "allow_line": Null,
        ..
      },
      "decision_changed": true,
      "cosmetic_changed": false,
      "network_changes_text": "request: Allow (block L1, allow L2) -> Block (block L1)",
      ..
    },
  )
}

///|
test "invalid JSON and bad inputs return structured errors" {
  for input in ["{", "{}", "null", "{\"url\":1,\"url\":2}"] {
    let result = @json.parse(@web.evaluate_playground(input))
    assert_true(result is { "ok": false, "error": String(_), .. })
  }
  assert_true(
    play(resource="bogus") is { "ok": false, "error": "Invalid resource", .. },
  )
  assert_true(
    play(party="guess") is { "ok": false, "error": "Invalid party_mode", .. },
  )
}

///|
test "target and page validation remain distinct" {
  assert_true(play(url="bad") is { "ok": false, "error": "InvalidUrl", .. })
  assert_true(
    play(page="file:///tmp", party="third")
    is { "ok": false, "error": "InvalidSourceUrl", .. },
  )
}

///|
test "strict failures on either side prevent replay and preserve carets" {
  let bad = "login\n@@login$redirect=noop"
  let result = play(new=bad, strict=true)
  assert_true(
    result
    is {
      "ok": false,
      "error": "Strict compilation failed",
      "old_compile": { "complete": true, .. },
      "new_compile": {
        "complete": false,
        "rule_count": 0,
        "diagnostics": [
          {
            "severity": "Fatal",
            "code": "UnsupportedAction",
            "line": 2,
            "column": 9,
            ..
          },
        ],
        "report_text": String(report),
        ..
      },
      ..
    } &&
    report.contains("^"),
  )
  let header = "[Adblock Plus 2.0]"
  assert_true(
    play(old=header, strict=true)
    is {
      "ok": false,
      "old_compile": {
        "complete": false,
        "diagnostics": [{ "code": "UnsupportedRule", .. }],
        ..
      },
      ..
    },
  )
  assert_true(
    play(old=header)
    is { "ok": true, "old_compile": { "complete": true, .. }, .. },
  )
}

///|
test "caller suffix table and explicit party drive ordered masks" {
  let old = "login$~image,script,third-party"
  let new = "login$script,~image,third-party"
  assert_true(
    play(old~, new~, resource="font")
    is {
      "resolved_party": "ThirdParty",
      "before_evidence": { "decision": "Block", .. },
      "after_evidence": { "decision": "NoMatch", .. },
      ..
    },
  )
  assert_true(
    play(old~, psl="uk")
    is {
      "resolved_party": "FirstParty",
      "before_evidence": { "decision": "NoMatch", .. },
      ..
    },
  )
  assert_true(
    play(old~, party="first") is { "resolved_party": "FirstParty", .. },
  )
  assert_true(
    play(old~, party="third", psl="") is { "resolved_party": "ThirdParty", .. },
  )
}

///|
test "page directive filters generic hiding while preserving exemption provenance" {
  let new = "@@||shop.co.uk^$generichide\n##.ad\nshop.co.uk##.local\nshop.co.uk##.account\nshop.co.uk#@#.account"
  let result = play(old="##.ad", new~)
  assert_true(
    result
    is {
      "page_policy_before": { "generichide": Null, .. },
      "page_policy_after": {
        "document": Null,
        "elemhide": Null,
        "generichide": 1,
        "genericblock": Null,
        ..
      },
      "cosmetics_after": {
        "suppressed_by_policy": false,
        "active": [{ "selector": ".local", "line": 3, .. }],
        "exempted": [
          { "selector": ".account", "hide_line": 4, "allow_line": 5, .. },
        ],
        "formatted_text": String(text),
        ..
      },
      "cosmetic_changed": true,
      "cosmetic_changes_text": String(diff),
      ..
    } &&
    text.contains("Exempted .account (hide L4 -> allow L5)") &&
    diff.contains("- L1 .ad"),
  )
  assert_true(
    play(new="#@#.standalone")
    is {
      "cosmetics_after": {
        "exempted": [{ "hide_line": Null, "allow_line": 1, .. }],
        ..
      },
      ..
    },
  )
}

///|
test "document policy suppresses CSS but cannot allow a navigation" {
  let new = "@@||shop.co.uk^$document\nlogin$document\n##.banner"
  assert_true(
    play(new~, resource="Document")
    is {
      "page_policy_after": { "document": 1, .. },
      "after_evidence": { "decision": "Block", "block_line": 2, .. },
      "cosmetics_after": {
        "suppressed_by_policy": true,
        "active": [],
        "exempted": [],
        ..
      },
      ..
    },
  )
}

///|
test "partial audit partitions lines and keeps skipped exceptions visible" {
  let new = "[Adblock Plus]\n! test\n\n/login/\n@@safe\n##.ad\n#@#.ad\n##.ad\n@@login$unknown\nfoo$domain=bad..test"
  assert_true(
    play(new~)
    is {
      "ok": true,
      "after_evidence": { "decision": "Block", .. },
      "new_compile": {
        "complete": false,
        "rule_count": 4,
        "network_rule_count": 2,
        "cosmetic_rule_count": 2,
        "stats": {
          "lines": 10,
          "blank": 1,
          "comments": 1,
          "headers": 1,
          "blocking": 1,
          "allowing": 1,
          "cosmetic_hiding": 1,
          "cosmetic_allowing": 1,
          "duplicates": 1,
          "unsupported": 1,
          "invalid": 1,
          "regex_rules": 1,
          "skipped_exceptions": 1,
          ..
        },
        "report_text": String(text),
        ..
      },
      ..
    } &&
    text.contains("WARNING: Skipped exceptions") &&
    text.contains("^"),
  )
}

///|
test "MADB header, bytes and both replays come from the candidate" {
  assert_eq(@web.version(), "0.2.2")
  for new in ["", "login\n##.ad\nshop.co.uk#@#.ad\n##.local"] {
    let result = play(new~)
    assert_true(
      result
      is {
        "snapshot": {
          "bytes_length": Number(size, ..),
          "header_hex": String(header),
          "roundtrip_ok": true,
          "bytes_identical": true,
          "evidence_identical": true,
          "cosmetics_identical": true,
          ..
        },
        ..
      } &&
      header.has_prefix("4d 41 44 42 00 01 00 00 ") &&
      header.length() == 35 &&
      (if new.is_empty() { size == 15 } else { size > 15 }),
    )
  }
}

///|
test "snapshot inspector accepts spaced mixed case and forwards real MADB errors" {
  let result = play(new="login\n##.ad\nshop.co.uk#@#.ad")
  guard result
    is {
      "snapshot": { "bytes_hex": String(hex), "header_hex": String(header), .. },
      ..
    } else {
    fail("missing snapshot")
  }
  assert_eq(hex, hex.to_lower())
  let spaced = " 4\tD\n\u{000b}\u{000c}\r" + hex[2:].to_owned()
  let valid = @json.parse(@web.inspect_snapshot_hex(spaced))
  assert_true(
    valid
    is {
      "ok": true,
      "error": Null,
      "bytes_length": Number(size, ..),
      "header_hex": String(actual),
      "rule_count": 3,
      "network_rule_count": 1,
      "cosmetic_rule_count": 2,
      ..
    } &&
    actual == header &&
    size.to_int() * 2 == hex.length(),
  )
  for
    (dump, error) in [
      (hex[:24].to_owned() + "ff" + hex[26:].to_owned(), "ChecksumMismatch"),
      ("00" + hex[2:].to_owned(), "InvalidMagic"),
      ("4d414442", "Truncated"),
      ("", "Truncated"),
      ("0 0 a", "InvalidHex"),
      ("xz", "InvalidHex"),
      ("00\u{3000}00", "InvalidHex"),
    ] {
    let inspected = @json.parse(@web.inspect_snapshot_hex(dump))
    assert_eq(inspected, { "ok": false, "error": Json(error) })
  }
}

///|
test "snapshot hex includes exactly 64 KiB and omits larger payloads without skipping replay" {
  // One long CSS selector has 22 bytes of MADB framing and record data.
  let rules = "##." + "x".repeat(65513)
  assert_true(
    play(new=rules)
    is {
      "snapshot": { "bytes_length": 65536, "bytes_hex": String(hex), .. },
      ..
    } &&
    hex.length() == 131072,
  )
  assert_true(
    play(new=rules + "x")
    is {
      "snapshot": {
        "bytes_length": 65537,
        "bytes_hex": Null,
        "roundtrip_ok": true,
        ..
      },
      ..
    },
  )
}

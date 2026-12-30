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
  @json.parse(@web.evaluate_playground(data.stringify()))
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
  assert_eq(@web.version(), "0.2.1")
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

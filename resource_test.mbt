///|
fn resource_options() -> Array[(String, @moon_adblock.ResourceType)] {
  [
    ("script", Script),
    ("image", Image),
    ("stylesheet", Stylesheet),
    ("object", Object),
    ("xmlhttprequest", XmlHttpRequest),
    ("subdocument", Subdocument),
    ("font", Font),
    ("media", Media),
    ("websocket", WebSocket),
    ("webrtc", WebRtc),
    ("ping", Ping),
    ("webbundle", WebBundle),
    ("other", Other),
    ("popup", Popup),
    ("document", Document),
  ]
}

///|
test "every positive and negated type selects exactly its expected resources" {
  let options = resource_options()
  for (name, kind) in options {
    for prefix in ["", "@@"] {
      let base = prefix + "||example.net^$"
      let positive = @moon_adblock.compile(base + name).unwrap()
      let exclude = @moon_adblock.compile(base + "~" + name).unwrap()
      let hit : @moon_adblock.Decision = if prefix == "" {
        Block
      } else {
        Allow
      }
      for (_, actual) in options {
        let req = sample(kind=actual)
        let normal = !(actual is Popup || actual is Document)
        assert_eq(
          @moon_adblock.decide(positive, req),
          if kind == actual {
            hit
          } else {
            NoMatch
          },
        )
        assert_eq(
          @moon_adblock.decide(exclude, req),
          if normal && kind != actual {
            hit
          } else {
            NoMatch
          },
        )
      }
    }
  }
}

///|
test "type operations are left-to-right and page directives have distinct bits" {
  for
    (opts, mode) in [
      ("", "normal"),
      ("$~script,script", "normal"),
      ("$~image,script", "except image"),
      ("$script,~image", "script"),
      ("$~image,popup", "except image plus popup"),
      ("$script,~script,image", "image"),
      ("$third-party,script", "script"),
      ("$elemhide", "none"),
      ("$generichide", "none"),
      ("$genericblock", "none"),
      ("$~elemhide", "normal"),
      ("$~generichide", "normal"),
      ("$~genericblock", "normal"),
      ("$genericblock,script", "script"),
      ("$script,~elemhide", "script"),
    ] {
    let e = @moon_adblock.compile("||example.net^" + opts).unwrap()
    for (name, kind) in resource_options() {
      let normal = !(kind is Popup || kind is Document)
      let expected = match mode {
        "normal" => normal
        "except image" => normal && !(kind is Image)
        "except image plus popup" => !(kind is Image || kind is Document)
        "none" => false
        _ => mode == name
      }
      assert_eq(@moon_adblock.decide(e, sample(kind~)) is Block, expected)
    }
  }
}

///|
test "strict type conflicts and inert or repeated imported masks" {
  for
    opts in [
      "script,~script", "script,~script,~image", "script,script", "~image,~image",
      "popup,~popup",
    ] {
    let text = "||example.net^$" + opts
    assert_true(
      @moon_adblock.compile(text) is Err([{ code: ConflictingOption, .. }]),
    )
    let report = @moon_adblock.compile_list(text)
    assert_true(report.complete)
    assert_eq(report.stats.blocking, 1)
    for (_, kind) in resource_options() {
      let expected = match opts {
        "script,script" => kind is Script
        "~image,~image" => !(kind is Image || kind is Popup || kind is Document)
        _ => false
      }
      assert_eq(
        @moon_adblock.decide(report.engine, sample(kind~)) is Block,
        expected,
      )
    }
  }
}

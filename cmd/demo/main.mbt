///|
fn main {
  let block = "||cdn.example.net^$script,third-party"
  let allow = "@@||cdn.example.net/login.js$script,domain=shop.example.org"
  let old = @adblock.compile(block + "\n" + allow).unwrap()
  let updated = @adblock.compile(block).unwrap()
  let login = @adblock.request(
    id="01",
    host="cdn.example.net",
    path="/login.js?v=2",
    source="shop.example.org",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let news = @adblock.request(
    id="02",
    host="cdn.example.net",
    path="/login.js",
    source="news.example.org",
    resource=Script,
    party=ThirdParty,
  ).unwrap()
  let logo = @adblock.request(
    id="03",
    host="cdn.example.net",
    path="/logo.png",
    source="shop.example.org",
    resource=Image,
    party=ThirdParty,
  ).unwrap()
  guard @adblock.decide(old, news) is Block &&
    @adblock.decide(old, logo) is NoMatch else {
    abort(
      "Expected the news script to be blocked and the image to be untouched",
    )
  }
  println("02 Block, 03 NoMatch")
  let changes = @adblock.compare(old, updated, [login, news, logo])
  guard changes is [change] &&
    change.id == "01" &&
    change.before.decision is Allow &&
    change.before.allow_line == Some(2) &&
    change.before.block_line == Some(1) &&
    change.after.decision is Block &&
    change.after.block_line == Some(1) else {
    abort("Unexpected replay result")
  }
  println("01 Allow (exception 2 overrides block 1) -> Block (line 1)")
  guard @adblock.compile(block + "\n@@||cdn.example.net^$document") is Err([d]) &&
    d.line == 2 &&
    d.code is UnsupportedOption else {
    abort("Unsupported exception must fail compilation")
  }
  println("Rejected unsupported option on line 2")
}

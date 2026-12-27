// Original synthetic cases. The last field fixes the library decision.
// An explicit Ghostery flag is allowed only for the documented source-domain difference.
const anchor = "||cdn.example.net^";
const script = anchor + "$script,third-party";
const login = "@@||cdn.example.net/login.js$script,domain=shop.example.org";
const nested = "example.org|~shop.example.org|a.shop.example.org";
const from = (domain) => anchor + "$domain=" + domain;
const deeper = { source: "b.a.shop.example.org" };
const row = (id, rules, expected, request = {}, ghostery = expected === "Block") => ({
  id, rules, expected, ghostery,
  host: "cdn.example.net", path: "/login.js?v=2", source: "shop.example.org",
  type: "script", third: true, ...request,
});

export const cases = [
  row("host", anchor, "Block"),
  row("host-child", anchor, "Block", { host: "img.cdn.example.net" }),
  row("host-false-prefix", anchor, "NoMatch", { host: "badcdn.example.net" }),
  row("host-false-suffix", anchor, "NoMatch", { host: "cdn.example.net.org" }),
  row("host-query", anchor, "NoMatch", { host: "else.example.com", path: "/?url=https://cdn.example.net/" }),
  row("path-prefix", "||cdn.example.net/login.js", "Block"),
  row("path-case", "||cdn.example.net/LOGIN", "Block"),
  row("path-other", "||cdn.example.net/log/", "NoMatch"),
  row("root-path", "||cdn.example.net/", "Block"),
  row("script", script, "Block"),
  row("script-reject-image", script, "NoMatch", { type: "image" }),
  row("image", anchor + "$image", "Block", { type: "image" }),
  row("stylesheet", anchor + "$stylesheet", "Block", { type: "stylesheet" }),
  row("xhr", anchor + "$xmlhttprequest", "Block", { type: "xmlhttprequest" }),
  row("subdocument", anchor + "$subdocument", "Block", { type: "sub_frame" }),
  row("type-union", anchor + "$script,image", "Block", { type: "image" }),
  row("other", anchor, "Block", { type: "other" }),
  row("same-site", script, "NoMatch", { source: "app.example.net", third: false }),
  row("first-party", anchor + "$~third-party", "Block", { source: "app.example.net", third: false }),
  row("first-party-reject", anchor + "$~third-party", "NoMatch"),
  row("source-include", from("example.org"), "Block"),
  row("source-unlisted", from("docs.example.org"), "NoMatch"),
  row("source-boundary", from("example.org"), "NoMatch", { source: "badexample.org" }),
  row("source-negative", from("~example.org"), "NoMatch"),
  row("source-negative-fallback", from("~else.org"), "Block"),
  row("source-excluded-child", from("example.org|~shop.example.org"), "NoMatch"),
  row("exception-alone", login, "Allow"),
  row("exception-after", script + "\n" + login, "Allow"),
  row("exception-before", login + "\n" + script, "Allow"),
  row("exception-other-source", script + "\n" + login, "Block", { source: "news.example.org" }),
  row("nested-parent", from(nested), "Block", { source: "example.org" }),
  row("nested-excluded", from(nested), "NoMatch"),
  row("nested-sibling", from(nested), "Block", { source: "news.example.org" }),
  row("nested-control", from("example.org|a.shop.example.org"), "Block", deeper),
  // Ghostery 2.20.3 treats any matched negative as a veto.
  row("nested-exact", from(nested), "Block", { source: "a.shop.example.org" }, false),
  row("nested-child", from(nested), "Block", deeper, false),
  row("nested-reversed", from(nested.split("|").reverse().join("|")), "Block", deeper, false),
  row("nested-exception", script + "\n@@" + from(nested), "Allow", deeper, true),
];

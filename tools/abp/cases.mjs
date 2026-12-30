// Original synthetic filters only. Pin expectations independently of the generator.
const target = "https://cdn.example.net/banner42.js";
const source = "https://c.b.a.com/news?view=1";
const row = (id, rules, decision, options = {}) => ({
  id, rules, decision, url: target, source, kind: "Script", css: [], ...options,
});
const hit = (id, rules, options) => row(id, rules, "Block", options);
const miss = (id, rules, options) => row(id, rules, "NoMatch", options);
const allow = (id, rules, options) => row(id, rules, "Allow", options);
const anchor = "||example.net^";
const resource = (kind) => ({kind});
const ipv4 = {url: "http://12.34.56.78:8080/a.js"};
const normal = ["Script", "Image", "Stylesheet", "Object", "XmlHttpRequest",
  "Subdocument", "Font", "Media", "WebSocket", "WebRtc", "Ping", "WebBundle", "Other"];
const scoped = "a.com|~b.a.com|c.b.a.com";
const scope = (name) => anchor + "$domain=" + name;
const from = (host) => ({source: "https://" + host + "/news?view=1"});
const hide = "##.slot\na.com##.card";
const nested = "a.com,~b.a.com,c.b.a.com##.tile";
const policy = (option) => "@@||a.com/news?view=1|$" + option;
const policyRules = (option) => [anchor, hide, policy(option)].join("\n");
const both = [".card", ".slot"];

export const cases = [
  hit("substring", "nner42"),
  miss("literal-case", "Banner42$match-case"),
  hit("literal-case-exact", "banner42$match-case"),
  hit("wildcard", "ban*42.js"),
  hit("empty-wildcard", "ban*ner"),
  hit("multiple-separators", "net^banner42.js^"),
  hit("separator-query", "foo^bar^v^1", {url: "https://cdn.example.net/foo/bar?v=1"}),
  miss("separator-hyphen", "foo^bar", {url: "https://cdn.example.net/foo-bar"}),
  miss("separator-percent", "foo^bar", {url: "https://cdn.example.net/foo%bar"}),
  hit("left-anchor", "|https://cdn.*"),
  miss("left-anchor-wrong-scheme", "|http://cdn.*"),
  hit("both-anchors", "|" + target + "|"),
  hit("right-anchor", "42.js|"),
  miss("trailing-query", "42.js|", {url: target + "?v=1"}),
  hit("trailing-caret-pipe", "banner42^|", {url: "https://cdn.example.net/banner42/x"}),
  hit("host-caret-pipe", "||example.net/banner42^|", {url: "https://cdn.example.net/banner42/x"}),
  miss("double-caret-pipe-miss", "banner42^^|", {url: "https://cdn.example.net/banner42/x"}),
  hit("double-caret-pipe-end", "banner42^^|", {url: "https://cdn.example.net/banner42/"}),
  hit("host", anchor),
  miss("host-boundary", anchor, {url: "https://badexample.net/"}),
  hit("port", "||cdn.example.net:8443/ban", {url: "https://cdn.example.net:8443/banner"}),
  hit("ipv4-exact", "||12.34.56.78^", ipv4),
  hit("ipv4-suffix", "||56.78^", ipv4),
  miss("ipv4-non-label", "||6.78^", ipv4),
  hit("regex", "/Banner[0-9]+\\.js$/"),
  miss("regex-case", "/Banner[0-9]+\\.js$/$match-case"),
  allow("regex-exception", anchor + "\n@@/banner[0-9]+\\.js$/$script,match-case"),
  hit("regex-exception-miss", anchor + "\n@@/banner[0-9]+\\.js$/$image"),
  hit("third", anchor + "$third-party"),
  miss("first-required", anchor + "$~third-party"),
  hit("first", anchor + "$~third-party", from("news.example.net")),
  ...normal.flatMap(kind => [
    hit("ordinary-" + kind, anchor, resource(kind)),
    hit("positive-" + kind, anchor + "$" + kind.toLowerCase(), resource(kind)),
    miss("negative-" + kind, anchor + "$~" + kind.toLowerCase(), resource(kind)),
  ]),
  hit("negative-first-font", anchor + "$~image,script", resource("Font")),
  miss("negative-first-image", anchor + "$~image,script", resource("Image")),
  miss("positive-first-font", anchor + "$script,~image", resource("Font")),
  hit("positive-first-script", anchor + "$script,~image"),
  hit("negative-popup-script", anchor + "$~image,popup"),
  hit("negative-popup", anchor + "$~image,popup", resource("Popup")),
  miss("default-popup", anchor, resource("Popup")),
  hit("popup", anchor + "$popup", resource("Popup")),
  miss("popup-other", anchor + "$popup"),
  miss("default-document", anchor, resource("Document")),
  hit("document-bit", anchor + "$document", resource("Document")),
  allow("document-allow", "@@" + anchor + "$document", resource("Document")),
  hit("nested-root", scope(scoped), from("a.com")),
  miss("nested-excluded", scope(scoped), from("b.a.com")),
  miss("nested-sibling", scope(scoped), from("d.b.a.com")),
  hit("nested-exact", scope(scoped)),
  hit("nested-child", scope(scoped), from("d.c.b.a.com")),
  hit("nested-reversed", scope(scoped.split("|").reverse().join("|")), from("d.c.b.a.com")),
  allow("nested-exception", anchor + "\n@@" + scope(scoped), from("d.c.b.a.com")),
  hit("single-label", scope("com")),
  hit("scoped-all-urls", "$script,third-party,domain=a.com"),
  miss("scoped-all-urls-excluded", "$script,domain=a.com|~b.a.com"),
  hit("interior-pipe", "/news|daily*story|", {url: "https://cdn.example.net/news|daily/story", importing: true}),
  miss("generic-css", "##.slot", {css: [".slot"]}),
  miss("scoped-css", nested, {css: [".tile"]}),
  miss("scoped-css-excluded", nested, from("b.a.com")),
  miss("scoped-css-descendant", nested, {...from("d.c.b.a.com"), css: [".tile"]}),
  miss("scoped-css-exception", hide + "\na.com#@#.slot", {css: [".card"]}),
  miss("generic-css-exception", hide + "\n#@#.card", {css: [".slot"]}),
  miss("attribute-css", '##a[href*="topic"]', {css: ['a[href*="topic"]']}),
  allow("page-document", policyRules("document")),
  hit("page-document-query-miss", policyRules("document"), {source: source + "2", css: both}),
  hit("page-elemhide", policyRules("elemhide")),
  hit("page-generichide", policyRules("generichide"), {css: [".card"]}),
  hit("page-generichide-exception", policyRules("generichide") + "\na.com#@#.card"),
  hit("page-generichide-scoped-all", anchor + "\n" + hide + "\n@@$generichide,domain=a.com", {css: [".card"]}),
  miss("page-genericblock", policyRules("genericblock"), {css: both}),
  hit("page-specific-block", scope(scoped) + "\n" + policy("genericblock")),
  allow("page-direct-allow", policyRules("genericblock") + "\n@@" + anchor, {css: both}),
  hit("page-path-miss", policyRules("genericblock"), {source: source.replace("news", "newsroom"), css: both}),
  miss("page-two-flags", policyRules("genericblock,generichide"), {css: [".card"]}),
  allow("page-document-precedence", policyRules("genericblock") + "\n" + policy("document")),
  miss("document-does-not-inherit", policyRules("document"), resource("Document")),
];

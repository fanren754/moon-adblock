# moon-adblock

当规则表删掉一条例外，哪些原本正常的请求会被拦截？这个 MoonBit 库把同一批结构化请求交给新旧两份自建列表，输出决策发生变化的请求及对应规则行。

模块名为 `fanren754/moon_adblock`，当前为开发版本，尚未发布。主库使用 MoonBit 标准库和 [moonbitlang/regexp 0.3.7](https://mooncakes.io/docs/moonbitlang/regexp)。下面的命令在包含 `moon.mod` 的目录运行。

## v0.2 开发进度

目标规范是 [Adblock Plus 静态过滤规则](https://help.adblockplus.org/adblock-plus-help-center/how-to-write-filters)。当前版本能编译 URL 匹配模式与例外，保留原文行号，解释命中原因并重放规则变更。

| 能力 | 当前状态和证据 |
| --- | --- |
| 子串、星号通配、分隔符、首尾锚和域名锚 | 已实现。[正反例](pattern_test.mbt)覆盖空匹配、标签边界、端口、查询和大小写。 |
| 正则规则及例外 | 已实现。[预检与编译](regex.mbt)支持分组、分支、字符类、锚点和量词。拒绝环视、反向引用和超预算模式。 |
| 整表导入与诊断 | [列表测试](list_test.mbt)验证行分类、受影响的例外、重复、长行和条件分支隔离。部分导入的结果需要先审阅。 |
| 资源类型 | [类型测试](resource_test.mbt)覆盖 13 种普通请求、弹窗、文档及正负选项的顺序。 |
| 页面与元素隐藏 | [页面策略](page_test.mbt)和[选择器查询](cosmetic_test.mbt)支持页面例外、基础 CSS 隐藏与例外、按页面对比选择器变化。 |
| 同站判断 | 默认由调用方传入，可选用[自定义策略或自行加载的公共后缀表](psl_test.mbt)。 |

本次类型选项和 IPv4 域名锚的对照使用 `@eyeo/webext-ad-filtering-solution` 5.0.0 所附的 `adblockpluscore` 0.11.1。用合成域名对 18 种类型位的正负选项做单项和有序两项组合，分别检测拦截与例外。导入模式共 2,664 条规则、47,952 次位判断与参考结果一致。此项只验证类型运算。域名锚匹配支持 IPv4 后缀，但未实现参考引擎对过短模式的限制，例如无来源限定的 `||78^` 在参考引擎中被拒绝，本库仍按模式匹配。

在 EasyList 和 EasyPrivacy 同版快照 `202612280511` 中识别出 23 和 7 条网络正则。分别提取表达式正文，保留大小写标志，在库中编译。Wasm、Wasm GC、JS、Native 各有 480 次匹配结果与已核对的参考结果一致。每个后端还对其中 156 项可原样用作请求 URL 的输入检查了公开接口的决策和证据。其余含截断字符串、空串、其他协议等。此处没有验证每条原始规则的资源和来源条件，也不据此推算整表兼容率。

可用 CPython 3.11+、Node.js 和 MoonBit 执行 `python tools/verify_regex.py <快照目录>`。目录内提供上述固定版本的 `easylist.txt` 和 `easyprivacy.txt`。[校验脚本](tools/verify_regex.py)核验摘要后，在临时目录生成并运行白盒测试。真实列表及衍生样本不随模块分发，来源与授权见 [EasyList](https://easylist.to/pages/licence.html)。

## 离线演示

```sh
moon run cmd/demo
```

[示例源码](cmd/demo/main.mbt) 中的旧列表有两条规则。第 1 行拦截目标域的第三方脚本。第 2 行允许来自商店站点的登录脚本。

```text
||cdn.example.net^$script,third-party
@@||cdn.example.net/login.js$script,domain=shop.example.org
```

删掉第 2 行，重放三个请求。只有商店的登录脚本 01 发生变化。另一次尝试加入不支持的例外时，编译整份列表失败。程序会检查这些结果，任何不符均会报错退出。

```text
02 Block, 03 NoMatch
01 Allow (exception 2 overrides block 1) -> Block (line 1)
Rejected unsupported option on line 2
```

## 在 MoonBit 中使用

在调用方的 `moon.pkg` 中导入 `"fanren754/moon_adblock" @adblock`，完整配置见 [cmd/demo/moon.pkg](cmd/demo/moon.pkg)。以下片段使用已知有效的常量。处理外部输入时，请对 `Err` 分支给出诊断并保留上一份有效规则表。

```moonbit
let engine = @adblock.compile("||cdn.example.net^$script,third-party").unwrap()
let req = @adblock.request(
  id="01",
  host="cdn.example.net",
  path="/login.js?v=2",
  source="shop.example.org",
  resource=Script,
  party=ThirdParty,
).unwrap()
let evidence = @adblock.explain(engine, req)
assert_true(evidence.decision is Block)
assert_eq(evidence.block_line, Some(1))
```

| [公开 API](pkg.generated.mbti) | 返回值与约定 |
| --- | --- |
| `request` | 根据结构化主机和路径创建请求，合成 HTTPS 目标和根路径页面。 |
| `request_from_url` | 接收 `id`、`url`、`source_url`、`resource`、`party`，返回 `Result[Request, RequestError]`。 |
| `derive_party`、`request_from_url_with_psl` | 用调用方提供的 `PublicSuffix` 策略判断同站关系，或直接构造带该关系的请求。 |
| `compile_list` | 显式导入订阅列表，返回 `ListReport`，包括引擎、互斥统计、诊断及完整性标志。 |
| `inspect` | 返回诊断列表，每行至多一条。行、列从 1 开始，列按 UTF-16 单元计算。 |
| `compile` | 有致命诊断时返回 `Err` 和诊断列表。重复行仅告警，编译保留首次出现的行。 |
| `rule_count` | 常数时间返回有效规则总数，含例外。等于 `network_rule_count` 与 `cosmetic_rule_count` 之和。 |
| `decide` | 任一例外匹配时返回 `Allow`，其次为 `Block`，没有规则匹配时为 `NoMatch`。 |
| `explain` | 同时给出决策和最早匹配的拦截、例外行号，未命中的行号为 `None`。 |
| `compare` | 输入两个编译成功的引擎和请求数组，返回有变化的 ID 与前后证据。保留输入顺序，忽略只变行号的情况。 |
| `page`、`req.page()` | 分别从 URL 校验并构造页面、从已校验的请求取得来源页面。 |
| `page_policy`、`page_policy_with_context` | 查询四项页面例外各自最早的行号。后者可以指定发起页面和第一方或第三方关系。 |
| `explain_with_policy`、`decide_with_policy` | 为一批请求复用显式传入的页面策略。传入 `PagePolicy::none()` 可单独查看直接命中的规则。 |
| `cosmetics`、`cosmetics_with_policy` | 查询页面的 CSS 选择器、来源行号和页面策略。后者使用调用方给定的策略。 |
| `compare_cosmetics` | 按页面输入顺序列出新增和移除的选择器，忽略单纯的行号变化。 |

请求和决策等值类型支持 `Eq`、`Show` 和 `Debug`。请求保留大小写，打印时会显示 URL、来源页面、查询串和编号。请勿将敏感请求写入公开日志。

## 请求与规则

- `request_from_url` 接受 HTTP、HTTPS、WS、WSS 的目标 URL 和来源页面 URL，保留显式端口、大小写和百分号编码，移除片段，缺省路径为 `/`。主机须为 ASCII 多标签 DNS 名或标准点分 IPv4，不接受用户信息和 IPv6。主机字段转小写。`request` 和 `request_from_url` 均由调用方明确传入第一方或第三方。
- `||example.net^` 匹配目标主机及其子域，排除 `badexample.net`。星号可匹配零个或更多字符，`^` 匹配一个 ASCII 分隔符或文本末尾。字母、数字、百分号、连字符、下划线和点不算分隔符。单竖线在首尾限定 URL 开始或结束。
- 端口接受 1 至 5 位十进制数字，数值范围为 1 到 65535。保留原写法（含前导零，如 `:080`），拒绝 0。域名锚从主机开头或任一点号后尝试匹配，包括 IPv4 的每一段。`||56.78^` 能匹配 `http://12.34.56.78/a.js`。只有紧跟边界的完整 DNS 名或 IPv4 才进入主机索引，其他模式逐条检查，仍拒绝空白、反斜线、内部竖线和片段符号。模式文本不做 DNS 校验或最短长度筛选，输入 URL 和来源域名仍严格校验。
- `@@` 例外优先。单独命中例外也返回 `Allow`。同类命中取最小原始行号。匹配默认忽略 ASCII 大小写，`match-case` 保留大小写。正则可带选项，例如 `/banner[0-9]+\.js$/$script`。正文最多 2,048 个单元，嵌套最多 24 层，最多 32 个捕获组，显式重复数字最多 512，估算展开预算为 4,096。预检不提供运行时超时。
- 默认匹配 `script`、`image`、`stylesheet`、`object`、`xmlhttprequest`、`subdocument`、`font`、`media`、`websocket`、`webrtc`、`ping`、`webbundle`、`other`。弹窗 `popup` 和导航 `document` 须显式加入。首个类型为正时从空集开始，首个为负时从默认集合开始。此后按顺序加入正项、移除 `~` 项。例如 `$~image,script` 仅排除图片，`$script,~image` 仅保留脚本。非类型条件不影响初值。
- `elemhide`、`generichide`、`genericblock` 各占独立位，仅例外能授权页面。单独指定这些位的拦截规则不会拦截任何请求。混合规则的普通类型仍按顺序生效。严格模式对同符号重复类型和最终空集报 `ConflictingOption`。导入模式保留运算结果，空集规则计入已编译条数，永远不会命中。
- 支持 `third-party`、`~third-party`。来源条件 `domain=example.org|~shop.example.org` 按最具体域优先，纯排除列表对其他来源默认通过。只有包含正向来源域的规则才算特定站点规则。
- 严格模式对不支持的规则拒绝整表。`compile_list` 识别首行 ABP 列表头，以 `complete` 表示有无丢弃项。检查 `stats.skipped_exceptions` 和 `diagnostics` 后再决定能否使用 `engine`，忽略例外可能造成误拦。遇到未知动作整行丢弃，未求值的条件分支整体隔离。
- 每行上限 65,536 个 UTF-16 单元。支持首个 BOM、LF 和 CRLF，裸回车报错。空行和普通注释不建规则。去掉首尾空格及制表符后，完全相同的有效行只保留首次出现的位置。
- 统计满足 `lines = blank + comments + headers + blocking + allowing + cosmetic_hiding + cosmetic_allowing + duplicates + unsupported + invalid`。`skipped_exceptions` 只统计后两类中的 `@@` 与 `#@` 例外，`regex_rules` 只统计已编译网络规则中的正则。

## 可选的公共后缀策略

默认入口由调用方指定 `party`。也可以实现开放的 `PublicSuffix` 特征，或用 `SuffixTable::parse` 加载自己的公共后缀表。库不捆绑后缀数据，不联网更新。按首个空白分隔的词读取规则，忽略空行与 `//` 注释。按同一规则处理私有后缀。与 URL 主机一样，国际化域名需预先转为 ASCII。

```moonbit
let table = @adblock.SuffixTable::parse("co.uk\n*.ck\n!www.ck\ngithub.io")
let party = @adblock.derive_party(
  url="https://cdn.shop.co.uk/item.js",
  source_url="https://news.shop.co.uk/",
  table,
).unwrap()
assert_true(party is FirstParty)
```

主机相同即为第一方。主机不同时，只要有一个是 IPv4，就判为第三方。两个 DNS 主机都取得可注册域且结果相同才判为第一方。`table.registrable_domain(host)` 使用最长普通或通配规则，例外优先，未命中时默认最后一个标签为公共后缀。主机本身是公共后缀时返回 `None`。[测试](psl_test.mbt)覆盖自定义策略、通配、例外、私有后缀与 IPv4。

## 页面例外

`page_policy` 使用完整页面 URL 匹配 `@@` 规则。顶层页面以自身主机检查 `domain=`，按第一方处理。子框架可调用 `page_policy_with_context(engine, child, source=parent, party=ThirdParty)`，再通过 `parent_policy.merge(child_policy)` 逐项取较小的原始行号。策略和行号仅对同一引擎有效。

- `Document` 只检查导航目标上的直接规则，包括显式传入策略时。其他请求（含 `Subdocument` 和 `Popup`）由 `explain`、`decide` 自动查询来源页策略。没有页面例外时跳过这次查询。
- 页面命中 `@@...$document` 时，子请求一律返回 `Allow`，保留本应命中的最早拦截行，例外行取页面授权与直接授权中较早的一条。
- 若仅有 `genericblock` 网络豁免，跳过没有正向来源域的拦截规则。所有直接例外继续参与，单独豁免通用拦截不会产生允许行号。[页面测试](page_test.mbt)覆盖跨框架合并、完整查询串和证据优先级。

## 基础 CSS 查询

`##.panel` 对所有页面隐藏该选择器，`shop.test#@#.panel` 可在指定站点及其子域取消隐藏。域名范围用逗号分隔，支持 `~` 排除。与网络规则的 `domain=` 一样，最具体域优先。严格编译拒绝重复定义同一域，导入模式告警 `DomainRedefined` 并采用最后一项。实体通配域（如 `brand.*`）归入 `UnsupportedDomain`。

选择器去掉首尾空白，按大小写和内部空白精确比较。多个隐藏规则命中时取最早生效行，按行号升序返回。`document` 或 `elemhide` 例外会清空结果并设置 `suppressed_by_policy`。`generichide` 仅排除没有正向域名的隐藏规则，选择器例外始终参与。

支持原生 CSS（包括 `:has()`、`:not()` 和属性选择器）。扩展分隔符、脚本片段、HTML 过滤及已识别的过程式操作符会报告 `UnsupportedCosmetic`。为避免输出声明块或混淆动作，字符串外的花括号、分号与 CSS 注释也会被拒绝。库不执行选择器或完整验证浏览器 CSS 语法。

## 与 Ghostery 的对照

[自编用例](tools/ghostery/cases.mjs) 使用固定的 [@ghostery/adblocker 2.20.3](https://github.com/ghostery/adblocker/tree/6f0610bf5eec1f31c4975ce0e707cdf47023e5b5/packages/adblocker)（MPL-2.0）离线核对。Ghostery 仅作测试参照，主库不包含它的代码或订阅列表。输入使用合成域名和固定请求，先核对第一方或第三方分类，再将 Ghostery 的 `match` 与本库的 `decision == Block` 比较。34 例拦截判断一致。其余 4 例展示同一项差异，单独断言，不能计入一致数。

例如用 `||cdn.example.net^$domain=example.org|~shop.example.org|a.shop.example.org` 筛选访问 `cdn.example.net/login.js?v=2` 的脚本。对于 `shop.example.org`，双方都会跳过这条规则。对于更深的来源，本库遵循已声明的最长域名优先，允许子域覆盖父域。Ghostery 2.20.3 的实测结果中，命中否定项会让更深的正项失效。

| 来源和规则 | moon-adblock | Ghostery 是否拦截 |
| --- | --- | --- |
| `a.shop.example.org`，上面的规则 | Block | 否 |
| `b.a.shop.example.org`，上面的规则 | Block | 否 |
| 同上一行，来源列表逆序 | Block | 否 |
| 同一来源，列表首行拦截第三方脚本，第二行用 `@@` 将上述规则改为例外 | Allow | 是 |

最后一例说明复制此类例外时可能意外放行。跨引擎使用时应避免在排除域下再写正项，并对受保护请求做重放。Ghostery 的布尔结果也无法单独区分 `Allow` 与 `NoMatch`。本库的三态和行号由独立单测负责。

`moon test` 直接运行[已提交的用例](ghostery_test.mbt)，不需要 npm 安装或访问参考服务。要复核真实 Ghostery 输出，在仓库根目录执行以下命令。第一次准备依赖需要 npm 仓库或已缓存的包，之后对照本身可离线运行。

```sh
npm ci --prefix tools/ghostery --ignore-scripts --no-audit --no-fund
node tools/ghostery/verify.mjs
moon test --deny-warn --target all
```

修改用例后，手工核对两端预期，再执行 `node tools/ghostery/verify.mjs --write` 重建测试并审阅差异。默认校验模式不写文件，参考结果改变、输入分类不符或生成文件过期均会失败。生成测试不计入手写库代码规模。

## 开发与验证

本地验证使用 Windows x64，`moon` 和 `moonrun` 为 `0.1.20261218 (6ec65ea)`，`moonc` 为 `v1.0.0-rc3+59b6157b9`。全后端测试需要 Node.js 和原生编译环境。[CI](https://github.com/fanren754/moon-adblock/actions/workflows/ci.yml) 在 Ubuntu 上使用 MoonBit 的稳定发布通道，记录每次实际版本。

```sh
moon version --all
moon update
moon fmt --check
moon check --deny-warn --target all
moon build
moon test --deny-warn --target all
moon run cmd/demo
moon info
moon package --list
```

接口变动时请检查并一并提交生成的 `.mbti` 文件。当前测试使用自编规则和合成请求。白盒差分测试使用固定种子 `0x20261227`，逐组比较 10,000 个原始用例与各自的乱序副本。

### 复跑基准

```sh
moon bench --target native --release --deny-warn --no-parallelize
```

以下为 v0.1 的历史结果，尚未重测新版性能。[五轮实测数据与测试方法](docs/benchmarks.md)覆盖 1,000 和 10,000 条合成规则。单个主机有至少 32 条规则时，索引按字典序查找匹配的路径前缀，再检查来源等条件。在 10,000 条同域、路径分散的规则上，每批 120 个请求的匹配时间中位数从 9.78 ms 降至 79.68 µs，整表编译从 31.62 ms 增至 33.41 ms。相同主机和路径下仅来源不同的规则仍可能全部进入候选。以上数据不代表真实网络延迟。

## 许可证

[Apache-2.0](LICENSE)。本库独立实现，未内置第三方订阅列表。

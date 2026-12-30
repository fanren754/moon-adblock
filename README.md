# moon-adblock

**简体中文** | [English](README.en.md)

[![MoonBit CI](https://github.com/fanren754/moon-adblock/actions/workflows/ci.yml/badge.svg)](https://github.com/fanren754/moon-adblock/actions/workflows/ci.yml)
[![mooncakes.io](https://img.shields.io/badge/mooncakes.io-0.2.3-blue)](https://mooncakes.io/docs/fanren754/moon_adblock)
[![Playground](https://img.shields.io/badge/playground-browser%20studio-orange)](https://fanren754.github.io/moon-adblock/)
[![License](https://img.shields.io/badge/license-Apache--2.0-green)](LICENSE)
[![Targets](https://img.shields.io/badge/targets-wasm%20%7C%20wasm--gc%20%7C%20js%20%7C%20native-purple)](.github/workflows/ci.yml)

删掉一条例外，哪些脚本会被误拦？给页面增加豁免，哪些选择器会消失？`moon-adblock` 把同一批请求和页面交给两份规则表，返回发生变化的决策、选择器和对应行号。

`fanren754/moon_adblock` v0.2.3 用纯 MoonBit 实现，零 FFI，仅依赖标准库和 [moonbitlang/regexp 0.3.7](https://mooncakes.io/docs/moonbitlang/regexp)。调用方提供规则和请求，库本身不联网。可用 `moon add fanren754/moon_adblock` 安装已发布的版本，或查阅 [mooncakes.io 文档](https://mooncakes.io/docs/fanren754/moon_adblock)。

| 核心实测指标 | 结果 |
| --- | --- |
| 测试与覆盖率 | 四后端 Debug 和 Release 各 **270/270 通过（0 警告）**，核心库 **100% 行覆盖**。CI 在 Ubuntu、macOS、Windows 上运行两种模式并对浏览器模块做冒烟测试 |
| 独立一致性核对 | **20,800 次**固定种子全扫差分 + MADB v1 往返；eyeo core **109/109**；Ghostery 2.20.3 **34 一致 + 4 记录差异** |
| 真实订阅内存审计 | EasyList（86,492 行，**0 非法行**，120 对页面查询仅 **23.73 ms**，较 v0.2.1 提速 **20.4×**）& EasyPrivacy（58,047 行）+ 30 条真实正则 × 16 样本四后端 480/480 |
| Native 索引与冷启动 | 同域分散路径 **1,455×**、通用通配规则 **440×**、分域 CSS **173×**、通用 CSS / `$generichide` **49.9×**；MADB v1 三组冷启动五轮全快于文本编译（**1.54×–1.93×**） |

- **网络匹配**覆盖子串、星号、分隔符、URL 和主机锚、受限正则、大小写、15 种资源、按序计算的正负类型、第一方与第三方、最具体来源域。
- **页面与 CSS** 支持 `$document`、`$elemhide`、`$generichide`、`$genericblock`，以及通用和按域限定的 `##` 隐藏与 `#@#` 例外。用 `PageSession` 传递框架策略，可同时查询隐藏行与例外行。
- **诊断与重放**保留原始行号。严格编译遇错拒绝整表，订阅导入返回互斥统计和跳过的例外数。可自行传入 party 或加载公共后缀表推导。
- **索引**按主机和路径前缀缩小候选集。通用普通模式选择最稀有的必现 ASCII 三元组，正则和短模式保留全扫。CSS 按正向来源域建表。
- **二进制快照**保存已接受的规则和行号。加载时验证 MADB v1 头、校验和与字段，重建索引并重新检查正则。订阅的完整性和诊断需另行保存。

[在线交互演练场](https://fanren754.github.io/moon-adblock/) · [架构与快照格式](docs/architecture.md) · [兼容性与整表审计](docs/compatibility.md) · [Native 五轮基准](docs/benchmarks.md) · [公开接口](pkg.generated.mbti) · [变更日志](CHANGELOG.md) · [Agent 接入指南](AGENTS.md) · [演示源码](cmd/demo/main.mbt)

## 浏览器交互演练场

演练场提供 5 套预设和 15 种资源类型，可用 PSL 推导请求关系，对比两版规则的网络判定、CSS 选择器及源码诊断。`web/` 直接调用 [cmd/web](cmd/web/main.mbt) 编译出的 `web/engine.js`，无需后端或外部 CDN。[.moonignore](.moonignore) 将网页资源排除在发布包之外。

- 选择“跨框架策略继承”，查看父页面、子框架和合并策略。父页面的 `$genericblock` 让脚本从 `Block` 变为 `NoMatch`，子框架的 `$generichide` 移除 `.ad-slot`，同时保留 `.frame-note` 的 `#@#` 证据。点击行号可选中对应版本的原始规则。
- 在编译报告中点击警告或致命错误前的 `行号:列号`，可在当前选中的旧版或新版规则中定位到问题行。
- MADB v1 往返校验会重建相同的会话。快照不超过 64 KiB 时可下载原始 `.madb`，也可依次模拟载荷和魔数损坏，查看 `Engine::from_bytes` 返回的错误。
- “分享链接”将规则、网址、PSL 和编译模式等输入写入网址片段 `#s=…`。收到链接的人可以读取这些内容。

- 在线访问（由 [.github/workflows/pages.yml](.github/workflows/pages.yml) 自动构建部署）：https://fanren754.github.io/moon-adblock/
- 本地重建与预览：

```sh
bash scripts/build-web.sh
node scripts/smoke-web.mjs
python3 -m http.server -d web 8080
```

## 先跑一次

在项目根目录执行 `moon run cmd/demo`。四个场景会先校验结果，再输出以下内容。

```text
1  CDN script NoMatch (first-party), ad script Block (third-party)
   Font with $~image,script Block, with $script,~image NoMatch
2  banner42.js Allow (regex line 2 overrides block line 1)
3  News PageSession Block -> NoMatch, removed .promo
   Generic hiding disabled by $generichide L7
   Active .local (hide L3)
   Exempted .account (hide L4 -> allow L5)
   Checkout Allow, hiding disabled by $document L6
4  Removed exception, banner Allow -> Block
   8 lines, 2 active, 1 duplicate, 1 unsupported, 1 invalid, 3 metadata/blank
   complete=false, skipped_exceptions=1
```

再执行 `moon run cmd/audit`。[审计示例](cmd/audit/main.mbt)标出候选订阅中跳过的登录例外，检查快照重载前后的网络和 CSS 证据。结账页的 `.promo` 从隐藏集合中消失，可以直接查到候选表的隐藏行 L8 和例外行 L9。

## 快速上手

先执行 `moon add fanren754/moon_adblock`，再在调用方的 `moon.pkg` 中导入 `"fanren754/moon_adblock"`，使用默认包名。把下面的测试放入 `*_test.mbt` 后运行 `moon test`。请求从 `shop.co.uk` 发往另一个可注册域，第 2 行允许脚本，第 5 行只豁免新闻页的通用隐藏规则。

```moonbit
///|
test "Quick Start" {
  let psl = @moon_adblock.SuffixTable::parse("uk\nco.uk")
  let req = @moon_adblock.request_from_url_with_psl(
    id="login",
    url="https://cdn.other.co.uk/login.js",
    source_url="https://shop.co.uk/news?view=1",
    resource=Script,
    psl,
  ).unwrap()
  assert_true(req.party is ThirdParty)
  let block = "||cdn.other.co.uk^$script,third-party"
  let exception = "@@||cdn.other.co.uk/login.js$script,domain=shop.co.uk"
  let css = "##.promo\nshop.co.uk##.card"
  let flag = "@@||shop.co.uk/news?view=1|$generichide"
  let old = @moon_adblock.compile(
    [block, exception, css, flag].iter().join("\n"),
  ).unwrap()
  let page = req.page()
  let policy = @moon_adblock.page_policy(old, page)
  assert_eq(policy.generichide_allow_line, Some(5))
  let ev = @moon_adblock.explain_with_policy(old, req, policy)
  assert_true(
    ev is { decision: Allow, block_line: Some(1), allow_line: Some(2), },
  )
  let visible = @moon_adblock.cosmetics_with_policy(old, page, policy)
  assert_true(visible.selectors is [{ selector: ".card", line: 4, }])

  let cached = @moon_adblock.Engine::from_bytes(old.to_bytes()).unwrap()
  assert_eq(@moon_adblock.explain(cached, req), ev)
  assert_eq(@moon_adblock.cosmetics(cached, page), visible)
  let updated = @moon_adblock.compile(block + "\n" + css).unwrap()
  let network = @moon_adblock.compare(cached, updated, [req])
  let hiding = @moon_adblock.compare_cosmetics(cached, updated, [page])
  assert_true(network is [{ id: "login", after: { decision: Block, .. }, .. }])
  assert_true(
    hiding is [{ added: [{ selector: ".promo", line: 2, }], removed: [], .. }],
  )

  let report = @moon_adblock.compile_list(block + "\n@@login$unknown")
  assert_false(report.complete)
  assert_eq(report.stats.skipped_exceptions, 1)
  assert_true(
    report.diagnostics is [{ code: UnsupportedOption, line: 2, column: 9, .. }],
  )
}
```

示例只对已知有效的常量使用 `unwrap()`。处理外部输入时应检查 `Err`。导入不完整时先保留上一份有效引擎，尤其要复核丢失的例外。`NoMatch` 表示没有适用的规则，`Allow` 表示有明确的允许证据。

## 排查页面误藏

v0.2.3 提供 `PageSession` 和 CSS 解释接口。引擎预先按行号保存无条件通用 `##` 选择器的首次出现，查询时与按域匹配的结果线性归并。`$generichide` 可用 O(1) 时间跳过无条件和仅含排除域的两组通用隐藏规则，仍需检查域规则和例外。

对同一页的多个请求，先用 `let session = engine.session(req.page())` 计算一次策略，再调用 `session.decide(req)` 或 `session.explain(req)`。请求的来源应是当前页。对于 iframe，调用 `session.child(frame, party=ThirdParty)`，按实际上下文传入 `party`。子会话使用直接父页作为来源，逐项继承各层最早的例外行。`Document` 导航独立判断目标 URL。

示例中 `session.cosmetics().selectors` 只含 `.local`。要查 `.account` 为何可见，调用 `session.explain_cosmetics()`。返回的 `CosmeticExplanation.active` 与上述选择器相同，`exempted` 中的 `CosmeticException` 则记录 `hide_line: Some(4)` 和 `allow_line: 5`。`format_cosmetic_explanation` 将它们显示为 `Exempted .account (hide L4 -> allow L5)`。

`$generichide` 跳过通用隐藏规则，仍保留匹配的 `#@#`。没有适用隐藏行时 `hide_line` 为 `None`。`$document` 或 `$elemhide` 禁用整页隐藏时，两组选择器都为空，`suppressed_by_policy` 为 `true`，可从 `policy` 或格式化输出查看具体行号。

## 公开 API

| 入口 | 返回值与用途 |
| --- | --- |
| `inspect` | `Array[Diagnostic]`，严格检查，返回严重性、代码、从 1 开始的行号和 UTF-16 列号 |
| `compile` | `Result[Engine, Array[Diagnostic]]`，遇致命诊断拒绝整表，重复行仅告警 |
| `compile_list` | `ListReport`，包含 `engine`、`stats: ListStats`、`diagnostics`、`complete` |
| `Engine::to_bytes`、`Engine::from_bytes` | 导出确定性的 `Bytes`，或校验并恢复为 `Result[Engine, SnapshotError]`。校验和只检测数据损坏，调用方负责验证来源 |
| `format_diagnostic`、`format_report` | 返回带源码、UTF-16 列指针的单条诊断或订阅报告。默认展示 20 条诊断，`max_diagnostics=0` 只显示汇总和省略数 |
| `format_changes`、`format_cosmetic_changes` | 将两种重放结果转为 LF 分行的字符串，保留前后证据行或增减的选择器及其行号 |
| `rule_count`、`network_rule_count`、`cosmetic_rule_count` | 去重后的总数、网络规则数和 CSS 规则数，均含例外 |
| `request`、`request_from_url` | `Result[Request, RequestError]`，分别从结构化字段或目标与来源 URL 构造。调用方提供 `ResourceType` 和 `Party` |
| `request_from_url_with_psl`、`derive_party` | 使用 `PublicSuffix` 策略构造请求或仅推导 `Party`，失败返回 `RequestError` |
| `SuffixTable::parse`、`SuffixTable::registrable_domain` | 加载普通、通配与例外后缀，查询可注册域。也可实现 `PublicSuffix::registrable_domain` |
| `page`、`Request::page` | 前者验证 URL 并返回 `Result[Page, RequestError]`，后者从请求取得已验证的来源页面 |
| `page_policy`、`page_policy_with_context` | `PagePolicy`，计算顶层页面或指定来源及 party 的框架策略 |
| `PagePolicy::none`、`PagePolicy::merge` | 空策略，或逐项合并来自同一引擎的策略，保留最早行号 |
| `Engine::session`、`PageSession::child` | 绑定引擎、`page` 和 `policy`，为顶层页面或子框架复用有效策略 |
| `decide`、`decide_with_policy` | `Decision`，自动求来源页面策略或使用显式策略。文档导航独立评估 |
| `explain`、`explain_with_policy` | `Evidence`，保留 `decision`、`block_line` 和 `allow_line` |
| `cosmetics`、`cosmetics_with_policy` | `CosmeticResult`，含页面策略、按行号排序的 `CosmeticMatch` 及是否整页禁用隐藏 |
| `explain_cosmetics`、`explain_cosmetics_with_policy` | 自动求策略或使用显式策略，返回 `CosmeticExplanation`。`active` 按隐藏行升序，`exempted` 按例外行升序，同一例外行按选择器字典序 |
| `format_cosmetic_explanation` | 输出生效的选择器、隐藏与例外行，以及页面级隐藏策略的行号 |
| `compare` | `Array[Change]`，按输入顺序返回决策有变化的请求 ID 与前后证据 |
| `compare_cosmetics` | `Array[CosmeticChange]`，逐页返回新增和移除的选择器，忽略纯行号变化 |

`request` 使用 HTTPS 和根来源路径。要保留端口、路径、查询和大小写，请使用 URL 构造器。支持 HTTP(S)、WS(S)、多标签 ASCII DNS 和规范 IPv4。调用方负责准备后缀数据、实际拦截和 CSS 应用。所有类型与标签参数见 [pkg.generated.mbti](pkg.generated.mbti)。

## 性能

Windows x64，AMD Ryzen 9 8940HX，Native release。每批 120 个预构造请求或页面，下表为五轮耗时中位数，单位 µs。倍数为两个中位数之比。

| 合成规则 | 全扫 | 索引 | 倍数 |
| --- | ---: | ---: | ---: |
| 1,000 条分散主机 | 622.29 | 91.94 | 6.77× |
| 10,000 条分散主机 | 14,020 | 82.48 | 169.98× |
| 10,000 条同主机分散路径 | 148,870 | 102.27 | 1455.66× |
| 1,000 条通用子串与通配符 | 11,120 | 119.58 | 92.99× |
| 10,000 条通用子串与通配符 | 138,600 | 314.86 | 440.20× |
| 10,000 条分域 CSS | 18,450 | 106.55 | 173.16× |
| 10,000 条通用 CSS 与 `$generichide` | 52,920 | 1,060.00 | 49.92× |

已在内存中准备好 MADB v1 快照时，10,000 条分散主机规则从文本编译的 40.60 ms 降到加载的 26.38 ms（1.54×，612,362 字节）。同规模通用网络规则和分域 CSS 分别为 1.60×（24.09 ms 降至 15.08 ms）和 1.93×（25.50 ms 降至 13.20 ms），三组在全部五轮中均快于文本编译。真实 86,492 行 EasyList 120 对页面查询（1,635,840 个选择器）从 483.285 ms 降至 **23.729 ms**（**20.4×**）。计时包含无临时拷贝校验和索引重建，不含文件读取。

大量共享前缀、常见三元组或需要按页求值的复杂规则会降低收益。[基准记录](docs/benchmarks.md)包含建表成本、五轮原始均值、范围和复现命令。

## 验证

本地使用 `moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`、Node 22.23.4 和原生编译环境。首次在新环境准备依赖可运行 `moon update`。[CI](.github/workflows/ci.yml) 在推送到 main、拉取请求和手动触发时，使用最新稳定工具链在 Ubuntu、macOS 和 Windows 上验证。

```sh
moon version --all
node --version
moon fmt --check
moon check --deny-warn --target all
moon build
moon test --deny-warn --target all
moon test --deny-warn --target all --release
moon test -p fanren754/moon_adblock --target wasm --enable-coverage
moon coverage analyze -p fanren754/moon_adblock
moon run cmd/demo
moon run cmd/audit
python tools/verify_readme.py
moon info
git diff --exit-code
test -z "$(git ls-files --others --exclude-standard -- '*.mbti')"
moon package --list
```

本地对 wasm、wasm-gc、js、native 分别执行 Debug 和 Release 测试。核心库行覆盖检查应输出 `All source files are fully covered`。[快速上手测试](readme_test.mbt)执行上述代码，[同步校验脚本](tools/verify_readme.py)核对中英文 README 的代码块与测试源码。[固定种子测试](differential_wbtest.mbt)在 20,800 次扫描中逐字段核对网络证据、页面策略、CSS 隐藏与例外行，并检查快照往返。提交的 [eyeo](abp_test.mbt) 和 [Ghostery](ghostery_test.mbt) 测试只依赖 MoonBit。缓存模块依赖后可离线运行，JS 后端本身需要 Node。

### 重查两个参考实现

手动触发 CI 时，独立的 Ubuntu 作业还会执行以下命令一次。首次安装需要 npm 仓库或本地缓存。eyeo 锁文件仅固定含独立 core 模块的官方归档及完整性摘要，省去浏览器扩展的运行依赖。请使用 `npm ci` 复现。

```sh
npm ci --prefix tools/ghostery --ignore-scripts --no-audit --no-fund
node tools/ghostery/verify.mjs
npm ci --prefix tools/abp --ignore-scripts --no-audit --no-fund
node tools/abp/verify.mjs
```

两个验证器默认只读，按需加 `--write` 重建测试后审阅差异。eyeo core 0.11.1 的 109 例通过。Ghostery 2.20.3 有 34 例一致，另 4 例涉及三层来源域名中被排除子域下的正项。本库采用最具体域优先，结果与 eyeo 一致。

### 审计固定快照

提供同版 `202612280511` 的 `easylist.txt` 和 `easyprivacy.txt`，需要 CPython 3.11+、Node 22.3+ 及 MoonBit。

```sh
python tools/verify_lists.py <快照目录>
```

脚本验证 SHA-256、整表分类、诊断、MADB v1 逐字节往返、30 条正则的 480 个样本和合成查询。两份列表的 `complete` 均为 `false`，分别跳过 1 条和 2 条例外。[审计记录](docs/compatibility.md)列出每项统计、限制与许可。

## 许可

[Apache-2.0](LICENSE)。参考实现只用于离线验证。项目不含真实订阅列表或其派生快照。

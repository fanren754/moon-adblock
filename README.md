# moon-adblock

删掉一条例外，哪些脚本会被误拦？给页面增加豁免，哪些选择器会消失？`moon-adblock` 把同一批请求和页面交给两份规则表，返回发生变化的决策、选择器和对应行号。

`fanren754/moon_adblock` v0.2.0，开发版，尚未发布。运行依赖为 MoonBit 标准库和 [moonbitlang/regexp 0.3.7](https://mooncakes.io/docs/moonbitlang/regexp)。规则和请求由调用方提供，库本身不联网。

- **网络匹配**覆盖子串、星号、分隔符、URL 和主机锚、受限正则、大小写、15 种资源、按序计算的正负类型、第一方与第三方、最具体来源域。
- **页面与 CSS** 支持 `$document`、`$elemhide`、`$generichide`、`$genericblock`，以及通用和按域限定的 `##` 隐藏与 `#@#` 例外。可向子框架传递页面策略。
- **诊断与重放**保留原始行号。严格编译遇错拒绝整表，订阅导入返回互斥统计和跳过的例外数。可自行传入 party 或加载公共后缀表推导。
- **索引**按主机和路径前缀缩小候选集。通用普通模式选择最稀有的必现 ASCII 三元组，正则和短模式保留全扫。CSS 按正向来源域建表。

[完整兼容性与快照审计](docs/compatibility.md) · [Native 五轮基准](docs/benchmarks.md) · [公开接口](pkg.generated.mbti) · [演示源码](cmd/demo/main.mbt)

## 先跑一次

在项目根目录执行 `moon run cmd/demo`。四个场景会先校验结果，再输出以下内容。

```text
1  CDN script NoMatch (first-party), ad script Block (third-party)
   Font with $~image,script Block, with $script,~image NoMatch
2  banner42.js Allow (regex line 2 overrides block line 1)
3  News Block -> NoMatch, removed .promo, kept .local
   Checkout Allow, hiding disabled by $document
4  Removed exception, banner Allow -> Block
   8 lines, 2 active, 1 duplicate, 1 unsupported, 1 invalid, 3 metadata/blank
   complete=false, skipped_exceptions=1
```

## 快速上手

在调用方的 `moon.pkg` 中导入 `"fanren754/moon_adblock" @adblock`，参见[演示配置](cmd/demo/moon.pkg)。下面的请求来自 `shop.co.uk`，目标是另一个可注册域。第 2 行允许脚本，第 5 行只豁免当前新闻页面的通用隐藏规则。

```moonbit
fn main {
  let psl = @adblock.SuffixTable::parse("uk\nco.uk")
  let req = @adblock.request_from_url_with_psl(
    id="login",
    url="https://cdn.other.co.uk/login.js",
    source_url="https://shop.co.uk/news?view=1",
    resource=Script,
    psl,
  ).unwrap()
  let block = "||cdn.other.co.uk^$script,third-party"
  let exception = "@@||cdn.other.co.uk/login.js$script,domain=shop.co.uk"
  let css = "##.promo\nshop.co.uk##.card"
  let flag = "@@||shop.co.uk/news?view=1|$generichide"
  let old = @adblock.compile(
    [block, exception, css, flag].iter().join("\n"),
  ).unwrap()
  let page = req.page()
  let policy = @adblock.page_policy(old, page)
  let ev = @adblock.explain_with_policy(old, req, policy)
  println(ev) // Allow, block_line=Some(1), allow_line=Some(2)
  let visible = @adblock.cosmetics_with_policy(old, page, policy)
  println(visible.selectors[0].selector) // .card

  let updated = @adblock.compile(block + "\n" + css).unwrap()
  let network = @adblock.compare(old, updated, [req])
  let hiding = @adblock.compare_cosmetics(old, updated, [page])
  println(network[0].after.decision) // Block
  println(hiding[0].added[0].selector) // .promo

  let report = @adblock.compile_list(block + "\n@@login$unknown")
  if !report.complete {
    println(report.stats.skipped_exceptions) // 1
    for d in report.diagnostics {
      println(d)
    }
  }
}
```

示例只对已知有效的常量使用 `unwrap()`。处理外部输入时应检查 `Err`。导入不完整时先保留上一份有效引擎，尤其要复核丢失的例外。`NoMatch` 表示没有适用的规则，`Allow` 表示有明确的允许证据。

## 公开 API

| 入口 | 返回值与用途 |
| --- | --- |
| `inspect` | `Array[Diagnostic]`，严格检查，返回严重性、代码、从 1 开始的行号和 UTF-16 列号 |
| `compile` | `Result[Engine, Array[Diagnostic]]`，遇致命诊断拒绝整表，重复行仅告警 |
| `compile_list` | `ListReport`，包含 `engine`、`stats: ListStats`、`diagnostics`、`complete` |
| `rule_count`、`network_rule_count`、`cosmetic_rule_count` | 去重后的总数、网络规则数和 CSS 规则数，均含例外 |
| `request`、`request_from_url` | `Result[Request, RequestError]`，分别从结构化字段或目标与来源 URL 构造。调用方提供 `ResourceType` 和 `Party` |
| `request_from_url_with_psl`、`derive_party` | 使用 `PublicSuffix` 策略构造请求或仅推导 `Party`，失败返回 `RequestError` |
| `SuffixTable::parse`、`SuffixTable::registrable_domain` | 加载普通、通配与例外后缀，查询可注册域。也可实现 `PublicSuffix::registrable_domain` |
| `page`、`Request::page` | 前者验证 URL 并返回 `Result[Page, RequestError]`，后者从请求取得已验证的来源页面 |
| `page_policy`、`page_policy_with_context` | `PagePolicy`，计算顶层页面或指定来源及 party 的框架策略 |
| `PagePolicy::none`、`PagePolicy::merge` | 空策略，或逐项合并来自同一引擎的策略，保留最早行号 |
| `decide`、`decide_with_policy` | `Decision`，自动求来源页面策略或使用显式策略。文档导航独立评估 |
| `explain`、`explain_with_policy` | `Evidence`，保留 `decision`、`block_line` 和 `allow_line` |
| `cosmetics`、`cosmetics_with_policy` | `CosmeticResult`，含页面策略、按行号排序的 `CosmeticMatch` 及是否整页禁用隐藏 |
| `compare` | `Array[Change]`，按输入顺序返回决策有变化的请求 ID 与前后证据 |
| `compare_cosmetics` | `Array[CosmeticChange]`，逐页返回新增和移除的选择器，忽略纯行号变化 |

`request` 使用 HTTPS 和根来源路径。要保留端口、路径、查询和大小写，请使用 URL 构造器。支持 HTTP(S)、WS(S)、多标签 ASCII DNS 和规范 IPv4。调用方负责准备后缀数据、实际拦截和 CSS 应用。所有类型与标签参数见 [pkg.generated.mbti](pkg.generated.mbti)。

## 性能

Windows x64，AMD Ryzen 9 8940HX，Native release。每批 120 个预构造请求或页面，下表为五轮耗时中位数，单位 µs。倍数为两个中位数之比。

| 合成规则 | 全扫 | 索引 | 倍数 |
| --- | ---: | ---: | ---: |
| 1,000 条分散主机 | 611.14 | 70.67 | 8.65× |
| 10,000 条分散主机 | 12,910 | 76.46 | 168.85× |
| 10,000 条同主机分散路径 | 152,620 | 93.77 | 1,627.60× |
| 1,000 条通用子串与通配符 | 10,610 | 118.01 | 89.91× |
| 10,000 条通用子串与通配符 | 130,340 | 286.58 | 454.81× |
| 10,000 条分域 CSS | 16,090 | 93.60 | 171.90× |

大量共享前缀、常见三元组或通用 CSS 会降低收益。[基准记录](docs/benchmarks.md)包含建表成本、五轮原始均值、范围和复现命令。

## 验证

本地使用 `moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`、Node 22.23.4 和原生编译环境。Windows 可先在 PowerShell 执行 `$env:Path = "E:\Codex\Toolchains\MoonBit\bin;$env:Path"`。首次在新环境准备依赖可运行 `moon update`。[CI](.github/workflows/ci.yml) 使用最新稳定工具链，在推送到 main、拉取请求和手动触发时运行。

```sh
moon version --all
node --version
moon fmt --check
moon check --deny-warn --target all
moon build
moon test --deny-warn --target all
moon run cmd/demo
moon info
git diff --exit-code
test -z "$(git ls-files --others --exclude-standard -- '*.mbti')"
moon package --list
```

本地 wasm、wasm-gc、js、native 分别通过 217/217 个测试。[固定种子测试](differential_wbtest.mbt)对 10,000 组原序及各自乱序的规则逐字段核对网络证据、页面策略和 CSS。提交的 [eyeo](abp_test.mbt) 和 [Ghostery](ghostery_test.mbt) 测试只依赖 MoonBit。缓存模块依赖后可离线运行，JS 后端本身需要 Node。

### 重查两个参考实现

手动触发 CI 时还执行以下命令。首次安装需要 npm 仓库或本地缓存。eyeo 锁文件仅固定含独立 core 模块的官方归档及完整性摘要，省去浏览器扩展的运行依赖。请使用 `npm ci` 复现。

```sh
npm ci --prefix tools/ghostery --ignore-scripts --no-audit --no-fund
node tools/ghostery/verify.mjs
npm ci --prefix tools/abp --ignore-scripts --no-audit --no-fund
node tools/abp/verify.mjs
```

两个验证器默认只读，按需加 `--write` 重建测试后审阅差异。eyeo core 0.11.1 的 109 例通过。Ghostery 2.20.3 有 34 例一致，另 4 例涉及三层来源域名中被排除子域下的正项。本库采用最具体域优先，结果与 eyeo 一致。

### 审计固定快照

提供同版 `202612280511` 的 `easylist.txt` 和 `easyprivacy.txt`，需要 CPython 3.11+、Node 22.3+ 及 MoonBit。示例使用本地只读目录。

```powershell
python tools/verify_lists.py "E:\Codex\moon-adblock\20261228\compat-probe"
```

脚本验证 SHA-256、整表分类、诊断、30 条正则的 480 个样本和合成查询。两份列表的 `complete` 均为 `false`，分别跳过 1 条和 2 条例外。[审计记录](docs/compatibility.md)列出每项统计、限制与许可。

## 许可

[Apache-2.0](LICENSE)。参考实现只用于离线验证。项目不含真实订阅列表或其派生快照。

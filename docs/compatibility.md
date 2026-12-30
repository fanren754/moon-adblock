# v0.2.4 兼容性与整表审计

`moon-adblock` 实现 [Adblock Plus 静态规则](https://help.adblockplus.org/adblock-plus-help-center/how-to-write-filters)的一个子集。下面区分可执行规则、显式诊断和调用方负责的行为。示例均为合成输入。两份固定快照都只能部分导入，跳过例外可能造成误拦。

## 语法与边界

| 类别 | 支持 | 拒绝或限制 |
| --- | --- | --- |
| 输入 | 首行 BOM、LF、CRLF、空行、`!` 注释、行首尾空格与制表符、精确去重 | 裸 CR、超过 65,536 个 UTF-16 单元的行、`!#` 指令。导入时隔离未求值条件的整个分支，含嵌套与 else |
| 目标与页面 | HTTP(S)、WS(S)，ASCII 多标签 DNS、规范点分 IPv4，显式十进制端口 1–65535，路径与查询保留原大小写和编码。剥离片段，缺路径补 `/` | 用户信息、IPv6、单标签 URL 主机、空白、反斜线、非 ASCII URL。国际化主机需预先编码。无浏览器 URL 规范化或重定向 |
| 普通模式 | 子串、任意位置 `*` 和 `^`、URL 首尾单竖线、主机开头或点后的双竖线、`match-case`。末尾 `^|` 按 ABP 语义去掉多余右锚；含 `domain=` 的空目标按全 URL 处理 | 字母、数字、`%`、`-`、`_`、点不属于分隔符。`^` 也可匹配输入末尾。拒绝片段、非 ASCII、空白、反斜线和无范围的空目标。内部字面竖线仅导入接受 |
| 正则 | 斜线包围的正则及选项，匹配完整 URL 上任意位置，默认忽略大小写；以 `/` 结尾的值或动作选项（如 `$removeparam=/.../`、`$csp=.../`）正常按选项拆分并诊断 | 受下表的方言与预算约束。格式、语法和预算问题分别诊断 |
| 资源类型 | 13 种常规类型、`popup`、`document`，正负选项从左到右计算 | 选项名小写，拒绝未列出的别名。弹窗和文档不在常规集合中 |
| 站点条件 | `third-party`、`~third-party`、竖线分隔的 `domain=`，`~` 排除，最具体的 DNS 后缀优先。可用单标签 DNS 范围，数值地址只接受完整 IPv4 | 实体通配域报 `UnsupportedDomain`。非法标签、空段、IPv6 范围报 `InvalidDomain`。重复 party、domain 选项或 match-case 报冲突 |
| 例外与页面 | `@@`、`document`、`elemhide`、`generichide`、`genericblock`。页面按完整 URL 求策略，可显式传入或合并 | 只有例外可以授权页面。仅含隐藏或通用拦截标志的拦截规则不会拦截普通请求。无自动框架树 |
| CSS | `##`、`#@#`、逗号分隔的正负域名。支持 ID、属性、引号、转义和普通 CSS 伪类 | 拒绝空选择器、扩展分隔符、脚本片段、已识别的程序化伪类、未转义的声明块、注释及不闭合引号。只返回字符串，不验证完整 CSS 语法或注入页面 |
| 其他动作 | 整行诊断后按编译模式处理 | 无 CSP、重写、重定向、参数移除、请求头修改、`important`、`badfilter`、`method`、站点密钥、脚本执行或 HTML 过滤 |

**资源集合。** 常规选项为 `script`、`image`、`stylesheet`、`object`、`xmlhttprequest`、`subdocument`、`font`、`media`、`websocket`、`webrtc`、`ping`、`webbundle`、`other`。首个类型若为正项则从空集开始，若为负项则从常规集合开始。后续依序加入正项、移除负项，中途清零也不重置。`$~image,script` 仍允许字体命中，`$script,~image` 只保留脚本，`$~image,popup` 还加入弹窗。其他条件不影响初始集合。

**证据与策略。** `Allow` 优先于 `Block`，未命中为 `NoMatch`。同一类取最早原始行号，单独命中的例外也有证据。顶层页面以自身作为第一方来源，子框架的发起页面和 party 可显式指定。合并同一引擎的策略时各字段取最早行。文档导航只匹配自己的目标。其他请求继承页面的文档例外，同时保留直接拦截证据。没有文档例外时，`genericblock` 只跳过没有正向来源域的拦截规则，仍检查直接例外。

**框架会话。** `Engine::session` 创建顶层 `PageSession`。`session.child(page, party~)` 在直接父页上下文中计算子策略并逐项合并。`session.decide(req)`、`session.explain(req)`、`session.cosmetics()` 和 `session.explain_cosmetics()` 与对应的 `*_with_policy` 接口等价。会话保留引擎和策略，加载新规则或导航到新页面后应重新创建。请求的来源和 party 由调用方提供。

**选择器。** `##` 和 `#@#` 按去掉首尾空白后的选择器精确配对，区分大小写和内部空白。正向父域、排除子域和重新包含的孙域按最具体范围判断。`cosmetics` 和 `cosmetics_with_policy` 保持原有 `CosmeticResult` 结构。`compare_cosmetics` 只报告集合变化。应用层负责验证和安全使用返回的选择器。

**例外行。** `explain_cosmetics` 自动求页面策略，`explain_cosmetics_with_policy` 使用传入的策略。返回的 `CosmeticExplanation` 与普通查询共享 `policy` 和 `suppressed_by_policy`，`active` 等于普通查询的 `selectors`，按隐藏行升序排列。`exempted` 每个选择器只保留一条 `CosmeticException`，按最早的 `allow_line` 升序排列，同一行按选择器字典序排列。`format_cosmetic_explanation` 显示两类行号和页面隐藏策略。

下表使用同一份规则，分别检查不同页面。

```text
##.ad
shop.test##.ad
#@#.ad
@@||shop.test/private$generichide
@@||news.test^$generichide
@@||shop.test/pay$document
@@||shop.test/read$elemhide
```

| 页面 | `.ad` 的例外证据 | 页面策略 |
| --- | --- | --- |
| `https://shop.test/` | `hide L1 -> allow L3` | 两条隐藏规则均适用，取最早行 |
| `https://shop.test/private` | `hide L2 -> allow L3` | `$generichide` L4 跳过通用隐藏，保留按域隐藏和例外 |
| `https://news.test/` | `allow L3`，`hide_line: None` | `$generichide` L5 跳过唯一适用的隐藏行，独立例外仍保留 |
| `https://shop.test/pay` | `active` 与 `exempted` 均为空 | `$document` L6，`suppressed_by_policy: true` |
| `https://shop.test/read` | `active` 与 `exempted` 均为空 | `$elemhide` L7，`suppressed_by_policy: true` |

**同站判断。** `request` 与 `request_from_url` 采用显式 party。可选 `PublicSuffix` 接口接收小写 DNS 主机。`SuffixTable::parse` 读取每行首个词，忽略注释、空标记、重复项和默认星号，允许一个前导点。最长普通或通配后缀生效，例外优先，无匹配时隐式采用最末标签。相同主机为第一方。不同主机只在两者都有相同可注册域时为第一方，IP 和未知结果按第三方处理。项目不附带 PSL、过滤订阅、联网更新、浏览器拦截或 DOM 渲染功能。

## 严格编译和订阅导入

| 行为 | `compile` / `inspect` | `compile_list` |
| --- | --- | --- |
| 致命诊断 | `compile` 拒绝整表，`inspect` 只返回诊断 | 跳过整行，返回部分引擎，`complete=false` |
| ABP 列表头 | 拒绝 | 识别第一行的标准头和数字版本 |
| 有效行完全重复 | `DuplicateRule` 告警，保留第一行 | 同左，计入 `duplicates` |
| 同一范围中重复定义一个域 | `ConflictingOption` | `DomainRedefined` 告警，取最后定义 |
| 同符号类型重复、最终掩码为空 | `ConflictingOption` | 保留运算结果，空掩码不会命中 |
| 普通模式内部字面竖线 | 保留严格拼写检查 | 两端锚点以外的内部竖线按字面匹配 |

诊断每行至多一条，行列从 1 开始，列按 UTF-16 单元计。`ListStats.lines` 等于空行、注释、头、四类有效规则、重复、未支持、无效这十项之和。末尾换行只终止前一行。`skipped_exceptions` 是未支持和无效行中例外的子集，`regex_rules` 是有效网络规则的子集。只有告警时仍可完整导入。

## 正则方言与预算

[正则预检](../regex.mbt)在调用 `moonbitlang/regexp` 前执行。支持可打印 ASCII、空格、字面字符、点、分支、字符类、捕获和非捕获分组、首尾和词边界、常用量词及懒惰后缀。字母转义白名单是 `dDsSwWbBfnrtv`，另允许转义标点。拒绝环视、反向引用、命名组、内联模式、Unicode 属性和其他方言扩展。`match-case` 关闭默认的 `i` 标志。

| 预算 | 上限或算法 |
| --- | --- |
| 表达式正文 | 2,048 个 UTF-16 单元，排除外层斜线和选项 |
| 嵌套 / 捕获 | 24 层 / 32 个捕获组 |
| 分支运算符 | 最多 128 个，排除字符类中的竖线及转义竖线。限制正则编译器递归访问左结合分支树的深度 |
| 显式重复上下界 | 每个数最多 6 位且值不超过 512 |
| 展开成本 | 最多 4,096。字符类算一个原子，括号两端、分支、断言、量词各计成本。有限重复按上界复制整个操作数，无上界按下界加一估算，零次也不扣除解析成本 |

不支持的语法报 `UnsupportedRegex`，超限报 `RegexTooComplex`，语法错误或 VM 编译失败报 `InvalidRegex`。预算限制编译输入，未规定匹配超时或完整 JavaScript RegExp 兼容性。

## 独立对照

- [eyeo](../tools/abp/verify.mjs) 固定 `@eyeo/webext-ad-filtering-solution@5.0.0` 所附 `adblockpluscore 0.11.1`。113 个合成案例核对过滤器匹配、末尾 `^|`、四个页面标志和选择器集合。适配层使用 `URLRequest`、`Filter.matches`、`CombinedMatcher` 和 `ElemHide`，按库的合并约定计算原始行号与继承。`CombinedMatcher` 把 DOCUMENT 当作仅放行的位，显式文档拦截一例核对单条过滤器的类型谓词。短通用模式的最小长度限制也有差别，本库允许短模式。三层域名的正负覆盖全部一致。
- [Ghostery 2.20.3](../tools/ghostery/verify.mjs) 比较布尔拦截结果，38 例中 34 例相同。它的未拦截结果无法区分 `Allow` 与 `NoMatch`。下表四例均以正向父域、排除子域、重新包含孙域为条件，差异单独断言。
- [白盒全扫](../differential_wbtest.mbt) 使用 Xorshift32 种子 `0x20261227`。10,000 组输入各运行原序和 Fisher–Yates 乱序，另有 400 组混合模式及其反序。共 20,800 次扫描，每次逐字段核对 `Evidence`、`PagePolicy`、`CosmeticResult` 和 `CosmeticExplanation`，并在 MADB v1 往返后再次核对。原序有 2,015 个 Block、5,498 个 Allow、2,487 个 NoMatch，3,290 个同时有两类证据。参照共享解析器、数据结构和正则 VM，独立使用位置动态规划、来源祖先遍历和两遍选择器扫描，不读取索引。

| Ghostery 用例 | 来源相对位置 | 本库 | Ghostery 拦截 |
| --- | --- | --- | --- |
| `nested-exact` | 重新包含的孙域 | Block | 否 |
| `nested-child` | 孙域的子域 | Block | 否 |
| `nested-reversed` | 同上，条件逆序 | Block | 否 |
| `nested-exception` | 同一条件用于例外，另有拦截 | Allow | 是 |

## 快照 202612280511

[审计脚本](../tools/verify_lists.py)先核对两份 SHA-256 和 [480 个正则样本的固定摘要](../tools/verify_regex.py)。通过标准输入把列表和样本送入临时构建的 MoonBit JS release 程序。每份列表独立启动 Node 22.23.4，调用一次 `compile_list`。下表仅含汇总，不分发原文或派生样本。

| 指标 | EasyList | EasyPrivacy |
| --- | ---: | ---: |
| SHA-256 | `bd22a91f04efcb2d50bd64ed11812b3530835241e2d742b635e1f5a134f77c70` | `eccbdfcb91bfcccb84fb86cfc8ebbdbc9333a021b2a9ff4b7fc49f27e6fa51b9` |
| lines | 86,492 | 58,047 |
| blank | 0 | 0 |
| comments | 277 | 782 |
| headers | 1 | 1 |
| blocking | 60,467 | 56,300 |
| allowing | 753 | 864 |
| cosmetic_hiding | 23,971 | 2 |
| cosmetic_allowing | 343 | 0 |
| duplicates | 1 | 5 |
| unsupported | 679 | 91 |
| invalid | 0 | 2 |
| skipped_exceptions（子集） | 1 | 2 |
| regex_rules（子集） | 23 | 7 |
| 编译 ms | 352.379 | 261.573 |
| 120 对请求和页面 ms | 23.729 | 5.190 |

| DiagnosticCode | EasyList | EasyPrivacy |
| --- | ---: | ---: |
| UnsupportedCosmetic | 352 | 51 |
| UnsupportedDomain | 316 | 1 |
| UnsupportedAction | 10 | 26 |
| UnsupportedOption | 1 | 13 |
| InvalidDomain | 0 | 2 |
| DuplicateRule（告警） | 1 | 5 |
| 其他各代码 | 0 | 0 |

**二进制往返。** 同一输入导出的 MADB v1 在 EasyList 上为 3,959,238 字节，在 EasyPrivacy 上为 3,230,809 字节。脚本加载并重新导出后逐字节比较，核对重载引擎的全部 480 个正则样本和两组各 120 对请求及页面。结果一致。快照只包含已接受的规则，两份报告仍为 `complete=false`。上表的编译与查询计时不含快照操作。

**复核前后。** 基线的未支持、无效、跳过例外分别为 688 / 4 / 3 和 92 / 2 / 2。EasyList 新识别 6 条仅含域范围和选项的规则、3 条含内部字面竖线的普通模式和 4 条单标签范围。EasyPrivacy 新识别 1 条带域范围的空目标规则。两份快照合计恢复 14 条，其中两条例外。

**剩余诊断。** EasyList 包含 301 条元素模拟、6 条扩展伪类、45 条 CSS 声明块、316 条实体通配范围、8 条重写、2 条 CSP 动作和 1 条 CSP 例外。EasyPrivacy 包含 46 条脚本片段、4 条样式动作、1 条文本伪类、1 条实体通配范围、23 条重定向、1 条重写、2 条 CSP、10 条优先级选项、1 条方法选项和 2 条例外（重定向控制、禁用规则）。另有 2 条包含 IPv6 范围，按本库的域名约束记为无效。逐类复核未发现其他属于本版范围的拒绝项。

**计时口径。** 上表为 v0.2.3 本地复跑结果，排除构建、文件读取、样本构造、诊断输出和校验。预索引无条件通用 CSS 与线性归并上线后，EasyList 120 对页面查询（累计 1,635,840 个选择器）从此前每页重建哈希并排序的 `483.285 ms` 降至 `23.729 ms`（实测提速 **20.4×**）。查询对 120 个预构造请求及来源页面分别求策略、网络证据和完整选择器结果，覆盖 15 种资源。计时外再对比自动策略结果。EasyList 有 24 次拦截、0 次放行、累计 1,635,840 个选择器，EasyPrivacy 为 6、0、240。整表中的 23 + 7 条正则各测 16 个样本，全部与固定 Node 参考值相同。合成批次只检查这一组行为，不能据此估计真实流量拦截率。独立 Native 测量见[五轮基准](benchmarks.md)。

## 许可与归属

- `moon-adblock` 采用 [Apache-2.0](../LICENSE)，运行依赖 [moonbitlang/regexp 0.3.7](https://github.com/moonbitlang/regexp.mbt) 的模块清单也声明 Apache-2.0。
- [eyeo 扩展包](https://www.npmjs.com/package/@eyeo/webext-ad-filtering-solution/v/5.0.0)声明 GPL-3.0，内附 [adblockpluscore](https://gitlab.com/eyeo/adblockplus/abc/adblockpluscore) 声明 GPL-3.0-only。[Ghostery](https://www.npmjs.com/package/@ghostery/adblocker/v/2.20.3) 声明 MPL-2.0。两者只用于本地离线对照，未嵌入库或提交第三方实现。
- EasyList 与 EasyPrivacy 归 [The EasyList authors](https://easylist.to/)。按其[仓库许可说明](https://easylist.to/pages/licence.html)，除另有说明外，可选 GPL-3.0-or-later 或 CC BY-SA 3.0-or-later。外部订阅可能另有条款。列表由审计者自行提供。

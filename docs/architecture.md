# v0.2.3 引擎架构

同一份规则可以从订阅文本编译，也可以从 MADB v1 快照恢复。两条路径都把带原始行号的规则交给 `build_engine`。索引只决定检查哪些候选，最终证据由完整匹配和行号归并决定。

## 从输入到重放

```mermaid
flowchart TD
  text["订阅文本"] --> read["read_list 逐行定位、去重和解析"]
  read --> strict["compile 遇致命诊断拒绝整表"]
  read --> partial["compile_list 按行导入并返回 ListReport"]
  read --> inspect["inspect 只返回诊断"]
  partial --> report["统计、完整性、跳过例外与 format_report"]
  strict -->|"通过"| rules["两组按原行号升序排列的规则"]
  partial -->|"已接受的行"| rules
  rules --> build["build_engine"]
  build --> net["网络 RuleIndex"]
  build --> flags["页面例外 RuleIndex"]
  build --> css["CosmeticIndex"]
  rules --> write["Engine::to_bytes 去重字符串并写入校验和"]
  write --> bytes["MADB v1"]
  bytes --> load["Engine::from_bytes 校验字段并重编译正则"]
  load -->|"验证通过"| rules
  request["请求与来源 URL、资源、party 或 PSL"] --> req["Request"]
  req --> page["Page"]
  page --> policy["page_policy / page_policy_with_context"]
  flags --> policy
  policy --> inherit["PageSession 或显式 PagePolicy::merge"]
  inherit --> evidence["explain / explain_with_policy"]
  inherit --> hide["按选择器归并隐藏与例外行"]
  req --> evidence
  net --> evidence
  page --> hide
  css --> hide
  evidence --> compare["compare 决策变化"]
  hide --> active["cosmetics / cosmetics_with_policy"]
  hide --> explainCSS["explain_cosmetics / explain_cosmetics_with_policy"]
  explainCSS --> output["format_cosmetic_explanation"]
  active --> diff["compare_cosmetics 选择器变化"]
```

`read_list` 以物理行为单位，首行 BOM 计入列号，CRLF 作为一个换行。严格编译允许重复规则告警。订阅导入会隔离未求值的条件分支，遇到无法支持或无效的行就跳过整行。十类计数互斥，`regex_rules` 和 `skipped_exceptions` 是子集。跳过的例外可能造成误拦，调用方应在激活前检查 `complete` 和例外数。

`Engine` 保留网络和 CSS 两个有序数组，与索引共享规则对象。大桶会按路径重排，同一条 CSS 规则也可能出现在多个桶中。直接遍历原数组可以只写一次每条规则，并使快照不受映射表迭代顺序影响。报告、诊断、原文及公共后缀表不进入快照。

## 候选查找为何不会漏掉命中

```mermaid
flowchart LR
  url["已验证 URL 与小写副本"] --> host["第 1 层：主机桶"]
  host --> dns["DNS 逐级去掉左端标签，IPv4 只查完整地址"]
  dns --> flat["小于 32 条：遍历桶"]
  dns --> paths["至少 32 条：二分 PathGroup 并回退父前缀"]
  url --> grams["第 2 层：枚举小写 URL 的三元组"]
  grams --> posting["访问命中的倒排表，每个键一次"]
  url --> fallback["第 3 层：正则和无必现三元组的规则"]
  flat --> test["检查完整模式、来源域、party 和适用位"]
  paths --> test
  posting --> test
  fallback --> test
  test --> reduce["各类证据取最早行，例外优先"]
  policy["页面策略允许通用隐藏"] --> generic["预先去重的无条件隐藏行"]
  policy --> negative["仅含排除域的隐藏规则"]
  page["页面主机"] --> positive["沿主机后缀访问正向域桶"]
  page --> allow["通用例外"]
  negative --> active["按最具体域筛选，隐藏行和例外行分别取最早值"]
  positive --> active
  allow --> active
  active --> css["抵消例外，按隐藏行归并"]
  generic --> css
```

三层网络候选取并集。某一层命中后还要检查其余层，那里可能有更早的证据或允许规则。页面例外索引使用同一算法，只收录带页面位的网络例外。

1. **主机桶和路径组**。只有 `||` 后的字面主机可验证，且紧接 `^`、`/` 或 `:` 时，才能把它用作必需的主机后缀。部分数值后缀、通配主机和没有边界的模式交给后两层。只有从 `/` 开始到首个 `*` 或 `^` 之前的字面路径可用于剪枝，其余情况用空前缀。大桶按前缀字典序分组，相同前缀的规则占一个半开区间。若某个前缀匹配查询路径，则它也覆盖不大于该路径的最大桶内前缀，因为同一前缀覆盖的字符串连续。二分找到该项后沿父链检查所有祖先，排除不匹配的前驱即可。
2. **最稀有的必现三元组**。扫描普通模式时逐个折叠 ASCII 大写字母，遇到 `*` 或 `^` 就重新计数。每个连续字面段都必须出现在命中的 URL 中，区分大小写的命中做同样折叠后也成立。用 `(a << 16) | (b << 8) | c` 把三个 ASCII 单元打包为整数。第一遍用一个 `Int64` 的高 32 位记录该键上次出现的行号，低 32 位统计含该键的规则数。第二遍只遍历未进入主机桶的规则，每条规则选频率最低的键，同频取整数最小者。查询时遍历整个小写 URL，用两个局部变量记录前两个命中的键，命中第三个不同的键时才创建哈希集合去重。
3. **兜底**。所有正则和缺少三元组的普通模式始终参与。最终谓词检查原始大小写、端口、锚点、分隔符及请求上下文。最坏情况下仍需全扫。
4. **CSS 域索引**。`CosmeticIndex::build` 把带正向域的规则放入 `by_domain` 对应的后缀桶。查询仍按最长匹配域处理排除和重新包含。没有正向域的规则按用途分成无条件隐藏、仅含排除域的隐藏和通用例外三组。

## CSS 选择器与例外证据

`cosmetics_with_policy` 与 `explain_cosmetics_with_policy` 共用 `query_cosmetics`。`cosmetics` 和 `explain_cosmetics` 先自动计算页面策略。若 `$document` 或 `$elemhide` 命中，查询直接返回空集合和 `suppressed_by_policy: true`，保留策略里的具体行号。否则按以下顺序归并。

1. 编译文本和重载快照时，`unconditional_hide` 按行号保存每个无条件通用选择器的首次出现，`unconditional_hide_lines` 提供选择器到行号的查找。`##.ad` 和 `## .ad` 解析出的选择器相同，查询保留较早一行。
2. `$generichide` 以 O(1) 跳过 `unconditional_hide` 和 `generic_scoped_hide` 两组隐藏规则。查询仍检查 `generic_allow` 中的 `#@#` 和命中的域桶，按最具体域名筛选候选，分别保留每个选择器最早的隐藏和例外行。
3. 例外抵消同名隐藏。解释查询取适用的无条件行与范围限定行中较早的一行作为 `hide_line`，独立例外的 `hide_line` 为 `None`。仅解释查询构造 `exempted`，先按 `allow_line` 升序，再按选择器字典序排列。
4. 范围限定的隐藏行更早时，用哈希集合标记要跳过的同名无条件项。只对剩余的范围限定结果排序，再与无条件数组按行号线性归并，得到 `CosmeticResult.selectors` 和 `CosmeticExplanation.active`。若只需返回无条件数组，直接复制一份，调用方修改结果不会影响引擎。

`format_cosmetic_explanation` 先列页面隐藏策略及对应行，再输出仍生效的选择器和例外。`Exempted .account (hide L4 -> allow L5)` 表示第 5 行抵消第 4 行。省略 `hide` 表示在当前策略下没有匹配的隐藏行。MADB v1 已保存每条 CSS 规则的种类和行号，恢复后使用同一套查询逻辑，线格式不变。

## 资源位与跨框架策略

资源选项从左到右计算。默认掩码为 `0x1fff`，低 13 位依次表示 script、image、stylesheet、object、xmlhttprequest、subdocument、font、media、websocket、webrtc、ping、webbundle、other。第 13 至 17 位依次表示 popup、document、elemhide、generichide、genericblock，位号从 0 开始。

首个类型选项是正项时以 0 开始，是负项时以默认掩码开始。正项按位或，负项与该位的反码按位与。中途清零也不重新初始化，其他条件不参与初始化。`$~image,script` 保留字体，`$script,~image` 只保留脚本。`$script,~script,image` 最终只剩图片。严格模式拒绝最终空集，导入模式保留不会命中的零掩码。

`Engine::session(page)` 使用 `page_policy` 以页面本身为第一方来源计算一次策略。`PageSession` 内部保留引擎，公开 `page` 和 `policy`。`decide`、`explain`、`cosmetics` 和 `explain_cosmetics` 方法直接调用对应的 `*_with_policy` 函数。网络请求仍由调用方提供当前页的来源 URL 和请求自身的 `party`。

`PageSession::child(page, party~)` 用 `page_policy_with_context` 匹配子框架的完整 URL，以直接父页为 `source`，使用调用方给出的框架 `party`。新会话以 `self.policy.merge(child_policy)` 对四种例外分别取沿途最早行，父会话保持不变。调用方仍管理框架树，也可直接调用这些显式策略接口。

| 命中的页面例外 | 网络效果 | CSS 效果 |
| --- | --- | --- |
| `document` | 允许子请求和弹窗，保留直接拦截行，允许行取页面与直接例外中最早者 | 清空并标记整页抑制 |
| `elemhide` | 无 | 清空并标记整页抑制 |
| `generichide` | 无 | 跳过无正向范围的隐藏规则，例外仍生效 |
| `genericblock` | 无文档例外时，跳过无正向来源域的拦截规则，直接例外仍生效 | 无 |

`Document` 导航只评估自己的目标，不继承来源页的放行。普通请求按 `Allow`、`Block`、`NoMatch` 的优先级归并。`compare` 只报告决策变化，`compare_cosmetics` 只报告选择器集合变化，均保留调用方输入顺序。

## 浏览器交互演练场

`web/` 使用本地 MoonBit ES 模块，提供 5 套预设。`evaluate_playground` 保留原有八字段输入。省略 `iframe_url` 或留空时使用顶层会话。填写后，`iframe_party_mode` 决定子框架相对父页面的关系，`party_mode` 决定目标请求相对子框架的关系。两者都可使用同一份 PSL 自动推导。

“跨框架策略继承”预设分别展示父页、子框架自身和合并后的策略。两版规则的网络与 CSS 差异来自各自的子会话，MADB 重载也重建同一条会话链。点击证据行号或诊断标题中的 `行号:列号` 可在对应编辑器中选中规则。分享链接把输入和模式以 UTF-8 和 base64url 编码到 `#s=…` 片段，解码失败时加载首个预设。

不超过 65,536 字节的快照附带 `bytes_hex`。下载使用原始字节，篡改测试分别翻转载荷或魔数中的一位，将副本交给 `inspect_snapshot_hex` 和 `Engine::from_bytes`，显示 `ChecksumMismatch` 或 `InvalidMagic`。更大的快照仍执行往返校验。

## MADB v1 线格式

偏移按字节从 0 开始。头部固定为 12 字节，所有多字节头字段用大端序。

| 偏移 | 字节数 | 内容 |
| ---: | ---: | --- |
| 0 | 4 | ASCII `MADB` |
| 4 | 2 | 版本 1 |
| 6 | 2 | 保留标志 0 |
| 8 | 4 | 后续整个载荷的 FNV-1a 32 位校验和 |

初值 `0x811c9dc5`，逐字节异或再乘 `0x01000193`，结果保留低 32 位。校验和用于检测意外损坏，来源认证由调用方负责。格式升级或加载失败时可从可信文本重新编译。

下表的 `u` 表示最短形式的无符号 LEB128，每字节低 7 位装数据，低位组在前，高位为 1 表示后续还有字节。上限为 `0x7fffffff`，第 5 字节至多为 7。`b` 为单字节，`ref` 为用 `u` 表示的字符串编号。

| 顺序 | 编码 |
| --- | --- |
| 字符串池 | `u 个数`，每项为 `u UTF-8 字节数` 和对应字节。0 隐式表示空串，非空串按记录中首次引用的顺序从 1 编号 |
| 网络规则 | `u 条数`，逐条写 `u 行号`、`b 标志`、`u 掩码`、`ref 模式正文`、`ref 主机`、`ref 路径前缀`、域列表 |
| CSS 规则 | `u 条数`，逐条写 `u 行号`、`b 标志`、`ref 选择器`、域列表 |
| 两类记录内的域列表 | `u 个数`，每项为 `ref 域名` 和 `b 排除标记`，0 为包含，1 为排除 |

标志位 0 表示例外，位 1 表示至少一个正向域。CSS 其余位必须为 0。网络位 2 表示区分大小写，位 3 表示右锚。位 4–5 依次用 0、1、2、3 表示任意位置、URL 起始、主机锚、正则。位 6–7 用 0、1、2 表示不限 party、第一方、第三方，3 非法。正则正文不含外层斜线，右锚位、主机和路径提示均为空或零。

**加载检查**

- 先检查头和校验和，再检查每次读取的剩余长度和计数。拒绝非最短整数、非法 UTF-8、重复或未引用的池项、越界或乱序首次引用、尾随数据。两组行号各自严格递增、从 1 起且互不重叠。
- 域名必须有效且小写，同一规则内不得重复。核对正向域标记、资源掩码、普通模式字符和大小写。由模式重新推导索引提示并比较，避免伪造的主机或路径导致漏查。选择器须非空、已去首尾空白并通过 `unsupported_selector`。正则重新走 `compile_regex` 和[同一套方言与预算检查](compatibility.md#正则方言与预算)，不读取外部 VM 指令。
- v1 读取上限为 1,048,576 个非空池项、合计 1,048,576 条规则、2,097,152 个域引用。单串至多 65,536 个 UTF-16 单元，池和展开引用各至多 67,108,864 个单元，全部正则展开成本至多 1,048,576。超出读取预算的超大引擎应保留文本加载路径。
- 缺字节返回 `Truncated`。魔数、版本或校验和不符分别返回 `InvalidMagic`、`UnsupportedVersion`、`ChecksumMismatch`。校验和先于载荷解析，因此截断载荷通常先触发校验失败。正则失败返回 `InvalidRegex`，其他结构错误或未知头标志返回 `CorruptPayload`。

## 验证层次

| 层次 | 验证范围 |
| --- | --- |
| 单元与格式边界 | 锁定跨后端字节向量、所有截断位置、重算校验和的变异、正则预算、UTF-16 指针、README 代码与示例输出 |
| 独立全扫 | 10,000 组固定种子输入和各自乱序，加上 400 组混合输入与反序，共 20,800 次。按原文顺序扫描两遍 CSS，先记最早隐藏行，再记最早例外行。逐字段核对原引擎和 MADB v1 重载后的网络证据、策略、选择器及例外 |
| 外部实现 | eyeo core 109 例通过。Ghostery 38 例中 34 例一致，4 例正负域嵌套差异单独断言，详见[对照记录](compatibility.md#独立对照) |
| 固定订阅 | [审计脚本](../tools/verify_lists.py)核对两份外部文本摘要、互斥计数和诊断。重载后重新序列化并比对字节，再对照 480 个正则样本和每份 120 对请求及页面。仓库只记录汇总 |

## 模块地图

| 文件 | 职责 |
| --- | --- |
| `model.mbt`、`show.mbt` | 值类型、请求验证、内部规则和引擎、可读输出 |
| `url.mbt`、`psl.mbt` | URL 与 IPv4 校验、公共后缀和 party 推导 |
| `list.mbt`、`parse.mbt`、`resource.mbt` | 逐行导入和统计、类型与域选项、资源位 |
| `pattern.mbt`、`regex.mbt` | 普通模式、索引提示、通配匹配、正则预检和 VM |
| `index.mbt`、`match.mbt`、`explain.mbt` | 构建网络索引、完整谓词、决策和行号归并 |
| `page.mbt`、`cosmetic.mbt` | 页面策略、`PageSession`、CSS 解析、域索引、选择器与例外证据、集合比较 |
| `snapshot.mbt`、`replay.mbt`、`format.mbt` | 快照读写、网络重放、诊断和变化报告 |
| `cmd/demo/main.mbt`、`cmd/audit/main.mbt` | 四个匹配场景、候选订阅审计 |
| `cmd/web/main.mbt`、`cmd/web/web_test.mbt`、`web/` | 浏览器 ES 模块桥接（`evaluate_playground` / `inspect_snapshot_hex` / `version`）与零后端交互演练场（`web/` 经 `.moonignore` 排除于发包之外） |
| `readme_test.mbt`、`tools/verify_readme.py` | 在四后端编译执行快速上手测试，并在 CI 中核对 README 代码块与测试源码逐字一致 |
| `api_test.mbt`、`moon_adblock_test.mbt`、`boundaries_test.mbt` | 公开类型与输出、端到端行为、输入边界 |
| `list_test.mbt`、`resource_test.mbt`、`pattern_test.mbt` | 导入统计、按序类型运算、模式与正则 |
| `url_test.mbt`、`psl_test.mbt`、`page_test.mbt`、`cosmetic_test.mbt` | URL、公共后缀、页面策略、CSS |
| `snapshot_test.mbt`、`format_test.mbt` | 二进制协议与损坏输入、报告边界 |
| `match_wbtest.mbt`、`index_wbtest.mbt`、`differential_wbtest.mbt` | 域名边界、候选完备性、固定种子独立全扫 |
| `abp_test.mbt`、`ghostery_test.mbt`、`performance_wbtest.mbt` | 两套离线参考案例和[性能基准](benchmarks.md) |

## 关键工程取舍与实测复盘

1. **复用官方正则库并前置静态预算，而非手写 NFA**：主库引入官方 `moonbitlang/regexp@0.3.7` 处理 `/.../` 规则，在调用编译前由 [regex.mbt](../regex.mbt) 显式拦截环视、反向引用、超长正文、深层嵌套和超展开量，不支持的语法直接诊断拒绝，绝不静默降级为字面串。在固定快照 `202612280511` 的 30 条真实正则 × 16 样本（480 次）上，四后端结果与 Node 及 eyeo 100% 一致；边界测试还抓出极端扁平多分支正则在 Wasm 下的递归栈溢出，随后补齐 128 个分支运算符上限（真实订阅最大为 31）。
2. **以 eyeo `adblockpluscore` 为主参照，诚实暴露与 Ghostery 的已知差异**：三层 `domain=` 正负嵌套（正向父域、排除子域、重新包含孙域）在 eyeo 与 Ghostery 2.20.3 上语义不同。本库遵循 ABP 最具体域名优先语义，与 eyeo 109/109 全量一致，同时在 [ghostery_test.mbt](../ghostery_test.mbt) 和 [compatibility.md](compatibility.md) 中单独断言并文档化这 4 处差异，避免调用方跨引擎迁移时踩坑。
3. **MADB v1 宁可重载校验也不信任原始字节，用零分配兼顾安全与速度**：`Engine::from_bytes` 不会盲目相信线上的主机/路径提示、域名、CSS 选择器或正则，而是通过 `is_ascii_lowercase`、`matches_index_hints`、`valid_host` 和无临时拷贝的 `unsupported_selector` 在原地完成全部语义复核，并设置字符串总量、域名引用数和累计正则展开预算，杜绝畸形快照绕过索引或触发内存放大。
4. **用真实 14 万行大表反推规则解析盲区**：在内存导入 EasyList（86,492 行）与 EasyPrivacy（58,047 行）并逐类核查诊断代码后，识别并恢复了 14 条此前误拒的合法规则（带 `domain=` 的空目标规则、单标签域范围及导入模式下的内部字面竖线），将 EasyList 非法行降至 0、跳过例外降至 1 条明确的 `$csp=` 动作例外。
5. **跨后端验证**。Ubuntu、macOS 和 Windows 的 CI 作业在四个后端依次运行 Debug 和 Release 测试，均以 `--deny-warn` 拒绝警告。每轮包含 20,800 次独立全扫差分和两组参考用例。本地对 Wasm 核心库执行行覆盖检查，手动触发 CI 时另行复核两套外部参考实现。

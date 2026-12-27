# moon-adblock

当规则表删掉一条例外，哪些原本正常的请求会被拦截？这个 MoonBit 库把同一批结构化请求交给新旧两份自建列表，输出决策发生变化的请求及对应规则行。

模块名为 `fanren754/moon_adblock`，当前为开发版本，尚未发布。主库仅依赖 MoonBit 标准库。下面的命令在包含 `moon.mod` 的目录运行。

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
| `request` | 校验请求编号、主机和路径，返回 `Result[Request, RequestError]`。调用方负责 URL 拆分和第一方、第三方判定。 |
| `inspect` | 返回诊断列表，每行至多一条。行、列从 1 开始，列按 UTF-16 单元计算。 |
| `compile` | 有致命诊断时返回 `Err` 和诊断列表。重复行仅告警，编译保留首次出现的行。 |
| `rule_count` | 常数时间返回去除空行、注释、完全重复项后的规则总数，含例外。 |
| `decide` | 任一例外匹配时返回 `Allow`，其次为 `Block`，没有规则匹配时为 `NoMatch`。 |
| `explain` | 同时给出决策和最早匹配的拦截、例外行号，未命中的行号为 `None`。 |
| `compare` | 输入两个编译成功的引擎和请求数组，返回有变化的 ID 与前后证据。保留输入顺序，忽略只变行号的情况。 |

公开值类型支持 `Eq`、`Show` 和 `Debug`。打印请求会显示路径、查询串和编号，请勿将敏感请求写入公开日志。`Engine` 内部结构保持私有。

## 支持的规则

- 编号全为空白时返回 `EmptyId`，其他含控制字符的编号返回 `InvalidId`。保留有效编号中的空格，便于调用方关联原始记录。
- 使用 ASCII DNS 名，至少两段，允许已转成 Punycode 的标签。请求路径以 `/` 开头，可带查询串。主机和路径忽略 ASCII 大小写，保留百分号编码。输入不含协议、端口、片段或用户信息。
- `||example.net^` 匹配目标主机及其子域，不匹配 `badexample.net`。`||example.net/login.js` 还要求路径以该字面串开头，因而也匹配 `/login.js.bak`。前置 `@@` 表示例外。单独命中例外也返回 `Allow`，拦截行号为空。删除这条例外会报告 `Allow → NoMatch`，即使两种情况下调用方都允许下载。
- `# moon-adblock

当规则表删掉一条例外，哪些原本正常的请求会被拦截？这个 MoonBit 库把同一批结构化请求交给新旧两份自建列表，输出决策发生变化的请求及对应规则行。

模块名为 `fanren754/moon_adblock`，当前为开发版本，尚未发布。主库仅依赖 MoonBit 标准库。下面的命令在包含 `moon.mod` 的目录运行。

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
| `request` | 校验请求编号、主机和路径，返回 `Result[Request, RequestError]`。调用方负责 URL 拆分和第一方、第三方判定。 |
| `inspect` | 返回诊断列表，每行至多一条。行、列从 1 开始，列按 UTF-16 单元计算。 |
| `compile` | 有致命诊断时返回 `Err` 和诊断列表。重复行仅告警，编译保留首次出现的行。 |
| `rule_count` | 常数时间返回去除空行、注释、完全重复项后的规则总数，含例外。 |
| `decide` | 任一例外匹配时返回 `Allow`，其次为 `Block`，没有规则匹配时为 `NoMatch`。 |
| `explain` | 同时给出决策和最早匹配的拦截、例外行号，未命中的行号为 `None`。 |
| `compare` | 输入两个编译成功的引擎和请求数组，返回有变化的 ID 与前后证据。保留输入顺序，忽略只变行号的情况。 |

公开值类型支持 `Eq`、`Show` 和 `Debug`。打印请求会显示路径、查询串和编号，请勿将敏感请求写入公开日志。`Engine` 内部结构保持私有。

## 支持的规则

- 编号全为空白时返回 `EmptyId`，其他含控制字符的编号返回 `InvalidId`。保留有效编号中的空格，便于调用方关联原始记录。
- 使用 ASCII DNS 名，至少两段，允许已转成 Punycode 的标签。请求路径以 `/` 开头，可带查询串。主机和路径忽略 ASCII 大小写，保留百分号编码。输入不含协议、端口、片段或用户信息。
- `||example.net^` 匹配目标主机及其子域，不匹配 `badexample.net`。`||example.net/login.js` 还要求路径以该字面串开头，因而也匹配 `/login.js.bak`。前置 `@@` 表示例外。单独命中例外也返回 `Allow`，拦截行号为空。删除这条例外会报告 `Allow → NoMatch`，即使两种情况下调用方都允许下载。
-  仅作选项分隔符，路径里不能含字面 `# moon-adblock

当规则表删掉一条例外，哪些原本正常的请求会被拦截？这个 MoonBit 库把同一批结构化请求交给新旧两份自建列表，输出决策发生变化的请求及对应规则行。

模块名为 `fanren754/moon_adblock`，当前为开发版本，尚未发布。主库仅依赖 MoonBit 标准库。下面的命令在包含 `moon.mod` 的目录运行。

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
| `request` | 校验请求编号、主机和路径，返回 `Result[Request, RequestError]`。调用方负责 URL 拆分和第一方、第三方判定。 |
| `inspect` | 返回诊断列表，每行至多一条。行、列从 1 开始，列按 UTF-16 单元计算。 |
| `compile` | 有致命诊断时返回 `Err` 和诊断列表。重复行仅告警，编译保留首次出现的行。 |
| `rule_count` | 常数时间返回去除空行、注释、完全重复项后的规则总数，含例外。 |
| `decide` | 任一例外匹配时返回 `Allow`，其次为 `Block`，没有规则匹配时为 `NoMatch`。 |
| `explain` | 同时给出决策和最早匹配的拦截、例外行号，未命中的行号为 `None`。 |
| `compare` | 输入两个编译成功的引擎和请求数组，返回有变化的 ID 与前后证据。保留输入顺序，忽略只变行号的情况。 |

公开值类型支持 `Eq`、`Show` 和 `Debug`。打印请求会显示路径、查询串和编号，请勿将敏感请求写入公开日志。`Engine` 内部结构保持私有。

## 支持的规则

- 编号全为空白时返回 `EmptyId`，其他含控制字符的编号返回 `InvalidId`。保留有效编号中的空格，便于调用方关联原始记录。
- 使用 ASCII DNS 名，至少两段，允许已转成 Punycode 的标签。请求路径以 `/` 开头，可带查询串。主机和路径忽略 ASCII 大小写，保留百分号编码。输入不含协议、端口、片段或用户信息。
- `||example.net^` 匹配目标主机及其子域，不匹配 `badexample.net`。`||example.net/login.js` 还要求路径以该字面串开头，因而也匹配 `/login.js.bak`。前置 `@@` 表示例外。单独命中例外也返回 `Allow`，拦截行号为空。删除这条例外会报告 `Allow → NoMatch`，即使两种情况下调用方都允许下载。
- 。选项用逗号分隔，选项名只接受规范小写，域名值允许大小写混用。类型有 `script`、`image`、`stylesheet`、`xmlhttprequest`、`subdocument`，多个类型取并集。无类型限制时也匹配 `Other`。可用 `third-party` 或 `~third-party` 限定请求方。
- `domain=example.org|~shop.example.org` 匹配来源主机。最长匹配域名优先，仅有排除项时其他来源默认通过。类型、请求方、来源条件必须同时满足。
- 忽略空行和以 `!` 开头的注释。只忽略文件开头的一个 BOM。支持 LF 和 CRLF，裸回车与列表头会报错。去掉行首尾空格和制表符后，文本完全相同才算重复，大小写不同的行单独计数。单行最多 4,096 个 UTF-16 单元。未知选项、冲突、通配符、正则、元素隐藏及 `$document` 等超出范围的语法会使编译失败。

规则集使用 [Adblock Plus 文档](https://help.adblockplus.org/adblock-plus-help-center/how-to-write-filters) 所述语法的受限子集，适用于自己维护的列表。请勿直接加载整份 EasyList。库不提供浏览器拦截、网络下载、公共后缀计算或抓取许可检查。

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

本地验证使用 Windows x64，`moon` 和 `moonrun` 为 `0.1.20261218 (6ec65ea)`，`moonc` 为 `v1.0.0-rc3+59b6157b9`。全后端测试需要 Node.js 和原生编译环境。[CI](.github/workflows/ci.yml) 在 Ubuntu 上使用 MoonBit 的稳定发布通道，记录每次实际版本。

```sh
moon version --all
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

[五轮实测数据与测试方法](docs/benchmarks.md)覆盖 1,000 和 10,000 条合成规则。对 10,000 条规则重放 120 个请求，分散到 5,000 个域名时索引匹配耗时中位数为 81.75 µs，集中在同一主机时为 8.99 ms。建表耗时单列，以上结果不代表真实网络延迟。

## 许可证

[Apache-2.0](LICENSE)。本库独立实现，未内置第三方订阅列表。

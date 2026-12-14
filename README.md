# aelir stage0 —— 手写汇编的编译器

这是 Aelir 语言的第一级编译器：`compiler.s`，一份 **x86-64 汇编**写的、面向 macOS / Mach-O 的编译器。
它把 `aelir` 源码编成 AT&T/Intel 汇编文本，再交给系统 `clang` 出一条原生可执行文件。

它的意义不在性能，而在于**起点**：Aelir 没有从 C 或 OCaml 借任何东西，stage0 是纯手写的，
stage1（`../s1/`）是用 Aelir 自己写的完整编译器，由 stage0 编出来，之后再自我编译。

## 依赖

* macOS（Intel / Apple Silicon，Rosetta 下也能跑 x86-64 产物）
* `clang`（只用来汇编 `.s` 和链接，不编 C 源码）
* 无第三方库、无 Python、无网络

## 三条命令

```sh
sh build.sh                     # compiler.s → ./aelirc
./run.sh examples/arith.ael     # 编一个程序并立刻运行
sh tests/run.sh                 # 回归：13 个用例，逐字节比 stdout
```

`run.sh` 后面的参数会原样传给程序：

```sh
./run.sh examples/arith.ael 3 4
```

单独两步也行（流水线就两段）：

```sh
./aelirc in.ael out.s
clang -o prog out.s runtime.s
./prog
```

## 目录

| 路径 | 是什么 |
|---|---|
| `compiler.s` | stage0 编译器本体，约 6,700 行汇编，单文件 |
| `runtime.s` | stage0 配套运行时：`bal` 打印、`cha` 字符串输出、浮点换算等内建，汇编写的 |
| `build.sh` / `run.sh` | 上面那些命令的壳 |
| `lib/math.ael` | 纯 Aelir 的整数小工具（`abs` / `min` / `max` / `mod` / `dcm` / `pot` / `rad` / `pri`），`uti` 直接引 |
| `examples/` | 三个能跑就懂的样例：`arith` / `float` / `struct` |
| `tests/cases/` | 13 组 `.ael` + `.out`，覆盖下面这张子集表 |
| `tests/run.sh` | 回归壳：编→汇编→链接→跑→比输出 |

## 语法子集（stage0 认识的东西）

关键字全部三个字母，祖鲁语 + 拉丁语，**没有英文**：

| 关键字 | 含义 |
|---|---|
| `ino` | 整数（声明 `ino x` / `ino x = 3` / `ino a[4]`；也用来写返回类型） |
| `cha` | 字符串（只能当**字面量**喂给内建，没有 `cha s = "…"` 这种变量） |
| `nta` | 浮点变量声明 |
| `isa` | 结构体定义与实例（`isa Pt:` 定字段，`isa Pt p` 建变量，`isa Pt ps[4]` 建全局数组） |
| `uma` / `kun` | if / else |
| `nge` | while（条件为真就一直跑，没有 break/continue） |
| `buy` | return；`buy 0` 就是正常退出 |
| `ngi` | “非安全”块（解引用指针要在里面写） |
| `uti` | 文本包含，`uti "lib/math.ael"`，路径相对**源文件**所在目录 |

内建（由 `runtime.s` 提供）：`bal`（打印一个整数 + 换行）、`cha`（打印字符串，**不换行**）、
`fra`（打印浮点）、`bha` / `nud` / `bud` / `hla` / `imi` / `khi` / `fak`（其余内建，语义看 `runtime.s` 里的符号表）、`guqula` / `engeza` / `hlukanisa` / `phendula` / `fanisa`（浮点转换与运算）。

表达式：`+ - * / %`、`== != < <= > >=`、`&& ||`、括号、函数调用、数组下标 `a[i]`、字段 `p.x`、取地址 `&x`。
除法向零截断，`%` 的符号跟被除数走（`-7 % 3 == -1`）。

## 硬限制（都是真的边界，不是懒）

| 限制 | 数值 / 说明 |
|---|---|
| 函数形参 | **最多 6 个**，超了直接报错 `函数参数最多 6 个 —— 这是 stage0 的限制` |
| 字符串 | 只有字面量，没有字符串变量、没有拼接函数；要拼就连续 `cha("a") cha("b")` |
| 指针 | `&x` 能取，但解引用与指针算术基本不可用，`ngi` 目前更接近“透明块” |
| 浮点 | 只有 `nta` 声明 + `fra` 打印 + 那五个换算内建；没有浮点字面量（`1.5` 不认） |
| 结构体 | 字段数没有报错上限，20 字段的 `struct20` 在大仓库里也能过；按值传参、全局结构体数组都可用 |
| 逻辑非 | `!` 不是有效前缀，`bal(!1)` 会静默给 0 —— 用 `== 0` 代替 |

超过这些边界的写法不是 bug，是**该往 stage1 走**：`../s1/` 那套 `tests/cases/`（55 个用例、110 个文件）
里绝大多数只能由 stage1 / stage2 编，S0 只认得其中一小撮。本目录的 13 个用例是**重新按 S0 的真实子集写的**，
不是为了凑数从大仓库里搬过来的——搬过来的那几个（`arith` / `float` / `struct`）确实在 S0 下逐字节一致。

## 测试怎么算通过

`tests/run.sh` 的判据很硬：程序 stdout 必须和 `tests/cases/NAME.out` **逐字节相同**（命令替换会吃掉末尾换行，
这是 shell 的老规矩，不算放水）。编译失败、汇编失败、链接失败、输出不一致，四种都算失败并打印前几行日志。

当前基线：**13 通过 / 0 失败**。

## 和 stage1 的关系

```
compiler.s ──clang──▶ aelirc ──▶ out.s ──clang─┬─▶ 可执行（本目录，stage0 单机可跑）
                                              │
                                   ../s1/*.ael ─┘──▶ s1（stage1 编译器）──▶ s2 ──▶ s3
```

stage0 只做“把语言从无到有地举起来”这一件事。自举链、IDE、浏览器、微内核都在父仓库的
`s1/`、`kernel/` 里，跟这个目录无关，删了也不影响 s0 独立构建。

## 许可

《Aelir 个人非商用许可 v1.0》（APNCL-1.0），版权归 Aelir。个人非商用免费；
任何个人或企业的商用须先取得付费书面授权。对外分发的修改版不得使用 Aelir 名称
与 `.ael` 扩展名。全文见 `LICENSE`（中文为准）、`LICENSE.en`（英文对译）；
源文件头声明模板与 SPDX 字段写法见 `LICENSE-HEADER.txt`。
商业授权联络：chujingchen111@icloud.com

---

_最后核对：2026-12-03。_

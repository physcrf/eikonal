# eikonal 代码风格规范

这份规范是**可执行**的 ✓：`tools/check-style.py` 就是它的实现，
`python3 tools/check-style.py` 退出码非零即表示有**机械问题** ✓。

```sh
python3 tools/check-style.py                 # 只查主体（我们自己的代码）
python3 tools/check-style.py --scope=all     # 连 eikonal.mcclim / eikonal.sdl2 / 辅助项目一起查
python3 tools/check-style.py --fix           # 自动修机械问题（只有机械类会被改 ✓）
```

---

## 1. 机械规则（强制 ✓，`--fix` 可自动修）

| 规则 | 说明 |
|---|---|
| 不用制表符 | 一律用空格缩进 ✓ |
| 行尾不留空白 | |
| 文件以换行结尾 | |
| 换行统一 `LF` | 不要 CRLF ✓ |
| 括号必须配平 | **整文件扫描** ✓ —— 逐行数括号会漏掉 `#|块注释|#`（可嵌套）、跨行字符串、`#\(` 这类字符字面量 ✗，从而误报（实测踩到过 ✓） |

当前状态（主体 167 个 `.lisp`）：**全部为 0** ✓。
（`--fix` 那一步顺带查出并修掉了 `dev/repl/probe-ppm.lisp` 里一个**真实的**多余右括号 ✗ —— 那个脚本原本根本读不进去 ✓。）

## 2. 结构规则（新写/改动的文件必须满足 ✓）

| 规则 | 说明 |
|---|---|
| 文件头注释 | 文件开头用 `;;;` 说明**这个文件是干什么的** ✓；不要只写文件名 ✗ |
| `in-package` / `defpackage` 靠前 | 必须出现在**前 3 个顶层 form** 内 ✓（有的文件先写 `(eval-when (...) ...)` 再 `in-package` ✓，所以不要求是第一个 ✗） |
| 行宽 | 超过 **120** 列报错 ✓；写代码时以 **100** 列为目标 ✓ |
| 不要单独成行的右括号 | `)` 收尾要跟在内容同一行 ✓ |
| 注释语言**同一文件内不混用** | 一个文件里要么中文注释、要么英文注释 ✓；中英混排难读 ✗ |

## 3. 包与系统命名（已全量迁移 ✓，新代码照此办理）

* **系统名**：一律 `eikonal.` 前缀，原 `-` 与 `/` 分层改成 `.` ✓
  （`mcclim-sdl2` → `eikonal.mcclim.sdl2` ✓），
  但 **ASDF 的次级系统必须保留 `/`** ✗（`mcclim/looks` ✓）——
  一个 `.asd` 只能定义主系统与「主系统名/xxx」形式的次级系统 ✓。
* **包名**：一律 `eikonal.` 前缀 ✓；**短别名**（`climi`、`climb`、`cst`、
  `print-items`、`base`、`frame`、`utils` …）是**刻意保留**的 ✓，不要删 ✗。
* **字符串包名区分大小写** ✗：名字写成 `"FOO"` 的包，其名就是大写 ✓；
  写成 `#:foo` 的包，名字是 reader 转成的大写 `FOO` ✓；写成 `"foo"` 才是小写 ✓。
  改包名时**必须镜像原写法** ✓（这一条在迁移时踩过两次 ✗）。
* 包前缀引用（`clim:foo`）用**新名** ✓；包指示符（`in-package`、`:use`、
  `:import-from`、`:local-nicknames` 的**第二个**元素）也用新名 ✓；
  但 `(:export #:foo)`、`(:shadow #:foo)` 里的**符号名不能动** ✗。

## 4. 注释与文档

* 注释解释**为什么**，而不是复述代码 ✓。
* 记录踩过的坑时，写清楚**现象 + 原因 + 结论** ✓，并标注 ✗/✓ 便于速读 ✓。
* 提交信息同样按这个原则写：先说做了什么 ✓，再说为什么这样做 ✗，最后写验证方式 ✓。

## 5. 目录约定

**目录名一律小写、用连字符、不要用点** ✓：

* 小写 ✓（`tools/lowercase-dirs.py` 可自动检查与执行 ✓）；
* 词间用 **`-`**，例如 `text-editing/`、`utilities-print-items/` ✓；
  **不要写成 `text.editing/`** ✗ —— 名字里带点会被误读成「`text/` 下的 `editing/`」，
  在 shell 补全、文档引用、口头沟通里都要多解释一句 ✓（用户就是这么被绊到的 ✓）；
* 唯一例外是 `TeXmacs/` —— 它是只读的源码参考 ✓，保持上游原样 ✓，
  以及各项目自带的 `.github/` 这类隐藏目录 ✗（标准写法，不动 ✓）。

注意：**系统名与包名里的点不受此限** ✓ —— 那里 `.` 是 ASDF 的次级系统分隔符
（`eikonal.text.editing/test` ✓）与包命名习惯 ✓，与目录名是两码事 ✓。

```
eikonal/                     项目主体（原 climacs-2）
eikonal/code/                主体源码（含 gui/ syntax/ extensions/ …）
eikonal/dev/                 开发工具链（repl 脚手架、audits 审计脚本）
eikonal/documentation/       文档
eikonal/papers/              论文
eikonal/tools/               本项目的工具（改名脚本、风格检查器 …）
eikonal/mcclim/      原 McCLIM
eikonal/sdl2/        原 cl-sdl2
eikonal/cluffer/ esclados/ eclector/ …   其余辅助项目
eikonal/utilities/           同类工具的归拢处（print-items/、print-tree/ …）
eikonal/TeXmacs/             参考实现，只读，不进仓库（名字保持原样 ✓）
```

注意：`.asd` 里的**组件名必须与目录名一致** ✗ —— ASDF 在大小写敏感的文件
系统上按字符串找目录 ✓，改目录而不同步改组件名，构建立刻断 ✓。

## 6. 尚未清完的结构类欠账（可见、可逐步还 ✓）

主体当前的结构类统计（`python3 tools/check-style.py --quiet` ✓）：

| 项目 | 数量 | 说明 |
|---|---|---|
| 缺文件头注释 | 120 | 多为上游 Second-Climacs 的旧文件 ✓，改动它们时补上 ✓ |
| 前 3 个 form 里没有 in-package | 49 | 多数是纯数据/宏定义文件 ✓，逐个确认 ✓ |
| 超长行 | 2 | 其中 `symbols-unicode.lisp` 是**生成**的数据表 ✓，改生成器而不是手改 ✗ |
| 注释中英混用 | 1 | 只算「成句的中英注释各 ≥5 行」✓；中文注释里夹命令行示例不算混用 ✗ |

**执行策略**：机械类**强制** ✓（主体已是 0 ✓）；结构类对**新写与改动的文件**强制 ✓，
上面这批旧文件按「谁动谁清」逐步还账 ✓ —— 不搞一次性大重构 ✗。

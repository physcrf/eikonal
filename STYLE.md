# eikonal 代码风格规范

这份规范是**可执行**的 ✓：`tools/check-style.py` 就是它的实现，
`python3 tools/check-style.py` 退出码非零即表示有**机械问题** ✓。
它是按需工具，不是门禁：退出码非零是信息，不阻断提交（见
[`documentation/no-gates.md`](documentation/no-gates.md)）。

```sh
python3 tools/check-style.py                 # 只查主体（我们自己的代码）
python3 tools/check-style.py --tracked       # 只查 git 跟踪的文件（手动/记账；2026-11-23 起不进日常探针）
python3 tools/check-style.py --scope=all     # 连 eikonal.clim / eikonal.sdl2 / 辅助项目一起查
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
| 括号必须配平 | **整文件扫描** ✓ —— 逐行数括号会漏掉 `#|块注释|#`（可嵌套）、跨行字符串、`#\(` 这类字符字面量、`|#|` 这类多字母转义符号 ✗，从而误报（实测踩到过 ✓） |

当前状态（2026-12-07 实测，`--tracked`）：**不为 0**。最近一次是 43/567 个文件
（mixed-comment-lang 22、long-line 20、lone-paren 13、trailing-ws 4，另有
no-in-package / no-header / dup-definition 各 1）；条数以
`python3 tools/check-style.py --tracked` 的输出为准，不在本文抄写。这些是**记账项**，
不进日常探针；要清时手动跑 `python3 tools/check-style.py --tracked`，别把它当提交按钮。
（2026-11-04 起退出码**两类都算**；2026-11-23 起记账类退出日常探针。）
（`--fix` 那一步顺带查出并修掉了当时一个探针脚本里**真实的**多余右括号 ✗ —— 那个脚本原本根本读不进去 ✓。）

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
  （`eikonal.clim.sdl2` → `eikonal.clim.sdl2` ✓），
  但 **ASDF 的次级系统必须保留 `/`** ✗（`clim/looks` ✓）——
  一个 `.asd` 只能定义主系统与「主系统名/xxx」形式的次级系统 ✓。
* **包名**：一律 `eikonal.` 前缀 ✓；**短别名**（`climi`、`climb`、`cst`、
  `print-items`、`base`、`frame`、`utils` …）是**刻意保留**的 ✓，不要删 ✗。
* **字符串包名区分大小写** ✗：名字写成 `"FOO"` 的包，其名就是大写 ✓；
  写成 `#:foo` 的包，名字是 reader 转成的大写 `FOO` ✓；写成 `"foo"` 才是小写 ✓。
  改包名时**必须镜像原写法** ✓（这一条在迁移时踩过两次 ✗）。
* 包前缀引用（`clim:foo`）用**新名** ✓；包指示符（`in-package`、`:use`、
  `:import-from`、`:local-nicknames` 的**第二个**元素）也用新名 ✓；
  但 `(:export #:foo)`、`(:shadow #:foo)` 里的**符号名不能动** ✗。
* **不要用大小写区分语义** ✗：CL reader 默认把符号转成大写，`bmatrix` 与 `Bmatrix`
  是**同一个符号** ✓。变体用 `*` / `+` 后缀：`bmatrix` / `bmatrix*`、`wide` / `wide*`，
  不要用 `Bmatrix` ✗。
* **同名定义不重复**：同一文件里不要重复定义同类的 `DEFUN` / `DEFCLASS` /
  `DEFPARAMETER` 等（大小写不敏感；`DEFMETHOD` 重载不算，类名与函数名分属不同命名
  空间）；同一 `DEFPACKAGE` 的 `:export` / `:import-from` 也不要重复符号。
  `check-style.py` 报 `dup-definition` / `dup-package-symbol`（结构类）✓。

## 4. 注释与文档

* 注释解释**为什么**，而不是复述代码 ✓。
* 已删除的部件不要在正文/注释里用现在时出现 ✓：`tools/check-retired-terms.py`
  的 `RETIRED` 表是退役术语的唯一真源，删部件时加一行；历史叙述要带
  「已删/不再/旧/原先」这类标记 ✓。
* 记录踩过的坑时，写清楚**现象 + 原因 + 结论** ✓，并标注 ✗/✓ 便于速读 ✓。
* 提交信息同样按这个原则写：先说做了什么 ✓，再说为什么这样做 ✗，最后写验证方式 ✓。

## 5. 目录约定

**目录名一律小写、用连字符、不要用点** ✓：

* 小写 ✓（人工检查；一次性的迁移脚本已删除）；
* 词间用 **`-`**，例如 `text-editing/`、`utilities/print-items/` ✓；
  **不要写成 `text.editing/`** ✗ —— 名字里带点会被误读成「`text/` 下的 `editing/`」，
  在 shell 补全、文档引用、口头沟通里都要多解释一句 ✓（用户就是这么被绊到的 ✓）；
* 唯一例外是仓库外的 TeXmacs 参考源码（不入库，名字保持上游原样 ✓），
  以及各项目自带的 `.github/` 这类隐藏目录 ✗（标准写法，不动 ✓）。

注意：**系统名与包名里的点不受此限** ✓ —— 那里 `.` 是 ASDF 的次级系统分隔符
（`eikonal.text.editing/test` ✓）与包命名习惯 ✓，与目录名是两码事 ✓。

```
eikonal/                     项目主体（原 climacs-2）
eikonal/code/                主体源码（含 gui/ document/ chat/ package/ typesetting/ …）
eikonal/dev/                 开发工具链（repl 脚手架、audits 审计脚本）
eikonal/documentation/       文档
eikonal/documentation/reference/README.md  论文
eikonal/tools/               风格检查器（check-style.py）
eikonal/esclados/ text-editing/ utilities/print-items/
                             收编的依赖项目
../eikonal.clim/             与仓库并列的 CLIM fork（含 SDL2 后端与 sdl2/ 绑定）
../eikonal.harness/          与仓库并列的 harness（默认聊天后端）
```

注意：`.asd` 里的**组件名必须与目录名一致** ✗ —— ASDF 在大小写敏感的文件
系统上按字符串找目录 ✓，改目录而不同步改组件名，构建立刻断 ✓。

## 6. 结构类欠账（主体有记账项；下面是踩过的坑）

2026-12-07 复核：`--tracked` 仍不为 0（见 §1）。2026-11-04 清账时
最后一笔是 6 个文件 16 处，下面的记录保留作当时的现场。
清账时最后一笔是 6 个文件 16 处（当时的例子；`dev/eval/` 已于 2026-11-10 归档）：
长行 11、注释中英混用 4（`code/base/decorations.lisp`、
`code/document/simple-document.lisp`、`code/gui/clim-esa/editor-edit.lisp`、
`dev/check-structure.lisp`）、缺 `in-package` 1。

vendored 的上游项目不在账上 ✗ —— 它们只在 `--scope=all` 里出现（仍有一批机械/
结构问题，**以命令输出为准**，不在这里写死数字 ✓），批量去改等于把上游 diff 搅乱 ✗；
确定要动某个上游项目时，改那个项目的文件本身 ✓。

清账时踩到的四条（都已修 ✓，记在这儿免得再犯 ✗）：

| 现象 | 原因 | 结论 |
|---|---|---|
| `--scope=main` 把 947 个文件全算成主体，退出码恒为 1，`--fix` 还会去改写上游代码 ✗ | 主体判据是「路径段不以 `eikonal.` 开头」，目录改名去掉前缀后对每个文件都成立 ✗ | 主体改成**显式目录**（`code/`、`dev/`、根目录）✓ —— 判据别用「名字特征」✗ |
| `eclector/test/reader/tokens.lisp` 假报「括号不配平（差 4）」✗ | 扫描器不认 `|A#|` 这类多字母转义，里面的 `#|` 被当成块注释开头、一路吞到文件尾 ✗ | 扫描器补 `|...|` 分支 ✓ |
| `dev/` 的 48 个脚本被判「前 3 个 form 里没有 in-package」✗ | 它们是批处理脚本，按设计就跑在 CL-USER ✗ | 显式写 `(cl:in-package #:cl-user)` + 一行说明 ✓ —— 不是给脚本造包 ✗ |
| `run.lisp` 一度被判「注释中英混用」✗ | 它的文件头是英文，补的说明却写成了中文 ✗ | 补注释要跟**该文件自己**的注释语言一致 ✓ |

**执行策略**：机械类**强制** ✓；结构类对**新写与改动的文件**强制 ✓，
改动旧文件时顺手补上它的欠账（「谁动谁清」✓）。清账本身**只补注释与包声明** ✓ ——
不借着清账去重排、重缩进或改代码逻辑 ✗。

## 7. 伪常量与 SBCL 分支（2026-11-24，TD1）

- **`+name+` 用 `defparameter`，不用 `defconstant`。** 这些名字大多是可调参数、默认
  路径、协议版本之类的「伪常量」；`defconstant` 在 SBCL 里重定义同名不同值时要求
  `sb-ext:defconstant-uneql` 重启，热重载/REPL 调试会多一步，而收益只有编译期内联。
  真需要编译期常量的（例如数组维度）在定义处单独说明并加重定义保护，不把这个负担
  扩散到全仓。新代码沿用 `defparameter`；不为了「看起来像常量」而改。
- **只支持 SBCL。** `#-sbcl` 分支没有 CI/自动探针编译过，保留它们只是为了在别的实现上
  至少能读到出错点，不构成兼容承诺；新代码不要再加 `#-sbcl` 门面，需要实现相关接口
  时在注释里写明“实现相关”，并按 EF1 §6 的做法用 `#+sbcl` 包一层。

## 8. 系统命名与依赖（2026-12-01，条件/系统图收口）

- **系统名 = `eikonal.<domain>.<role>`**，例如 `eikonal.conditions`、
  `eikonal.editor.base`。新系统**禁止**用 `core` / `base` / `common` / `utils`
  这类泛名：它们不说明角色，还会和已有的 `eikonal.base`（编辑内核）混淆。
  `eikonal.base` 是历史例外，不为了改名而改名。
- **每个系统必须出现在 `documentation/systems.md`。** 那一页由 `make systems`
  从 `code/**/*.asd` 的 `:depends-on` 生成，`make docs` 检查漂移；不要手抄系统
  清单，也不要靠传递依赖——`packages.lisp` 里 `:import-from` 的每个系统都要在
  对应 `.asd` 的 `:depends-on` 里写全。
- **两个 `api` 要写全名。** `eikonal.api` 是稳定协议面（80 个导出），
  `eikonal.editor.api` 是编辑器/聊天的扩展兼容面；正文不要只写「api」。
- **错误策略看层，不看习惯。** 模型层（`document` / `page` / `buffer` /
  `base` / `file-io` / `conditions`）不许用 `with-noted-errors`；`ignore-errors`
  必须带 `; swallow-ok: <理由>`。GUI 的 `with-noted-errors` 由
  `make error-policy` 的基线棘轮管，只减不增；重画的错误边界在
  `redisplay-frame-pane :around`，不在每个 helper 里。

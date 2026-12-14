# eikonal.math.base

**基本数学命令库**。两层内容：

1. **基本命令（构造器）** —— 在 Lisp 里「写一条数学命令」用的函数：
   `SEQ` / `VAR` / `NUM` / `FRAC` / `SUP` / `SUB` / `RADICAL` / `DELIM` / `MID` /
   `OPERATOR` / `UPRIGHT` / `TEXT` / `SPACING` / `RELATION` / `MATRIX` / `CASES` /
   `ALIGNED` / `OVERLINE` / `UNDERLINE` / `BOXED` / `CANCEL` / `OVERSET` /
   `UNDERSET` / `STACKREL` / `WIDE` / `STYLE` / `COLOR` … 共 60 多个。
   实现仍由 `eikonal.math` 的节点层提供；本包把它们收成**命令面**——扩展命令
   （比如 `eikonal.math.physics`）只用这一层，不再直接 reach 进核心。
2. **命令目录**（`commands.lisp`）—— 把 TeX 本来就有的命令收成一条记录：
   名字 → `MATH-COMMAND`（种类 / 字形 / LaTeX 写法 / 一句话说明）。补全菜单、
   模板调色板、文档与导出都查这一份，不再各查一套字体表。

## 与 physics 的分工

| 系统 | 内容 |
| --- | --- |
| `eikonal.math.base`（本系统） | **TeX 本来就有的基本命令**：构造器 + 命令目录 |
| `eikonal.math.physics` | **物理学新增的命令**（`qty`/`dv`/`bra`/`comm`…），**建在本包上** |

`eikonal.math.physics` 的 `defpackage` 直接 `(:use #:eikonal.math.base)`，
每个命令都是普通函数，用本包的构造器拼出基本节点；它不直接引用 `eikonal.math`。

## 用法

```lisp
(asdf:load-system "eikonal.math.base")

;; 写公式
(eikonal.math.base:frac (eikonal.math.base:var "a")
                        (eikonal.math.base:var "b"))
(eikonal.math.base:seq (eikonal.math.base:var "x")
                       #\=
                       (eikonal.math.base:num 1))

;; 查命令目录
(eikonal.math.base:find-math-command "leq")        ; => MATH-COMMAND
(eikonal.math.base:math-command-kind ...)          ; :symbol / :function / :big / :fence / :structure …
(eikonal.math.base:math-command-latex ...)         ; "\\leq"
(eikonal.math.base:math-command-completion-names)  ; 补全用的名字表
```

别名（`to`/`le`/`ge`/`ne`/`Re`/`Im`/`dots`、键盘写法 `<=`/`>=`/`!=`）先归一到
正式名字；同名撞车时一元算符赢、大算符改用 `big-` 前缀（`cap` 是 ∩，`big-cap`
才是 ⨁ 那种大算符）。

## 测试

`eikonal.math/tests/check-math-physics.lisp` 同时审这一层（目录 + 构造器）与
physics 命令。

## 依赖

- `eikonal.math`：节点层与符号/字体表、LaTeX 名字表（数据来源；本包重新导出
  构造器，不复制实现）

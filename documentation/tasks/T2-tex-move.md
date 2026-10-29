# T2 TeX 引擎迁出（P0b）

> 任务号：T2；阶段：P0b；依赖：T1；估计：1 轮；波次：W1（与 T3 并行）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §3.8 / §4 P0b。
> 跨仓任务：会同时改本仓库与 `../eikonal.math/`，两边分别提交。

## 目标

把核心的 TeX 数学引擎整体并入 `../eikonal.math/`，让 `eikonal.typesetting` 这个名字
空出来给 T4 的文本排版子系统；同时消掉"核心一份源码、math 另一份逐字节拷贝，只有
核心那份有测试"的漂移风险。

## 前置条件

- T1 已合入（基准与 `EIKONAL_FASL_DIR` 可用）。
- `../eikonal.math/` 可构建、可跑它自己的 tests。

## 你拥有的文件（独占，可改）

本仓库：

- `typesetting/`（整个目录；迁完后删除）
- `dev/tools/run-typesetting-tests.lisp`
- `dev/audits/check-rich-text-framework.lisp`
- `README.md`、`STYLE.md`、`dev/README.md`
- `NOTICE`、`COMPATIBILITY.md`（typesetting 许可/系统清单）
- `documentation/architecture.md`、`documentation/rich-text.md`

`../eikonal.math/`：

- `typesetting/`（源码、测试、tools、examples、README、LICENSE）
- `eikonal.math.asd`（测试系统与 `test-op`）
- `../eikonal.math/tests/`（放迁移过来的 fiveam 套件时）

## 只读（不要改）

`cluffer/`、`code/`、`documentation/archive/`（归档文档不追改）、`documentation/status.md`
与 `documentation/tasks/`（集成者更新）。

## 步骤

### 1. 合并源码

把本仓 `typesetting/src/*.lisp` 与 `../eikonal.math/typesetting/*.lisp` 合成一份。
两边当前逐字节一致（只差 `mlist.lisp` 头注释与包名），合并没有语义冲突；保留
`eikonal.math.typesetting` 包名，删除重复文件。

顺带修一个构建问题：core 的 `typesetting/eikonal.typesetting.asd` 没有 `:serial t`，
改 `node.lisp` 的结构不会触发 `delim/pack/mlist` 重编译（会报 "attempt to redefine
the STRUCTURE-OBJECT class NODE"）。合并到 math 时给 `:module "typesetting"` 保留
现有的 `:serial t`，别再漏。

### 2. 迁测试与工具

- `typesetting/test/` 的 11 个 fiveam 文件 → `../eikonal.math/tests/typesetting/`（或
  `../eikonal.math/typesetting/tests/`，二选一并写进 README）；包名从
  `eikonal.typesetting.tests` 改成 `eikonal.math.typesetting.tests`，符号引用同步改。
  `../eikonal.math/tests/` 现有的是 shell 风格的审计脚本，不要和 fiveam 套件混在
  同一个目录里。
- `typesetting/tools/`（`gen-glyph-paths.py`、`gen-skew-kerns.py`、`compare-with-tex.py`、
  `fonts/`、`fonts.conf`、`render-png.sh`、`render-pdf.sh`）整体搬走，脚本里的相对路径
  按新位置修。
- `typesetting/examples/render-svgs.lisp` 与 `typesetting/README.md`、`LICENSE` 一起搬。

### 3. 测试系统

在 `../eikonal.math/eikonal.math.asd` 里加次级系统 `eikonal.math/tests`（或
`eikonal.math/typesetting-tests`，ASDF 只允许 `主名/xxx` 形式），依赖 `fiveam`、
`cl-quickcheck`，并给主系统加：

```lisp
:in-order-to ((test-op (test-op "eikonal.math/tests")))
```

保证 `(asdf:test-system "eikonal.math")` 能跑完整套件（几何快照、TeX 正确性、
SVG 回归、复杂公式、greek、bug 回归）。

### 4. 改引用

- `dev/tools/run-typesetting-tests.lisp`：改为加载 `eikonal.math` 并
  `asdf:test-system "eikonal.math"`。
- `check-rich-text-framework.lisp`：两条"核心不加载 `eikonal.typesetting`"改成
  "核心不加载 `eikonal.math` / `eikonal.math.typesetting`"（`eikonal.typesetting`
  即将属于文本排版子系统，旧断言会误报）。
- `README.md` 的系统表：删 `typesetting/` 行（新系统由 T4 再加）；`STYLE.md` 的目录
  清单去掉 `typesetting/`；`dev/README.md` 的 `tex:` 行改指
  `eikonal.math.typesetting`。`MIGRATION.md` 的 typesetting 行改动写进「结果」，由
  集成者与 T3 的 Cluffer 行合并（T2/T3 并行，不直接改同一文件）。
- `NOTICE`：`typesetting/` 的 MIT 许可行改为 `../eikonal.math/typesetting/`；
  `COMPATIBILITY.md` 若列了系统版本/路径，同步。
- `documentation/architecture.md`：分层图、排版行与 tex.web 段落改成"数学排版在
  `eikonal.math.typesetting`；核心的 `eikonal.typesetting` 是文本排版（T4 落地）"。
- `documentation/rich-text.md`：公式排版的指向改成 `eikonal.math.typesetting`。

### 5. 删除核心副本

确认全仓 `grep -rn "eikonal.typesetting"` 只剩指向新文本排版子系统的说明（T4 尚未
落地时，文档可以写"规划中的 `eikonal.typesetting`"），然后删除 `typesetting/`。

## 验收

```sh
# 在 ../eikonal.math/ 下
sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system "eikonal.math")' \
  --eval '(asdf:test-system "eikonal.math")'

# 在本仓库
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t2 make check
sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(format t "~&@@@ ~s~%" (asdf:find-system "eikonal.typesetting" nil))'
# 期望 NIL（核心不再有同名系统）

grep -rn "typesetting/src\|eikonal\.typesetting" --include=*.asd --include=*.lisp \
  --include=*.md . | grep -v documentation/archive | grep -v document-first-plan
# 期望只剩"规划/新子系统"的说明

EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t2 make audit
```

退出条件：`eikonal.math` 测试全绿；本仓构建不再引用核心 `typesetting/`；全仓无残留
引用；`make audit` 全绿。

## 交付物

- `../eikonal.math/` 的合并源码、测试系统与 `test-op`；
- 本仓的引用修改与 `typesetting/` 删除；
- 两个仓库各自的提交（提交信息写清"TeX 引擎迁出 + 测试迁移 + 引用更新"）；
- 本文件「结果」一节。

## 已知坑

- 测试文件里大量引用 `eikonal.typesetting` 的符号；包名替换要连同 `:use`／
  `:import-from`／全名引用一起改，别只改 `.asd`。
- `render.lisp` 与 `eikonal.math` 的 `unicode.lisp` 各有一份码位映射；迁移时**不要**
  顺手合并它们，那是两个不同的显示策略，留给 T9b 再评估。
- 归档文档（`documentation/archive/package-migration.md`）里仍有
  "`eikonal.typesetting` 是核心系统"的旧说法；归档只读，不改，靠
  `archive/README.md` 的提示说明。
- 跨仓提交后，本仓 `COMPATIBILITY.md` 若列了系统版本，要同步（若涉及）。

## 结果

> 完成后由本窗口填写：两个仓库的提交、测试结果、剩余引用、给 T4 的注意事项。

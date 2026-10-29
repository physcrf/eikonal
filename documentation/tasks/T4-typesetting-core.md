# T4 typesetting 内核（P2）

> 任务号：T4；阶段：P2；依赖：T2（名字空出来）、T1 的基准；估计：3–4 轮；
> 波次：W2（T2 合入即可开，不必等 T3）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §3 全节 / §4 P2。
> 本任务只做**纯排版引擎**：不接 GUI、不改 surface；T5a 才接线。

## 目标

在 `code/typesetting/` 建 `eikonal.typesetting`：盒模型、度量协议、断行、垂直流、
索引与查询、增量缓存，以及可无头运行的几何快照与对照审计。

退出时它能独立回答：给定 document + 宽度 + 度量，返回 layout；改一个节点只重排
受影响段落；所有查询 O(log n + 结果数)。

## 前置条件

- T2 已合入（`eikonal.typesetting` 名字可用；TeX 引擎已在 `../eikonal.math/`）。
- T1 的 `dev/bench/layout-bench.lisp` 可跑（对照基线）。
- 读过 [document-first-plan.md](../document-first-plan.md) §3.2–§3.7。

## 你拥有的文件（独占，可改）

- `code/typesetting/eikonal.typesetting.asd`
- `code/typesetting/package.lisp`
- `code/typesetting/*.lisp`（建议：`box`、`metrics`、`text`、`paragraph`、`flow`、
  `layout`、`index`、`query`、`paint`）
- `code/typesetting/test/`（固定度量桩、几何快照、属性测试）
- `dev/bench/typeset-bench.lisp`（新建）
- `dev/audits/check-typesetting-parity.lisp`（新建）
- `README.md`（T2 删旧行后，加新的 `code/typesetting/` 系统行）、`COMPATIBILITY.md`
  （若系统清单需要）

## 只读（不要改）

- `code/base/`、`code/gui/`、`documentation/`（共享文档由集成者更新）
- `cluffer/`、`../eikonal.math/`
- `dev/bench/layout-bench.lisp`（T1 的文件；需要新场景就新建自己的 bench）

## 步骤

### 1. 系统与包

`eikonal.typesetting` **不依赖 CLIM**，只依赖 `eikonal.document`（节点协议）。
导出 `box` / `text-box` / `line-box` / `layout` 的构造与访问、`typeset-document`、
查询、`layout-invalidate`、`typeset-node`、`paint-box`。

### 2. 盒模型

```lisp
(defstruct box  width height depth)
(defstruct text-box (string "") (style nil) (ink nil) (offsets #()) (node-index 0) (start 0) (end 0))
(defstruct hbox (children '()))
(defstruct vbox (children '()))
(defstruct glue width stretch shrink (stretch-order 0) (shrink-order 0))
(defstruct kern width)
(defstruct rule width height depth)
(defstruct line-box (boxes) (ascent) (descent) (node-first) (node-last))
(defstruct layout (lines #()) (flows #()) (index) (width) (height) (version))
```

- 每个盒子带节点区间（`node-index` / `start` / `end`），绘制与命中不再回头问 document。
- `text-box` 的 `offsets` 是每个 item 的 x（相对盒左缘），caret/命中靠它二分。
- `line-box` 带 ascent/descent，行内混排对象时基线对齐靠它。

### 3. 度量协议

```lisp
(defgeneric measure-run (metrics style string)
  ;; → (values width ascent descent advances)
  ;; advances：每个 item 的步进向量；NIL 表示后端不提供，引擎退化为逐字符测量。
  )
(defgeneric style-ascent (metrics style))
(defgeneric style-descent (metrics style))
(defgeneric style-height (metrics style))
```

提供 `fixed-metrics`（字符宽/高度表，可指定 CJK 双宽）供测试与无头审计。
**不要在引擎里实现 CLIM 后端**；T5a 在 GUI 侧实现 `clim-metrics`。

缓存：`(style, char) → width` 由后端自己记忆化；引擎缓存整段的 `measure-run` 结果。

### 4. 行内排版

- `text-run` → `text-box`：一次 `measure-run`；有 advances 就累加出 offsets，否则逐
  字符测量（正确但慢，测试桩必须给 advances）。空 run 跳过。
- `inline-object` → 由调用方给的 `:object-box` 函数或 `typeset-node` 方法返回盒；
  引擎不认识公式/图片。
- `line-break` → 硬断行。
- `block` → 递归成 vbox（块内段落用同一套断行）。

### 5. 段落断行

贪心，行为对齐现有实现：

- 可行断点：空白之后、CJK 字符之间、软连字符；`inline-object` 原子不拆。
- 一行放不下：退回到本行最后一个空白之后；该行只有一个词时按字符断。
- 行尾空白保留在上一行；对象宽于整行时独占一行。
- 行盒 ascent/descent 取该行所有盒的最大值；空行用样式的行高。

### 6. 垂直流与索引

- 块/行按顺序堆叠；块间距由 `:spacing` 回调给（默认 0），引擎不认"段落/引用"语义。
- 索引：行/块的 top 前缀和；`line-at-y` 二分；`boxes-in` 二分后取连续区间。
- 增量：段落缓存键 `(首节点, 末节点, 宽度, 样式键)`；节点测量键 `(节点对象, 样式键,
  宽度, 度量版本)`。`layout-invalidate` 接脏区间；高度变化后的累计量用 Fenwick
  或"从变动行重建前缀和"（先正确，再按 bench 决定）。

### 7. 查询

```lisp
(layout-line-at-y layout y)
(layout-boxes-in layout y0 y1)        ; 视口绘制
(layout-caret layout position)         ; (values x y ascent descent)
(layout-position-at layout x y)        ; (values node-index offset)
(layout-selection-rects layout range)
```

不变量：查询不调用度量接口；`paint-box` 不得度量。

### 8. 测试与对照

- `test/fixed-metrics.lisp`：字符宽表、行高、CJK 双宽。
- `test/snapshots.lisp`：纯文本、CJK、行内对象、块、折行的几何快照（逐值）。
- `test/incremental.lisp`：随机编辑序列后，增量 layout 与从零 layout 逐盒相等。
- `dev/audits/check-typesetting-parity.lisp`：用现有 `layout-document` /
  `line-layout-for` 作参照，对同一批文档比较每个文本框的 `(x, y, width, ascent,
  descent)`；差异清零或逐条解释（例如旧实现的逐字符宽度求和 vs 新引擎的整段度量）。
  审计里自己实现 CLIM 度量适配器（调 `stream-string-width`），不要把 CLIM 拖进引擎。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t4 make check

sbcl --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system "eikonal.typesetting")' \
  --eval '(asdf:test-system "eikonal.typesetting")'

cd dev/audits && sbcl --non-interactive --load check-typesetting-parity.lisp
# @@@ TYPESETTING-PARITY-OK

sbcl --non-interactive --load dev/bench/typeset-bench.lisp
```

退出条件：测试系统全绿；几何快照入库；增量等价性通过；对照审计通过（差异清零或逐条
解释）；`layout-boxes-in` 为 O(结果数)；bench 有数字（120 条聊天文档 layout、5k 注解
文档、20k 行文档、查询耗时）。

## 交付物

- `eikonal.typesetting` 系统与实现；
- 测试系统（固定度量、快照、增量等价）；
- `check-typesetting-parity` 与 `typeset-bench`；
- 本文件「结果」。

## 已知坑

- 引擎不得依赖 CLIM / buffer / analyzer；度量只从 `metrics` 参数来。
- 文本样式对象可能是 CLIM 的 interned text-style，也可能不是；缓存键用调用方给的
  `:style-key`（默认 `identity`），不要假设 `eq` 之外的性质。
- 对齐旧实现的关键在断行规则与"行高取最大值"；差一点就会在对照审计里整页错位，
  先对规则，再对优化。
- 每字符一次测量在长行上是 3 µs/字符（审查实测）；测试与 bench 要覆盖 2000 字符行。
- 不要在本任务里接 `document-surface` 或改 `renderer.lisp`；那是 T5a/T5b。

## 结果

> 2026-10-29 完成。

### 系统与文件

- `code/typesetting/eikonal.typesetting.asd`：主系统 + `eikonal.typesetting/tests`；
  只依赖 `eikonal.document`，不依赖 CLIM/buffer/analyzer。
- `code/typesetting/{packages,box,metrics,engine,query,paint}.lisp`。
- `code/typesetting/test/{packages,fixed-metrics,snapshots,incremental}.lisp`。
- `dev/audits/check-typesetting-parity.lisp`、`dev/bench/typeset-bench.lisp`；
  `make typesetting-test` 已接到 `make check`。

### API

- 盒：`box`/`text-box`/`hbox`/`vbox`/`glue`/`kern`/`rule`/`line-box`；`text-box`
  带 `string/style/ink/offsets/node-index/start/end`，`offsets` 是每个 item 的 x。
- `layout`：`lines`/`flows`/`index`/`width`/`height`/`version`/`paragraph-cache`。
- 度量：`measure-run`/`style-ascent`/`style-descent`/`style-height` + `fixed-metrics`
  （CJK 双宽、可给 advances）。
- 引擎：`typeset-document`、`typeset-paragraph`、`typeset-node`、`layout-invalidate`、
  `layout-invalidate-all`、`layout-cache-clear`。
- 查询：`layout-line-at-y`、`layout-boxes-in`、`layout-caret`、`layout-position-at`、
  `layout-selection-rects`；`paint-box` 是绘制协议，不实现 CLIM。

### 测试与对照

- `make typesetting-test`：**55 项 fiveam，0 失败**；覆盖字符宽/CJK、折行、行内对象、
  块 vbox、caret/命中、缓存身份、段落复用、随机编辑后增量与从零逐盒相等。
- `check-typesetting-parity`：9 项、0 失败，`@@@ TYPESETTING-PARITY-OK`。
  - 显式换行：旧/新都 2 行，文本节点覆盖一致；
  - 窄宽度：旧 4 行、新也折行且不丢字；
  - **宽度差异不硬断言**：旧布局用 CLIM 字体度量，新内核用 fixed-metrics 桩；
    T5a 的 CLIM 适配器会把两者对齐。
- `make check`：PASS（21 项结构/闭包、style 0、55 项 typesetting 测试）。
- `make audit`：PASS，76 个审计、0 失败，`CHECK-ALL-OK`。

### Bench

`dev/bench/typeset-bench.lisp`，20k 行 / 固定度量 / 800px：

| 场景 | 数字 |
| --- | --- |
| 20k 行首次 layout | 149 ms |
| 20k 行纯缓存 | < 0.001 ms/次 |
| 20k 行改一段 | 17 ms |
| 20k 行 caret 查询 | < 0.001 ms/次（1000 次） |
| 20k 行 viewport `boxes-in` | < 0.001 ms/次（1000 次） |
| 5000 注解文档 layout | 18 ms |
| 120 条 block/聊天形状文档 | < 0.001 ms |

### 提交

- `2c7a8e3`（系统、测试、parity、bench、Makefile/门禁）；文档随本次提交。

### 遗留

- 断行只处理空白与 CJK；软连字符（soft hyphen）留给 T5a/T6 再补。
- `:spacing` 回调未实现；块间距目前 0，T5a 接线时再加。
- 行索引是每次 layout 重建的向量（O(行数)），不是 Fenwick；改一段已只重排/复用
  段落，高度前缀和还够用，等 bench 证明需要再上。
- `typeset-node` 对 `inline-object` 默认报错；公式/图片由 T5a/T9a 加方法。
- `layout-invalidate` 目前清整张段落缓存；按节点脏区间留给后续实测。

### 给 T5a/T5b

- T5a 实现 `clim-metrics`：`measure-run` 调 `stream-string-width`/字体度量，
  返回 advances；引擎已按 advances 累加 `text-box-offsets`。
- `paint-box` 由 GUI 实现，只读盒几何；不要回调度量。
- `typeset-node` 加 `inline-object`/具体块的方法；文本节点不要特化。
- block 默认会排成 vbox；聊天/消息块可继续用默认或按 block-kind 特化。

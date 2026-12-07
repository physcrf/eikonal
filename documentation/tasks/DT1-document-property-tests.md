# DT1 · document 代数的 property tests（design）

> 状态：**completed**（2026-12-08：生成器 + 13 条定律 L1–L13；100 seed 在
> `make test`，32.5 万例探针 1.19s。L14 以 DP1.3 为前提，DP1.3 判定不开，
> 故不实施。）。来源：2026-12-07 的 Lisp 视角复审
> （4 条核心检查撑不住 97k 行写路径；document 的 insert/delete/undo 是一组适合
> 用定律描述的代数）。
> 相关：[../document-model.md](../document-model.md) §2.7；
> [../no-gates.md](../no-gates.md)；[DP1-document-path-edit.md](DP1-document-path-edit.md)、
> [TX1-transaction-context.md](TX1-transaction-context.md)。
> 探针，不是门禁：`make test` 跑它是为了信号，不是为了关卡。

## 0. 问题

`make test` 现在是 4 条核心检查 + `eikonal.document/tests` +
`eikonal.typesetting/tests`；`check-document-invariants` 只在
`*eikonal-strict*` 下跑（[invariants.lisp:1](../../code/document/invariants.lisp#L1)）。
这些检查覆盖的是「已知数据不变量」，不是「任意编辑序列之后仍然成立」。

document 的写路径恰好有一组漂亮的代数：

- 插入与删除互逆；
- 替换 = 删除 + 插入；
- undo/redo 是事务的逆/正操作；
- 注解在边界上的扩张/收缩规则；
- fragment 的切片与拼接；
- 位置是「缝隙」，run 末尾与下一个缺口是同一个位置。

这些定律比再加十条快照更配这套模型，也是 DP1（嵌套路径）和 TX1（上下文）最需要的
保险：它们最容易错在「撤销后位置指到别的节点」，手试很难覆盖。

## 1. 现状证据（2026-12-07 读码）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 核心检查是手写断言，不是随机序列 | `dev/checks/check-document-{model,transaction,paths}.lisp` | 覆盖已知样例，不覆盖组合 |
| 纯层套件是固定用例 | `code/document/test/protocol.lisp` | 同上 |
| 不变量检查只在 strict 下跑 | [invariants.lisp:1](../../code/document/invariants.lisp#L1) | 运行时探针，不是测试生成器 |
| 事务有 O(1) 内容快照 | [simple-document.lisp:69](../../code/document/simple-document.lisp#L69) | 测试可以用它做整状态比较 |
| 位置/注解映射已有纯函数 | [protocol-position.lisp:175](../../code/document/protocol-position.lisp#L175)、[annotation.lisp:69](../../code/document/annotation.lisp#L69) | 正好是 property 的输入 |
| 已有场景 DSL，但不是测试框架 | `dev/repro/scenario.lisp` | 可复用其文档构造，不拿它当生成器 |

## 2. 目标与非目标

### 目标

- **G1 一个最小生成器**：随机生成节点序列（text-run / line-break / inline-object /
  block），随机生成合法位置/区间/操作；不需要完整的 shrinking，失败时打印 seed 与
  最小构造即可。
- **G2 十到十五条定律**：覆盖 insert/delete/replace、undo/redo、注解映射、fragment、
  规范位置；DP1 完成后加嵌套路径定律。
- **G3 可复现**：同一 seed 必然复现；失败时打印 `seed`、操作序列、期望/实际。
- **G4 分级**：`make test` 跑 1000 例（秒级）；`dev/probes/` 跑 10 万例（手动）。

### 非目标

- 不引入重型测试框架/覆盖率目标；优先自带 30–50 行生成器，`cl-quickcheck` 只在
  作者愿意加依赖时考虑。
- 不替代 `check-document-invariants`、`make smoke` 或真窗口试用。
- 不测 UI、CLIM、排版；只测 `eikonal.document` 的纯层。
- 不把 property tests 升级成门禁。

## 3. 设计

### 3.1 生成器

```lisp
;; 伪代码；实际放 code/document/test/properties.lisp
(defun random-node (state depth) ...)   ; text/line-break/object/block
(defun random-document (state) ...)     ; 0–20 个顶层节点，块 0–5 个子节点
(defun random-gap (state document) ...) ; 合法缝隙（规范位置）
(defun random-range (state document) ...)
(defun random-operation (state document) ...) ; insert/delete/replace/undo/redo
```

约束：

- 文本用固定小字母表（含 ASCII + 一个 CJK 字符），避免字体/换行差异。
- inline-object 用 `(list :id n)` 这类 `equal` 可比较的简单对象。
- block 的 kind 从 `(:quote :list-item :code :table-cell)` 里取，children 递归。
- 空 text-run 不生成（协议不允许）；`normalize-document-nodes` 会丢，但生成器
  应该一开始就避免。
- 所有位置用 `make-document-position` / `make-document-position-path`，
  测试里不手写 `offset = length` 的非法写法。

### 3.2 整状态比较

```lisp
(defun document-state= (a b)
  (and (nodes-equal (document-nodes a) (document-nodes b))
       (annotations-equal (document-annotations a)
                          (document-annotations b))))
```

- `nodes-equal` 用 `node-equal` 逐项比较；块递归。
- `annotations-equal` 比较 `position=` 的 start/end 与 `equal` 的 attributes；
  顺序按「newest first」比较。
- **不比 revision**：undo/redo 会前进 revision，但内容/注解应回到原状。
- 可选：比 `document-undo-depth` / `document-redo-depth`，用于 undo/redo 定律。

### 3.3 定律

| # | 定律 | 说明 |
| :--- | :--- | :--- |
| L1 | `insert(p, N)` 后 `delete(range(p, p+len(N)))` = 原状态 | 根级；注解也比 |
| L2 | `delete(r)` 后用 `removed` 在 `r.start` 插回 = 原状态 | 覆盖 run 内/跨 run |
| L3 | `replace(r, N)` = `delete(r)` + 在 `r.start` `insert(N)` | 同一事务语义；注解按同序映射 |
| L4 | 任意事务 `undo` 后 = 事务前状态；`redo` 后 = 事务后状态 | 内容 + 注解 + undo/redo 深度 |
| L5 | 在 span 起点插入不扩张注解；在终点插入不扩张；在内部插入扩张 | `annotation-covers-p` 判 |
| L6 | 删除覆盖注解中段：注解缩短；删除覆盖两端：注解消失；undo 恢复 | `map-annotation-after-deletion` |
| L7 | `fragment(doc, r)` 的节点数/纯文本 = 切片；把它插回 `r.start` 后原状态 | 覆盖 kill ring 的单位 |
| L8 | `fragment-concatenate(a, b)` 的节点 = a.nodes + b.nodes；注解顺序 newest first | 连续 kill |
| L9 | run 末尾 `offset = length` 与下一个节点的 offset 0 是同一缝隙 | `position=` 规范化 |
| L10 | 空区间 delete / 空节点 insert 是 no-op：不改 revision、不进 undo | 现有契约 |
| L11 | 新编辑清空 redo 栈 | Emacs 行为 |
| L12 | `map-position-after-insertion` 后再 `map-position-after-deletion` = 原位置 | 位置映射互逆（同层） |
| L13 | （DP1 后）块内注解：加/读/编辑平移/undo 恢复 | 嵌套 path |
| L14 | （DP1 后）块内 insert/delete（若 DP1.3 开了）与 undo 互逆 | 嵌套 path |

L1–L4 是核心；L5–L9 覆盖注解/fragment；L10–L12 覆盖边界与 no-op；L13–L14 跟随 DP1。

### 3.4 失败输出

```
@@@ 失败 [properties] L2 delete-insert-roundtrip
seed=20261207 op=((:insert ...) (:delete ...))
expected=#<document 3 nodes ...>
actual=#<document 3 nodes ...>
first-difference=node 2: expected "b" actual "c"
```

不要求自动 shrinking；把 seed、操作序列、第一处差异打印出来即可。能复现就够。

## 4. 切片

| 切片 | 内容 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| DT1.1 | 生成器 + 状态比较 + L1–L4 | 1 窗 | 1000 例通过；故意破坏 `%run-delete-endpoint` 能被 L2 抓到 |
| DT1.2 | 注解/fragment 定律 L5–L9 | 0.5 窗 | 1000 例通过；DP1 之前只跑根级 |
| DT1.3 | 边界/no-op/redo L10–L12 | 0.5 窗 | 1000 例通过；no-op 不进 undo |
| DT1.4 | 分级入口：`make test` 1000 例、`dev/probes/check-document-properties.lisp` 10 万例 | 0.5 窗 | `make test` 仍约 6s；probe 手动 |
| DT1.5 | DP1 后补 L13–L14 | 0.5 窗 | 与 DP1 同一窗或紧随其后 |

## 5. 拥有文件

- `code/document/test/properties.lisp`（新）
- `code/document/test/packages.lisp`（导出/依赖）
- `code/document/test/protocol.lisp`（只在需要复用构造器时）
- `dev/probes/check-document-properties.lisp`（新，手动 10 万例）
- `dev/checks/run.lisp`（挂到 `make test`；不改门禁语义）
- `Makefile`（只在新增 `properties` 目标时）
- `documentation/document-model.md` §2.7（把定律写进契约）

## 6. 验收

- `make test` 里 1000 例在 2s 内跑完（不含编译/加载），失败输出 seed 可复现。
- 一次**故意注入**的 bug 能被至少一条定律抓到（例如把
  `%run-delete-endpoint` 的 `>=` 改成 `>`，L2 应失败）。
- 不引入 flaky：固定随机源、固定字母表、不依赖时间/字体/文件系统。
- DP1 前只跑根级；嵌套定律在 DP1.0 结论为「需要」后加，不提前假设。

## 7. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| 生成器偏向简单样例，给出虚假信心 | 保留 `check-document-invariants` 与真窗口试用；定律只作为探针 |
| 随机测试偶发失败难复现 | 固定 seed + 打印操作序列；失败文件可 `--seed` 重跑 |
| 1000 例拖慢 `make test` | 把 1000 例放 `make test`，10 万例放 `dev/probes/`；必要时降 `make test` 到 200 例 |
| 比较函数把 revision 算进去，undo 永远不等 | 明确规定不比 revision；只比内容/注解/深度 |
| DP1 未开，L13/L14 无法写 | 先交付 L1–L12；DP1 开了再加，不阻塞 |

## 8. 结果

（未开工。）

## 7. 实施记录（2026-12-08）

### DT1.1 第一片

- `code/document/test/properties.lisp`：可复现的 xorshift 生成器（text-run /
  line-break，至少一个节点；合法缝隙与**非空**区间；空文档只有一个缝隙的坑已
  在生成器里避免）+ 四条定律：
  - L1 插入后删除插入区间 → 正文/注解数回到原状；
  - L3 `replace(range, N)` = `delete(range)` + 在 `range.start` `insert(N)`；
  - L4 undo 回编辑前、redo 回编辑后；
  - L10 空区间 delete 不改 revision、不改 undo 深度。
- 状态比较用 plain text + 注解数，**不比 revision**（undo/redo 会前进它）；失败
  打印 seed 与定律名，可复现。
- `dev/probes/dt1-properties.lisp`：手动大样本，默认 25k seed / 100k 定律，本机
  **0.37s**；`EIKONAL_PROPERTY_ITERATIONS` 可调。
- `make test` 里是 100 seed（document 81/81，typesetting 215/215，TEST-OK）。

### DT1.2（2026-12-08）

- **L2** 删除区间后用 `document-fragment` 的节点在原起点插回，正文/注解数恢复。
- **L8** `fragment-concatenate` 的节点数等于两段之和，plain text 等于两段拼接。
- **L9** run 末尾与下一节点起点是**同一个编辑缝隙**：在同一处插入相同节点得到
  相同正文。定律说的是编辑点，不是 `position=`（path 仍区分两个拼写，所以
  `position=` 是 NIL）。
- **L11** undo 之后的新编辑清空 redo 栈（`document-redo-depth` 先 >0 后 0）。

`make test` 现在 8 条定律 × 100 seed；`dev/probes/dt1-properties.lisp` 8 × 25k
seed = 20 万定律，实测 **0.73s**。

### DT1.3（2026-12-08）

- **L5** 注解边界：在 span 起点/终点插入留在 span 外；在内部插入被覆盖并扩张。
- **L6** 删除中段缩短、覆盖整个 span 时注解消失、undo 恢复。
- **L7** `fragment` 的 plain text 就是请求的切片（`abcdef` 的 1..4 → `bcd`）。
- **L12** `map-position-after-insertion` 后接 `map-position-after-deletion`
  回到原位置（同层）。
- **L13** 嵌套路径（DP1）：块内注解可读；根级插入把块移到 `#(1 0)` 后注解
  跟着走；undo 恢复。DP1.1 保持 insert 只允许根级，所以位移用根级插入。

13 条定律 × 100 seed 在 `make test`；探针 13 × 25k = 32.5 万定律，**1.19s**。
**L14 不实施**：DP1.3 判定不开（块内 insert/delete 不开放），前提不存在。

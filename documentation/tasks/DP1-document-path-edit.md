# DP1 · document 写路径：嵌套注解与跨块 fragment（design）

> 状态：**design**（2026-12-07 登记，未开工）。来源：2026-12-07 的 Lisp 视角复审
> （document 的写/注解路径只在根层成立）。
> **与 D3 的关系（先读）**：D3（2026-12-03）已经决定 document 原语只支持根路径，
> 块内编辑留在会话层（[D-editor-correctness.md](D-editor-correctness.md) §9）。本任务
> **不假设那个决定是错的**；DP1.0 先做一次可复核的重新评估。若结论是「块内注解 /
> 跨块 fragment 不是真实需求」，本任务以「维持 D3 + 删掉半实现」关闭，不进入 DP1.1。
> 相关：[../document-model.md](../document-model.md) §2.4、§3；
> [../document-contract.md](../document-contract.md)；[../no-gates.md](../no-gates.md)。

## 0. 问题

D3 把边界定成：路径可以指到块内（`DOCUMENT-NODE-AT-PATH` 会话层/版面用），但
`DOCUMENT-INSERT` / `-DELETE` / `-FRAGMENT` / `-ADD-ANNOTATION` 只接受根级位置；
块内编辑由 `code/base/document-session-tree.lisp` 克隆祖先链、`document-swap-node`
换顶层块。这条边界是自洽的，但它留下三个具体缺口：

1. **块内注解**：`check-annotation-span` 拒绝嵌套端点
   （[simple-document.lisp:174](../../code/document/simple-document.lisp#L174)）。单个
   run 内的样式还能用 text-run 的 `:attributes` 顶住；**跨 run** 只能拆成每条 run
   各带一份属性，丢失单一 span 的语义，也给不了 `:presentation`/链接的整体命中。
2. **跨块 fragment**：`%shift-annotation` / `%relative-annotation` 用根级
   `make-document-position` 重建位置
   （[fragment.lisp:196](../../code/document/fragment.lisp#L196)），从块内复制到块外
   会丢掉块内坐标。
3. **两套写路径**：同一件事（改块内文字）在 document 和 base 各有一份规则，
   `%tree-block-annotation-mapper`
   （[document-session-tree.lisp:99](../../code/base/document-session-tree.lisp#L99)）
   已经是第二份注解映射。

## 1. 现状证据（2026-12-07 读码；行号会漂，开工前按符号名重查）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| `%edit-position` 对路径长度 > 1 直接 `document-boundary-error` | [simple-document-edit.lisp:45](../../code/document/simple-document-edit.lisp#L45) | 节点插入/删除/替换只做根层 |
| `check-annotation-span` 要求两个端点路径长度都是 1 | [simple-document.lisp:174](../../code/document/simple-document.lisp#L174) | 注解只做根层 |
| 块内编辑在 base 克隆祖先链 | [document-session-tree.lisp:36](../../code/base/document-session-tree.lisp#L36)、[:70](../../code/base/document-session-tree.lisp#L70)、[:147](../../code/base/document-session-tree.lisp#L147) | 第二套写路径 |
| 块内注解已有 position 映射器 | [document-session-tree.lisp:99](../../code/base/document-session-tree.lisp#L99) | 映射规则已存在，只是放错层 |
| fragment 的注解平移只加减根下标 | [fragment.lisp:196](../../code/document/fragment.lisp#L196)、[:160](../../code/document/fragment.lisp#L160) | 跨块 fragment 丢嵌套 path |
| `document-swap-node` 有 `:remap-annotations` 入口 | [protocol-document.lisp:185](../../code/document/protocol-document.lisp#L185) | 块替换保注解的现有通道 |
| Markdown tree codec 的 run 内样式走 `:attributes` | [`eikonal.markdown/tree.lisp:148`](../../../eikonal.markdown/tree.lisp#L148)、[:259](../../../eikonal.markdown/tree.lisp#L259) | 单 run 内粗体已可用；缺口是跨 run |
| `document-position` 已能表达嵌套 path + offset | [protocol-position.lisp:20](../../code/document/protocol-position.lisp#L20) | 位置模型本身够用，缺的是写侧 |

## 2. 目标与非目标

### 目标

- **G1 一个判断**：DP1.0 用可复核的场景回答「块内注解/跨块 fragment 是不是真实需求」，
  并把结论写回本文件与 D3 的结果，而不是靠感觉。
- **G2 一个写路径**（若 G1 为「是」）：注解与 fragment 接受嵌套路径；块内注解的
  编辑重映射只有一份规则。插入/删除/替换是否也下沉，由 DP1.3 按证据决定。
- **G3 边界可证伪**：无论结论是哪边，`document-model.md` §2.4 与测试都只写一种答案，
  不再留「文档说支持、实际 boundary error」。

### 非目标

- 不换节点存储、不做 rope/gap buffer（S4 已排除存储改动）。
- 不改 text-buffer 的 decorations → annotations 投影（它天然是根级行/列）。
- 不改 `.md` source 模式、不改 `.eikon` 页面格式。
- 不为了「树更纯」而重写 session 层；能搬的搬，不能搬的留边界。
- 不设门禁；DP1.0 的证据是场景与读码，不是断言数。

## 3. 切片

### DP1.0 决策复核（0.5 窗，先做）

用 `dev/repro/scenario.lisp` 或 `dev/traces/` 写三个最小场景，记录**当前**行为：

1. **跨 run 注解**：一个 `:quote` 块里两个相邻 text-run，加一条覆盖两个 run 的
   `:text-style` 注解。当前应报 `document-boundary-error`；确认 `:attributes` 方案
   能否替代（合并成一个 run？会丢 run 边界吗？）。
2. **块内复制到块外**：从 `:table-cell` 里选中一段，`document-fragment` 到根层，
   再拼回根层。当前 fragment 只保留根下标；确认粘贴后的位置是否错。
3. **页面往返**：一个带跨 run 注解的块，`.eikon` 写盘/读回。当前注解是否丢失，
   还是被压成 run 属性。

判据：

- 三个场景都有明确的「需要/不需要」结论，写进 §7。
- 如果「需要」：DP1.1/DP1.2 开窗；DP1.3 是否开，取决于场景里是否出现
  「不经 session 层就必须在块内 insert/delete」。
- 如果「不需要」：关闭 DP1，改为在 `document-model.md` §2.4 写死根路径边界，
  删掉 `document-session-tree.lisp` 里不再需要的半实现，并保留
  `nested-block-paths-are-root-only-for-document-primitives` 测试。

### DP1.1 注解与 fragment 接受嵌套路径（1–2 窗，仅 G1 为「是」）

- `check-annotation-span` 解析嵌套端点：走到叶节点，text-run 允许
  `0 ≤ offset ≤ length`，其他节点 offset 必须 0；越界仍报 `document-boundary-error`。
- `map-document-annotations` 对嵌套 path 做映射（`position<` 已支持嵌套，不用改）。
- fragment：
  - `%relative-annotation` 减去 origin 的 path + offset，而不是只减根下标；
  - `%shift-annotation` 在 `node-count` 前移时保留剩余 path 段；
  - `fragment-concatenate` 的注解顺序不变。
- `document-swap-node` 的 `:remap-annotations` 对嵌套注解生效。
- text-buffer 的 `document-add-annotation` 仍只接受根级（它投影到行/列），
  遇到嵌套 path 报清楚的 `document-immutable-error` 或 boundary error。

判据：跨 run 注解可加、可读、可随编辑平移；块内复制到根层再拼回，文本与注解
逐项相等；页面往返不丢注解。

### DP1.2 块内注解的编辑重映射（1 窗）

- 把 `%tree-block-annotation-mapper` 的规则收进 document（generic 或普通函数），
  base 只负责「选哪个块/哪个 run」。
- `document-swap-node` 的 `:remap-annotations` 与 `document-remap-annotations`
  合并成一条规则，避免两套 offset 平移。
- 回归：块内注解在 run 前插入/删除后 offset 正确；undo 恢复到原块；redo 再前移。

### DP1.3 编辑下沉（可选，2–3 窗；只有 DP1.0 证明需要才开）

如果场景显示「codec/session 之外必须在块内 insert/delete」：

- `node` 协议加 `node-replace-child` / `node-replace-children`（默认报
  `document-immutable-error`，`block` 实现）。
- `%edit-position` 解析任意深度；`document-edit` 加 `path` 槽；撤销按路径逆放
  （倒序保证祖先仍在）。
- 把 base 的 `%replace-descendant*` 搬进 document，base 只留业务策略。
- 如果不需要，保持 D3 的「insert/delete 根级」不变，只做 DP1.1/DP1.2。

### DP1.4 文档与测试收口（0.5 窗）

- `document-model.md` §2.4 写最终边界（哪些原语接受嵌套、哪些不接受）。
- `document-contract.md` 的写路径图同步。
- D3 的结果加一行「DP1.0 复核结论」；如果是「维持根路径」，写清删了哪些半实现。
- 测试改名/改断言：`nested-block-paths-are-root-only-for-document-primitives`
  按最终边界拆成「注解/fragment 允许」与「insert/delete 仍拒绝」两条（或一条
  全拒绝，如果 DP1 关闭）。

## 4. 拥有文件

- `code/document/simple-document.lisp`
- `code/document/simple-document-edit.lisp`
- `code/document/protocol-position.lisp`（只在映射规则需要时）
- `code/document/protocol-document.lisp`（`document-swap-node` 文档）
- `code/document/fragment.lisp`
- `code/document/annotation.lisp`
- `code/base/document-session-tree.lisp`
- `code/document/test/protocol.lisp`、`code/document/test/packages.lisp`
- `dev/repro/` 或 `dev/traces/` 的场景文件
- `documentation/document-model.md`、`documentation/document-contract.md`
- `documentation/tasks/D-editor-correctness.md`（只加结果注记，不改 D 的条目）

## 5. 验收

- DP1.0：三个场景的当前行为与「需要/不需要」结论写在 §7；没有结论不开 DP1.1。
- 若继续：
  - 跨 run 注解在块内可加/可读；编辑前后 offset 正确；undo/redo 回到原状。
  - 块内 fragment 复制到根层、再拼回，文本/节点/注解逐项相等。
  - `.eikon` 页面往返后注解不丢（或明确记录被压成 `:attributes` 的规则）。
  - `make test` 全绿；`eikonal.document/tests` 新增 nested annotation/fragment 用例。
- 若关闭：
  - `document-model.md` §2.4 只写根路径边界；
  - 半实现删除，测试只剩「根级允许、嵌套拒绝」一条；
  - D3 结果有复核记录。

## 6. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| 嵌套 path 在 undo 时失效（祖先被换/删） | 撤销倒序 + 路径重解析；先写 property test 再改 |
| 注解映射规则在 document/session 各一份，越改越分叉 | DP1.2 必须先合并规则，再开 DP1.3 |
| 页面 codec 把跨 run 注解压成单 run 属性，往返不等 | DP1.0 场景 3 先定性；不等就不承诺字节保真 |
| 改动面大、回归难 | DP1.0 可以以「维持 D3」关闭；DP1.1/DP1.2 与 DP1.3 分开开窗，前两片可独立落地 |
| text-buffer 投影被误改 | text-buffer 的注解入口保持根级；嵌套只对 tree document |

## 7. 结果

（未开工。DP1.0 完成后在这里写：三个场景的当前行为、结论、开了哪些切片。）

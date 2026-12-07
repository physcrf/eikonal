# DP1 · document 写路径：嵌套注解与跨块 fragment（design）

> 状态：**completed**（2026-12-08：DP1.0 + DP1.1 + DP1.2 + DP1.4；
> DP1.3 判定不开）。来源：2026-12-07 的 Lisp 视角复审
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

### DP1.0 决策复核（2026-12-08，completed）

观测脚本：`dev/probes/dp1-baseline.lisp`（打印当前行为，不断言）。三个场景：

| 场景 | 当前行为 | 证据 |
| :--- | :--- | :--- |
| 1. `:quote` 块里两个相邻 run，注解跨两个 run | **拒绝** `document-boundary-error` | `check-annotation-span` 要求两个端点路径长度都是 1（`simple-document.lisp:174`） |
| 1b. 同一 document 的根级注解 | 接受 | 同上 |
| 2. `:table-cell` 里选中一段（offset 2..6）复制 | **报错** `... is not a node boundary` | `document-copy-fragment-for-range` 的嵌套兄弟分支只收「整节点选择」（`document-surface-caret.lisp:245-269`），部分文字落到根级 `document-fragment` |
| 2b. 根层 fragment | 接受 | — |
| 3. 页面往返（跨 run 样式 + 注解） | **text-run `:attributes` 丢失；非 presentation 注解按设计不写** | 块内/顶层 text-run 都写成字符串（`document-block-child-elements` / `text-run-elements`），`:attributes` 没有页面表示；注解只有被扩展以 `:presentation` 认领的才合回对象写盘（`%text-run-elements`），`:text-style` 等是视图状态。实测保存后文件里只有 `"a" "bc" "d"`。 |

补充读码证据：

- **`document-yank` 已经有一整段「块内注解」分支**（`code/gui/clim-esa/document-yank.lisp:60-88`），
  往 `result-path`（长度 > 1）上加注解 —— 但 `check-annotation-span` 会拒绝，
  这段是**死代码**（`with-noted-errors` 只记一行）。这是「半实现」的直接证据。
- 块内整体复制（display 公式那种整节点选择）靠 `%document-nested-sibling-nodes`
  的 GUI 层兜底；部分文字选择没有兜底，直接报错。

### 结论（G1 = 需要，但有边界）

1. **需要 nested fragment**：表格/引用块里选一段文字复制是真实动作，当前报错；
   GUI 的整节点兜底不能覆盖部分文字。
2. **需要 nested annotation**：yank 的块内分支要能落地；块内跨 run 的样式也只有
   这一条路（per-run `:attributes` 能表达样式，但表达不了单一 span，且页面格式
   根本不写 attributes，见下）。
3. **不需要 DP1.3（块内 insert/delete 下沉）**：会话层已经覆盖块内编辑（D3），
   场景里没有出现「不经 session 就必须在块内 insert/delete」。
4. **页面格式缺口单独立项**：`.eikon` 把 text-run 写成字符串，`:attributes`
   没有页面表示（场景 3）；注解里只有 `:presentation` 认领的会被写回对象，
   `:text-style` 等按设计是视图状态。这是**格式**问题，不是路径深度问题；它让
   「用 per-run 属性替代注解」的退路在存盘后也不成立。已登记为
   [PF2-page-run-styles.md](PF2-page-run-styles.md)。DP1.1 的验收因此以
   **内存 + session 层**为准，不承诺页面往返保真。

### DP1.1 注解与 fragment 接受嵌套路径（2026-12-08，完成）

- `code/document/simple-document.lisp`：
  - `%position-in-document-bounds-p` 对嵌套路径也做偏移检查（不再「路径构造自己
    负责」）：解析到 `TEXT-RUN` 允许 `0 ≤ offset ≤ 长度`，其他节点 offset 0；
  - `check-annotation-span` 去掉「两端路径长度必须为 1」的 D3 限制，其余不变。
- `code/document/fragment.lisp`：
  - 新增 `%fragment-container`：根级范围取文档节点；**同一父容器内**的嵌套范围取
    该块的 `children`（表格单元内部分选中的复制由此成立）；端点跨父容器仍报
    `document-boundary-error`；
  - `%localize-position` / `%localize-annotation` 把文档坐标换成「fragment 自己的
    根」坐标；`%relative-position` 改成按 depth 减路径分量，嵌套来源也能重定基；
  - `slice-nodes` 允许 `offset = run 长度`（注解末端天然落在 run 末尾之后），
    切出的空 text-run 丢掉、非文本节点（inline-object）保留；
  - fragment 若把某个块当成单个节点（根级取整块），块内注解**不可表示**，取片段
    时丢弃（`carried-p`），不写非法偏移。
- `code/buffer/storage/text-buffer-decorations.lisp`：text-buffer 的注解入口显式
  只收根级（它的投影是行/列）。
- 测试：`code/document/test/protocol.lisp` 把 D3 的「全拒绝」用例拆成
  `nested-paths-for-annotations-and-fragments`（注解/fragment 接受，insert 仍拒绝）、
  `nested-cross-run-annotation-and-fragment`（跨 run 注解 + fragment 裁剪/重定基）、
  `nested-fragment-concatenate-shifts-annotations`（拼接后注解平移）；
  `code/document/test/packages.lisp` 补 import。
- 端到端探针 `dev/probes/dp1-nested-write.lisp`：表格/段落块内部分文字复制返回
  fragment；粘回块内追加正文并加嵌套注解；**一次撤销同时撤掉正文与注解**（7/7）。
- 文档：`document-model.md` §2.4 改成新边界。

证据：`make test` **58/58**（document）+ 215/215（typesetting）+ 382/0 核心检查；
`check-page-*` 27/16/15/9、`check-backspace-range` 17/0、
`check-block-boundary-edit` 12/0、`make smoke` 5/0、eikonal.eikon 全部通过。
`dev/probes/dp1-baseline.lisp` 现在对前两项都打印「接受」（DP1.0 时是「拒绝」）。

### DP1.2 注解重映射收口（2026-12-08，完成）

- **规则搬进 document**：`%tree-block-annotation-mapper`（base 的四参数块内映射）
  改成 `eikonal.document:make-block-edit-annotation-mapper`（`annotation.lisp`），
  base 的 `%tree-block-annotation-mapper` 与 `%path-replace-index` 删除；base 只算
  「哪个块、哪个 run、新布局」，调用 document 的工厂。
- **一条重映射规则**：`%remap-run-annotations` 改成收 **start/end 两个 position
  mapper**，内部统一走 `map-document-annotations` + 端点规范化；
  `document-remap-annotations` 变成同一函数的特例（两端同 mapper）。删掉
  `%run-insert-annotation` / `%run-delete-annotation` /
  `%run-merge-insert-annotation` 三个 annotation→annotation 包装，offset 算术只剩
  在位置函数里（`%run-insert-endpoint` / `%run-delete-endpoint` /
  `%run-merge-insert-endpoint`）。
- **嵌套安全**：三个端点函数对路径 > 1 的位置只平移**顶层**分量（或整块被删时
  NIL），路径其余段原样；根级分支的语义不变。
- 测试：`code/document/test/protocol.lisp` 新增
  `nested-annotation-remap-after-root-edit`（根级插入/删除让块内注解随块平移）与
  `block-edit-annotation-mapper-shifts-within-run`（块内 run 插入/删除的端点映射）；
  `dev/probes/dp1-nested-write.lisp` 增加 session 级回归：块内打字后注解端点
  1..3→1..5，undo 回到 1..3，redo 再回 1..5。
- 证据：document 测试 **69/69**；`make test` 382/0；`check-backspace-range` 17/0、
  `check-block-boundary-edit` 12/0、`check-page-*` 27/16/15、`make smoke` 5/0、
  eikonal.eikon 全部通过；DP1 探针 **10/10**。

### DP1.4 文档与测试收口（2026-12-08，完成）

- `document-model.md` §2.4 / §2.5：位置允许 `offset = run 长度`；注解与 fragment
  接受嵌套路径；insert/delete/replace 仍根级；块内注解的单一重映射规则。
- `document-contract.md` §4：补上同一条边界与 DP1.2 的单一规则；状态行更新。
- D3 结果加「DP1.0 复核」注记（见 [D-editor-correctness.md](D-editor-correctness.md) §9）。
- 测试：原 `nested-block-paths-are-root-only-for-document-primitives` 已按最终边界拆成
  `nested-paths-for-annotations-and-fragments` + 两条 fragment/注解用例；
  `make-block-edit-annotation-mapper` 与根级编辑后的嵌套重映射各有单元用例。
- 遗留（明确不做/移交）：DP1.3 不开；页面格式的 run 样式/注解序列化归
  [PF2](PF2-page-run-styles.md)。

### 开的切片

- **DP1.1**（注解 + fragment 接受嵌套路径）：`check-annotation-span` 接受嵌套端点
  （叶节点 text-run 允许 `0 ≤ offset ≤ length`，其他节点 offset 0）；fragment 的
  `%relative-position` / `%shift-annotation` 保留 path 段；yank 的块内分支变成
  活代码。
- **DP1.2**（注解重映射收口）：`%tree-block-annotation-mapper` 的规则收进
  document，`document-swap-node :remap-annotations` 与 `document-remap-annotations`
  合成一条。
- **DP1.3 不开**（只保留 D3 的根级 insert/delete/replace）。
- **DP1.4**（文档与测试收口）在 DP1.1/DP1.2 之后做：`document-model.md` §2.4
  写「注解/fragment 接受嵌套；insert/delete/replace 仍根级」，D3 结果加复核注记。

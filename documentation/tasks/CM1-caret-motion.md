# CM1 · 光标移动 / 删除语义收敛：一个位置、一个「一步」、一个删除范围（in-progress）

> 状态：**in-progress**（2026-12-07 登记；CM1.1 已落地，CM1.2–CM1.6 为 design）。
> 下一步 CM1.2（退格复用移动层）。
> 来源：作者 2026-12-07「退格依然不行。我感觉整个光标移动设计和逻辑层依然有问题。
> 现在各个界面都统一走 document 模型，本质上都是 eikon 文档，光标的移动逻辑也应该
> 统一。仔细检查一下深层结构设计」。
> 相关：[../interaction-state.md](../interaction-state.md) §3（「光标：一个 position」）、
> [D-editor-correctness.md](D-editor-correctness.md)、[../soft-wrap.md](../soft-wrap.md)。

## 0. 问题

作者报「在编辑面板按退格没反应」，多轮排查后定性：**这不是一个点上的 bug，而是三处
语义没有统一**。四条已核对的事实（2026-12-07）：

1. 有一次按键根本没到页面：input trace 显示 `:FOCUS (:KIND :INPUT … CHAT-INPUT-PANE)`，
   45 ms 后 `:COMPOSER :FROM T :TO NIL` + `:FOCUS :INPUT → :TRANSCRIPT`；文档
   `edit-epoch` 未变。键进了聊天框。
2. 焦点在页面上、光标在文档起点 `(0,0)` 时，退格是**静默** no-op：没有消息、没有响铃、
   模式行不变 —— 与「键没送到」在界面上无法区分。
3. 插入空格成功（页面 revision 19 → 22），同一次会话里退格不生效。**插入通、删除不通**
   把范围锁定在删除路径本身，而不是键位表或可编辑判定。
4. `editor {op:"commands"}` / `{op:"where-is"}` 在这页上连续三次 5 秒超时 —— 调这类
   bug 最需要「这个手势现在解析到哪张表、哪个命令」，而它不可用。

结论：界面的**键位**已经统一（都走 document），真正没统一的是三层语义 ——
**位置表示**、**移动单位**、**删除范围**。

## 1. 现状证据（2026-12-07 读码）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 退格自己重算左邻 | `code/gui/clim-esa/document-editor-commands.lisp:64-86`、`:88-121` | 不复用移动层；块内/扁平两条分支规则不同 |
| 块内分支失败会 `move-caret :right` | 同上 `:98-111` | 静默 no-op，且那次「回退」是真实右移，可能把光标推进相邻公式 |
| 左移在块首会跨块 | `code/gui/clim-esa/document-surface-path-motion.lisp:99-101` | 同一位置 `←` 能走、退格不能删 |
| `:line-break` 节点特判 | `document-editor-commands.lisp:72-79` | 删除侧独有规则，移动侧另有一套（`motion-core.lisp:20-22`） |
| 左右 = 节点/路径模型 | `code/gui/clim-esa/document-surface-motion-core.lisp:8-71` | 扁平 `(index . offset)` 视图 |
| 上下 = 版面像素模型（~180 行） | 同上 `:260-443` | 没有 layout 时退回按节点，注释直说「聊天里就是上一条消息」（`:31-36`）：同一个键语义随运行时变 |
| 方向键 + 行内对象规则写了三遍 | `document-surface-commands.lisp:66-90`（`OWNED`）、`document-surface-command-table.lisp:109-127`（`owned-before`）、`document-editor-commands.lisp:159-175` | `:72` 原话：「这里和 `COM-DOCUMENT-SURFACE-RIGHT` 的 `OWNED-BEFORE` 是同一个时序」 |
| 位置有两种类型 | `motion-core` 只吐 `(index . offset)`；`path-motion` 吐带 path 的 position | 退格两条分支正是这两种类型的镜像 |
| 光标 4 处真值 + 4 个手工同步点 | `document-surface-command-table.lisp:171-191`、`focus-target.lisp:312-328`、`document-editor-commands.lisp:185` | 每个同步点都带一段「以前这里错了」的注释 |

### 1.1 文档与代码已漂移（可直接证伪）

`interaction-state.md:123-126` 说移动按 **unit + direction** 走同一个 kernel，单位有
`:character / :display-line / :line-edge / :word / :paragraph`。实际注册的只有四个：

- `:character`、`:display-line` —— `document-surface-repaint.lisp:500-503`
- `:entry` —— `dired.lisp:239`
- `:heading` —— `chat/chat-list-fold.lisp:137`

`:line-edge` / `:word` / `:paragraph` **在 `document-surface-repaint.lisp` /
`document-surface-commands.lisp` / `text-editing-commands.lisp` 里一次都没出现**
（2026-12-07 grep）。也就是说：词的移动走 `document-word-range`
（`text-editing-commands.lisp:8-20`），行首尾走 `com-document-surface-line-start/end`
（`document-surface-command-table.lisp`）—— 都还是 kernel 之外的独立实现。

## 2. 设计

### 2.1 一个位置类型

移动一律返回**带 path 的 document position**；`(index . offset)` 降级为派生视图
（`DOCUMENT-POSITION-INDEX` / `-OFFSET` 照旧可用，但不再是独立的「第二套位置」）。
退格的块内 / 扁平两条分支随之合并成一条。

### 2.2 一个「一步」

`DOCUMENT-SURFACE-MOVE` + unit handler 已经是正确形状（`document-surface-repaint.lisp:384-407`），
缺的是**补齐单位并让所有导航都走它**：先把 `:line-edge` / `:word` / `:paragraph`
真注册上（`:word` 直接复用 `document-word-range` 的边界计算），再让 line-start/end、
词移动命令改为调 `DOCUMENT-SURFACE-MOVE`。此后「怎么走一步」只有一个定义。

### 2.3 删除 = 移动 + 取范围

`COM-DOCUMENT-EDITOR-BACKSPACE` / `-DELETE` 不再自己算前驱：

```lisp
(let ((left (target-from-move :character :left)))   ; 与 ← 同一个函数
  (if (position= left caret)
      (no-op-visible "已在文档开头")
      (session-edit session :delete-text :range (range left caret))))
```

跨块、跨行、`:line-break`、行内对象前后的语义于是只有一处，改一处即同时改到
移动与删除。

### 2.4 no-op 必须可见

块首 / 文档首 / 对象根上的删除走同一条反馈：`display-message` 一句话 +（可选）模式行
提示。**静默失败是当前最大的可诊断性损失** —— 它让「逻辑错」和「键没到」看起来一样。

### 2.5 键盘路由与位置逻辑分开

「谁收这个键」（`FRAME-CHAT-FOCUS`）与「这里能不能编辑」（`document-surface-editable-p`）
是两件事，现在靠两层不同机制各自判断，且聊天面板的组合会吞掉未绑定手势
（`chat/chat-input-history.lisp:176-178`：`FRAME-CHAT-TRANSCRIPT-ACTIVE` 为真时所有未绑定
手势走 `com-chat-transcript-ignore`，**什么也不做**）。这一层要么把「吞掉」也变成可见
（一次性提示"按键被对话区接收，点编辑区继续"），要么不吞。

## 3. 阶段与验收

**CM1.1 no-op 可见**（最小、只碰 `document-editor-commands.lisp`）：两处 `when start`
与块内分支失败时发 `display-message`。
验收：文档起点、块首 offset 0 按退格都有提示；`make test` 全绿；现有像素快照零变化。

**CM1.2 退格复用移动层**：`%document-editor-backspace-range` 改为调移动层；删掉
`:line-break` 特判的重复实现；块内分支失败不再 `move-caret :right`。
验收：`(0,0)`、块首、行首 `:line-break`、行内对象左右四个位置各一条回归用例，
且**删除结果与先按 `←` 再判位置的结果一致**（同一判据写进用例）。

**CM1.3 三份方向键规则合一**：`move-caret-with-object` / `com-document-surface-right`
的 `owned-before` / `com-document-editor-left-right` 合并为一个函数。
验收：公式左右两侧进出、`f(x)` 在最前面按左键、公式末尾右键三个既有回归不变。

**CM1.4 移动单位补齐**：注册 `:line-edge` / `:word` / `:paragraph`；`M-f`/`M-b`/`C-a`/`C-e`
改走 kernel；同步修 `interaction-state.md:123-126`。
验收：`make test` 全绿；`interaction-state.md` 与代码单位清单一致（§1.1 的漂移关闭）。

**CM1.5 位置类型收敛**（贵）：移动只产出 path position；`motion-core` 的
`%document-surface-move-left/right` 改为 path position 的薄封装。
验收：`(index . offset)` 只出现在派生视图与序号显示处；退格/删除只剩一条分支。

**CM1.6 可诊断性**：`lisp-inspect state` 打印光标 path；查 `where-is` / `commands`
的 5 秒超时（这页 173 节点 / 59 行内对象）。
验收：`state` 能唯一描述「光标在哪」；在同一页上 `where-is backspace` 不再超时。

## 4. 风险与约束

- **不变量**：`VIEW-STATE-CARET` 与 buffer point 的行一致性断言（`interaction-state.md:127`）
  在 CM1.5 前不能破；CM1.5 之后 point 由 caret 派生，断言可改成单向。
- **软换行**：`affinity` / goal column 的既有行为有 `check-typeset-surface` 用例
  （`motion-core.lisp:344-351` 的两种贴边），重构不得回退。
- **聊天转录区**：上下 = 上一条消息是**有意**的（`motion-core.lisp:31-36`），
  收敛位置类型时不能被「显示行」覆盖掉。
- **一次只改一条**：CM1.1 → CM1.6 逐条开窗，每条都留 `make test` 快照；不要在一次
  提交里同时动位置类型与单位注册。
- **拥有文件**（拆窗口时按条补全，暂列）：
  `code/gui/clim-esa/document-editor-commands.lisp`、
  `code/gui/clim-esa/document-surface-motion-core.lisp`、
  `code/gui/clim-esa/document-surface-path-motion.lisp`、
  `code/gui/clim-esa/document-surface-repaint.lisp`、
  `code/gui/clim-esa/text-editing-commands.lisp`、
  `code/gui/clim-esa/document-surface-commands.lisp`。

## 5. 结果

CM1.5（2026-12-07，已提交）：

- `%DOCUMENT-SURFACE-MOVE-LEFT/RIGHT` 改成接一个 **path position**、返回一个
  path position；块内转 `%DOCUMENT-SURFACE-MOVE-PATH-POSITION`，顶层才走扁平的
  `...-FLAT` helper。命令/单位/退格/Delete 都不再自己拼 `(index . offset)`。
- Delete 也加了 `DOCUMENT-SURFACE-DELETE-RANGE-AFTER`，与退格对称：文字内删下一个
  字符；行末/断点删到下一段文字起点；端点必须落在 text-run 上。命令层不再有
  「块内先右移、失败再回退」的分支。
- `check-backspace-range` 扩到 **17/0**：退格 11 条 + Delete 6 条（文本内、行末、
  断点、文档末尾、块内断点/拼接）。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；`BUILD-OK`；
  `check-caret-diagnostics` 4/0。

CM1.6（2026-12-07，已提交）：

- 新增 `DOCUMENT-CARET-DESCRIPTION`：输出 `path:offset 节点种类`（块内如
  `0.1:1 text`），不再只有根层 index。
- 新增 M-x `describe-caret`（全局命令，只读）与 `lisp-inspect-state`（检查当前
  view state；caret 槽的 `DOCUMENT-POSITION` 打印本来就带 path）。
- `node-at-point-object` 改用 `DOCUMENT-NODE-AT-PATH`：块内 `lisp-inspect` 现在
  看得到叶节点，而不是整个块。
- 新检查 `dev/checks/check-caret-diagnostics.lisp`：4/0；173 节点页描述正确；
  `where-is` 绑定扫描实测 **19ms**（阈值 5s），超时问题在当前命令表规模下
  没有复现，探针保留为回归。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；`check-gesture-names` 17/0；
  BUILD-OK。

CM1.2（2026-12-07，已提交）：

- 新增 `DOCUMENT-SURFACE-BACKSPACE-RANGE`（移动层）：扁平和块内只有一条规则，
  返回「要删的 range」，端点都落在 `TEXT-RUN` 上（树后端跨行编辑的要求）。
  - 普通位置：用移动层的左邻居（块内按 path）；
  - `LINE-BREAK`：范围 = 断点前文字末尾 → 断点后文字起点，删的是断点本身；
  - 文档/块开头：NIL。
- 退格命令删掉 `%DOCUMENT-EDITOR-BACKSPACE-RANGE` 与块内/扁平两套分支，也不再
  「先移动光标、失败再回退」；`try-inline-object-delete` 仍在最前。
- 新检查 `dev/checks/check-backspace-range.lisp`：11/0，覆盖顶层 `(0,0)`、文本内、
  行首断点、断点后文字起点、末尾断点、块首、块内断点/第二行末尾，并把 range 真正
  交给 `%TREE-DOCUMENT-DELETE` 验证两行拼接。
- 跑过：`make test` 382/0；`make smoke` SMOKE-OK；BUILD-OK。

CM1.3（2026-12-07，已提交）：

- `com-document-surface-left/right` 不再各写一套 `OWNED-BEFORE` / ENTER 规则，直接调用
  `DOCUMENT-SURFACE-MOVE-CARET-WITH-OBJECT`；编辑区的
  `com-document-editor-left/right` 本来就走这个函数，现在三个入口只有一套时序：
  移动前看对象是否已接管，移动失败才 ENTER，移动成功后对象再接管。
- 验收：`make test` 382/0；`make smoke` SMOKE-OK；`check-gesture-names` 17/0；
  eikonal.eikon `check-eikon-surface` 28/0。公式左右进出的人工回归没有 headless
  harness，仍按「真窗口按 ←/→ 离开公式」复核（本轮无活动 frame）。

CM1.4（2026-12-07，已提交）：

- 移动单位已补齐：`DOCUMENT-SURFACE-MOVE` 注册 `:character` / `:display-line` /
  `:line-edge` / `:word` / `:paragraph`（dired/chats 另有 `:entry` / `:heading`）。
- 命令入口全部走 kernel：C-a/C-e → `:line-edge`，C-左/右 与 M-f/M-b → `:word`，
  C-上/下 → `:paragraph`，方向键 → `:character`/`:display-line`。M-f/M-b 之前
  **没有绑定**，本轮补到 `document-surface-table`（`text-editing-table` 继承）与
  `motion-table`。
- `interaction-state.md` §1.1 的单位清单与代码一致；`check-cursor-writes.py`
  导航文件 0 处直接写 caret；`check-gesture-names` 17/0，三张表回环 537 条绑定；
  `make test` 382/0。

CM1.1（2026-12-07，已提交）：

- 改动：`code/gui/clim-esa/document-editor-commands.lisp` —— 退格的块内分支失败不再
  静默 `move-caret :right`，改为「回退光标 + `display-message`」；扁平分支 `when start`
  落空时提示「光标已在文档开头」。Delete 同样两处：块尾、文档末尾。
- 跑过：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` 382 检查 0 失败 / TEST-OK。
- 未跑：真窗口按键（无活动 frame），像素快照未重出；提示文案只在
  `display-message` 层，未做像素断言。
- 遗留：CM1.2（退格复用移动层）与 CM1.1 的「同一条反馈」尚未合并成一个 helper；
  等 CM1.2 改删除路径时一起收。

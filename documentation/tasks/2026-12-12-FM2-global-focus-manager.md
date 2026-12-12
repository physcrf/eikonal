# FM2 全局焦点管理器：context registry + modal stack + history

> 状态：**design（2026-12-12）**。只写规划，未开工；文件中的 API/切片是设计意图，
> 不是已实现事实。
>
> 目标：整个 eikonal 任意时刻只有 **一个 active focus/caret**；窗口、分窗、
> 问题框、M-x、isearch、ASK-PANE 都只是切换 active context。每个 frame/pane/层级
> 保存自己的上次指针；切回时恢复，进入下一级时压栈，退出时弹回。
>
> 非目标：本任务不重做 pane 布局/渲染；不改变 document 编辑语义；不把 CLIM
> output record 换成别的投影；不要求一次改完所有 legacy 直写。
>
> 关系：FM1 已完成 C1–C31、`eikonal.focus`、binding/transaction、session caret、
> 问题框/分窗/OS focus、M-x/isearch cursor。本任务接替 FM1.5 里“唯一指针/全局
> 栈”的部分，并把“窗口历史”和“模态层级”拆开；FM1 的探针与棘轮继续作为回归。

## 0. 为什么单一栈不够

1. **只保存当前链，不保存兄弟位置**：A→B→C 后，A/B 的 caret 不在栈顶；再点 A
   只能 push 新层，容易重复并丢历史。
2. **窗口切换与模态进入语义不同**：窗口要记住每个 pane 自己的位置并支持
   back/forward；模态是 LIFO，Esc/关闭必须回上一层。一个栈混用会让 `back` 和
   `Esc` 互相污染。
3. **树会变**：分窗、关闭、resize、frame 退出后，旧栈项可能指向已销毁 pane。
4. **一个 active 不等于一个保存位置**：分窗的每个 pane 都应记住上次停在哪，但
   任意时刻只允许一个 active、一个 port focus、一个可见 caret。

## 1. 不变量

1. 全局恰有一个 `active-context`；`editor state :cursors` 只有一个 active。
2. `port-keyboard-input-focus` 只由 active context 的 `event-target` 写；其它
   写入点只允许是既有 OS focus 单写者路径。
3. 栈/历史项只存不可变快照（cursor-id + location + revision + selection），不存
   live cursor 别名；恢复时按 revision 校验、越界夹取。
4. 窗口/pane 切换是 `activate`，不是 push；进入下一级是 `enter`，退出是
   `leave`。`back/forward` 只走 history，`Esc` 只弹 modal level。
5. 关闭/销毁 context 必须 `sync-tree`：移除 registry 项、修正 parent/children、
   active 落到最近合法祖先/兄弟，不能留下悬空 id。
6. 所有切换都走 `with-focus-transition`/journal/generation；入队重放按 generation
   丢弃过期异步回调，重复 enter/leave 幂等。
7. inactive frame/pane 不接收键盘事件；只保留保存位置。

## 2. 数据模型

```lisp
(defclass focus-manager ()
  ((contexts :initform (make-hash-table :test #'eq)) ; id -> focus-context
   (root-ids :initform '())
   (active-id :initarg :active-id :accessor focus-manager-active-id)
   (active-path :initform '())        ; root -> active，含 modal/command level
   (modal-stack :initform '())        ; 当前路径上的 LIFO 层级
   (history :initform (make-array 0 :adjustable t :fill-pointer 0))
   (history-index :initform 0)
   (generation :initform 0)
   (transition-in-flight :initform nil)
   (queue :initform '())))
```

```lisp
(defstruct (focus-context (:constructor %make-focus-context))
  id            ; 稳定身份：frame/pane/level
  kind          ; :frame / :pane / :modal / :command
  parent-id
  children      ; 树结构；modal 可为空
  cursor-id
  location      ; 不可变 location（navigable + position + revision）
  selection     ; anchor/marks 快照
  event-target  ; 键盘事件目标 pane/stream
  command-table
  binding-kind)
```

- `focus-context` 的身份是 id；保存位置是该 context 的可变槽，但写入只发生在
  `activate`/`leave` 的快照/恢复事务里。
- pane 仍拥有自己的 session/cursor 身份；只有 active context 的 cursor 是“真相”，
  其它是保存指针。
- 同一 document 的多个 pane 允许各自保存位置；切回时恢复该 pane 上次位置。

## 3. 操作语义

| API | 语义 |
|---|---|
| `focus-activate (manager id &key record-history)` | 快照当前 context → 设 active → 恢复目标快照；默认写 history |
| `focus-enter (manager level)` | 当前 context 下压入 modal/command level；active 移到新 level |
| `focus-leave (manager &key reason)` | 弹当前 level；恢复上一层保存的 location/selection/port focus |
| `focus-back / focus-forward` | 只移动 history 游标，恢复目标 context 快照 |
| `focus-switch-frame / focus-switch-pane` | 组合 `activate`；连续同 id 不重复记录 |
| `focus-jump (manager location)` | 当前 navigable 内移动 cursor；只更新栈顶 location，不改 history |
| `focus-sync-tree (manager)` | split/close/resize 后对齐 parent/children/root-ids；清理悬空项 |
| `focus-restore-context (id)` | revision 校验/夹取；文档变短/删除时回退到合法位置 |

默认策略：

- 窗口切换用 `activate`，history 保留 back/forward；栈只给 modal 用。
- 连续 `activate` 同一 context 不新增 history。
- history 是一个有界 ring（默认 64），保留根 context；去重连续项。
- `enter` 时若同 kind 同 owner 已存在且未结束，复用而不是重复压栈。
- `sync-tree` 后如果 active 被销毁：依次尝试 parent → 最近 sibling → root。

## 4. 与现有实现的映射

| 现有 | 目标 |
|---|---|
| `code/focus/types.lisp` `focus-frame` 的 `binding-stack` | 改为 `focus-manager` 的 `modal-stack` 投影；不再承担窗口历史 |
| `code/focus/transaction.lisp` `with-focus-transition`/journal | 保留为所有 `activate/enter/leave` 的事务壳；增加 history/generation 记账 |
| `code/focus/protocol.lisp`/`types.lisp` cursor/binding | 继续用不可变 location/快照；新增 context id 解析 |
| `code/gui/clim-esa/focus-target.lisp`（或同等投影） | 从 `focus-manager-active-id` 派生 pane/session/caret；删除 current-window 二次推导 |
| `code/gui/clim-esa/gui-events.lisp` OS focus/port write | 只切 root frame context；inactive frame 不写 active；port 写入仍单点 |
| 分窗点击/C-x o/关闭（`windows-*`/`document-surface-hit-test`） | `focus-activate`/`focus-switch-pane`；关闭后 `focus-sync-tree` |
| `question-focus.lisp`/`questions-ask.lisp` | 打开 `focus-enter :modal`，关闭 `focus-leave`；删除手写 restore-target |
| `isearch*.lisp`/`smex.lisp` | 读键绑定不变；打开/关闭改成 `enter/leave`；query/cursor 仍在 binding |
| `document-surface-caret.lisp` | 只画 active context 的 cursor；不显示 inactive 保存指针 |
| `platform-ui.lisp` editor state | 报 `:focus {:depth, :kind, :active-id, :pane}`；`:cursors` 只列 active |
| `code/base/document-session.lisp` session cursor | 保留 per-document/per-pane cursor；manager 只存快照和 active 解析 |

## 5. 切片

### S0 纯层契约与测试（design）

- 新建 `code/focus/manager.lisp`：`focus-manager`、`focus-context`、
  history/modal-stack、`activate/enter/leave/back/forward/sync-tree`。
- 新建 `dev/probes/check-focus-manager.lisp`：单 active、快照恢复、revision
  夹取、重复 activate 去重、history 有界、enter/leave 幂等、随机 fuzz。
- 不接 GUI；现有 focus 行为不变。

### S1 影子接入

- 在 GUI 里从现有 binding/session 状态构造 manager，只读断言：
  - active id 与当前 port focus 一致；
  - 每次 binding push/pop 都能在 modal-stack 找到对应项；
  - 不写任何现有状态。
- 所有现有 focus 探针保持绿。

### S2 窗口/pane 切换

- `focus-activate` 接管点击、C-x o、分窗创建、关闭、frame 切换。
- 保存/恢复 active pane 的 caret/selection；关闭 pane 后 `sync-tree`。
- 探针：A→B→C→A 恢复 A 位置；关闭非 active pane；multi-frame；dormant。
- port focus 仍单写。

### S3 模态层级

- question/M-x/isearch/ASK-PANE 改 `enter/leave`；删除手写 restore-target。
- `Esc` 只 leave；`back` 只 history。
- 探针：question 44+、mx、isearch、历史 isearch、ask-pane 12+；关闭后 caret
  精确恢复，depth 回原值。

### S4 文档指针统一

- 给 document 实现 `navigable-next/prev/item-at/capabilities/revision`：
  `:character`/`:word`/`:line`/`:paragraph`。
- `text-cursor` 的 `cursor-move` 在 document 上真移动；GUI 移动命令改走
  `cursor-move`，再写 session caret。
- 探针：纯层 character/word/line 前后/边界/revision；当前“caps=NIL、move 不动”
  必须变红。

### S5 清理与验收

- 删除旧 `binding-stack`/current-window 二次推导；legacy 写入降棘轮。
- `make focus-acceptance`、`make test`、`make smoke` 全绿。
- 活窗 L3（XWayland + Mutter RemoteDesktop 键注入）：
  - M-x 打开/过滤/Esc；
  - 问题框单选/多选；
  - 分窗点击/C-x o/关闭；
  - 输入文本后 caret/位置；
  - 截图与 state 断言。

## 6. 验收判据

- 任意时刻只有一个 active cursor/port focus；inactive pane 不画 caret、不收键。
- A→B→C→A：A 的旧 location/selection 恢复；B/C 仍各自保存。
- 打开问题框/M-x/isearch 再关闭：depth 回原值，原 caret 恢复。
- 关闭 active/非 active pane、resize、frame exit：registry/tree 无悬空项，
  active 落到合法位置。
- revision 变化/文档变短：恢复夹取到合法位置，不回到不存在的位置。
- 纯模型 `cursor-move` 在 document 上 character/word/line 正确移动。
- 随机 activate/enter/leave/close/back/forward：无 in-flight、generation 单调、
  history 不超界、重复操作幂等。
- 静态棘轮：`cursor-writes` 49 不升；`focus-port-writes` 14 不升；
  `focus-rederive` 16 不升。

## 7. 风险与待决

1. **history 的语义**：back/forward 是否跨 frame？默认跨全局 context；frame
   root 作为 history 项。
2. **切换是否保留 inactive pane 的 cursor 身份**：默认保留，只有 active 生效；
   如果要求“全局只有一个 cursor 对象”，需要在 S0 前改模型。
3. **modal 是否进入 history**：默认不进 history，只进 modal-stack；避免 Esc 与
   back 混淆。
4. **CLIM accept-values 表单**：live 已确认不可用；S3 不依赖它，ASK-PANE 后续
   应换自绘垂直表单，`form-cursor` 由 manager 驱动。
5. **性能**：history/context 查找必须 O(1)（hash id），每次切换不分配新 cursor；
   沿用 FM1 延迟探针。

## 8. 拥有文件（预计）

- 新增：`code/focus/manager.lisp`、`dev/probes/check-focus-manager.lisp`、
  `dev/probes/check-focus-history.lisp`。
- 修改：`code/focus/packages.lisp`、`protocol.lisp`、`types.lisp`、
  `transaction.lisp`、`eikonal.focus.asd`。
- GUI：`focus-target`/`gui-events`/分窗关闭命令/`question-focus`/
  `questions-ask`/`isearch*.lisp`/`smex` hooks/`document-surface-caret`/
  `platform-ui`。
- 文档/探针：本文件、`focus-model.md`、`documentation/tasks/README.md`、
  `documentation/README.md`、`CHANGELOG.md`、相关 probe。
- 规则：只 `git add` 自己改的文件；不 `git add -A`；不动其它窗口的
  `code/chat/harness/*`、`dev/agent-eval/bugfix/run-turn.lisp`。

## 9. 结果（待填）

未开工。开工后在这里记录：改了哪些文件、跑了哪些命令、数字、偏差与阻塞。

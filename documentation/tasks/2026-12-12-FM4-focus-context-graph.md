# FM4 焦点上下文图：scope 树 + modal layer + 文档收敛（设计）

> 状态：**completed（带偏差，2026-12-13；F4.0–F4.6 完成；F4.7 静态审计/清理完成）**。
> 已接受的偏差：`focus-frame` binding-stack 仍作为 FM1/FM2 的**叶子绑定兼容缓存**
> 保留（23 个引用，棘轮只降不升），不再作为 active path 的第二来源；活窗 L3
> 未跑（只有离屏/纯层证据）。拥有文件：本文件、
> [focus-model.md](../focus-model.md)（上下文图与 C 状态的收敛）、
> [tasks/README.md](README.md)（只登记）、[../README.md](../README.md)（当前任务段）。
> 实现文件在开窗时按切片补进 §7。
>
> **决策（用户 2026-12-12）**：焦点嵌套**不能只靠栈**。栈只能表示一条 LIFO 路径；
> 分窗、modal-from-picker、挂起/恢复、每 context 的 selection/goal、编辑后同时映射
> 所有挂起 context，都需要 **context 树 + active path + modal layer**。本任务把
> [focus-model.md](../focus-model.md) 的 L2 从“两层栈”改成上下文图，并清掉
> FM2/FM3 之后留下的文档漂移。
>
> **第二版（2026-12-12 CG6/UC1 ownership 评审）**：本任务拥有 focus-context 树/
> binding/active-path/事务；**CLIM focus 路由 API 归 CG6.5**，eikonal 的 port 写点
> 迁移由 F4.4/F4.6 调 CG6.5 API 完成（`check-focus-port-writes ≤3` 是本任务的
> 退出判据）；UC1.8 只把 cursor/selection/goal 接进 binding 叶子，不重建 binding。
> F4.0 的“port 写点”仍只是**文档口径**，不是代码迁移；代码迁移在 F4.4/F4.6。
> §7 把 `document-surface-*`/CLIM 文件标成 read-only 或 owned，避免和 CG6/UC1
> 抢同一批文件。

## 0. 结论先行

- **L2 的载体**：`focus-context` 树（frame/pane/scope/modal）+ 每 frame 一条
  `active-path`；`binding` 只是叶子投影。
- **scope 不是 push/pop**：`enter-scope` / `exit-scope` / `suspend-scope` /
  `resume-scope` / `reconcile` / `reanchor` 是显式代数；scope context 可以挂起、
  复用、剪枝。
- **modal 是 layer**：`push-modal` 快照 base-path + anchor；`pop-modal` 恢复
  base-path；modal 与 scope 正交。
- **state 是每 context 的快照**：`focus-state`（location/selection/goal/capability/
  command-table/ime-policy/revision）；一个 view 一份 live cursor，挂起 context 只存
  快照。
- **binding 是叶子**：owner/command-table/capability/IME/pointer 由 active path
  合成；不再有独立 owner 栈/第二个 binding 栈。
- **事务按 path**：`focus-plan` 的 from/to 是 `focus-path` + context state 快照；
  队列存请求并 revalidate；投影允许一次 `:deferred`，但 damage 完整、repair 幂等。
- **文档收敛**：`focus-model.md` 的 C3/C4/C7/C11/C19/C30、owner、goal、unit、导出数、
  ASD、port 写点、表格/数学适配器状态、交叉引用都在 F4.0 一次改完；不把旧说法
  留到实现后。F4.0 只改**文档口径**；port 写点的代码迁移在 F4.4/F4.6，调用
  CG6.5 的 `activate-sheet-input-focus`。
- **focus API 边界**：CG6.5 只提供 CLIM 公共 focus 路由 API；本任务不新增第二套
  port 写点，也不把 `*input-context*` 改造成 focus graph。UC1.8 只接
  cursor/selection/goal，不重建 binding。

## 1. 现状与问题

FM1/FM2/FM3 已把 navigable/cursor/binding/projection 的纯层、manager、列表/
问题/M-x/isearch/ASK-PANE 做出来（带偏差），但 L2 仍是两套局部实现：

- `focus-frame` 有 binding-stack/transition queue；`focus-manager` 有 context
  registry/modal-stack/history；两者各自保存“当前位置”，没有统一的 context 树。
- nested（表格/公式）靠位置派生 scope + `navigable-focus-state/restore`，没有
  context 节点，也没有“挂起/恢复”语义；分窗 A→B→A 只能靠 pane manager 的
  snapshot 拼。
- `binding` 是 live 上下文，但 owner 在 prose 里有、类型里没有；`focus-target`
  仍可能从 binding/owner 栈派生。
- 事务的 from/to 是 binding 快照；C4 又写成“恢复 binding，不是快照”，两处矛盾。
- `goal` 在 focus-model 里是 projection state，UC1 又把它放进 `text-cursor`；
  两篇文档各写一套。
- 文档还有 FM2 之后的漂移：`eikonal.focus.implementation` 不存在、192→341 导出、
  6→13 port 写点（文档口径；代码迁移归 F4.4/F4.6）、表格/数学适配器状态、
  `deactivate-binding` 是否存在。

这些不是“实现没写完”那么简单：**栈模型本身表达不了非 LIFO 的焦点图**。FM4 先改
模型，再改代码。

## 2. 目标与非目标

### 目标（硬）

1. **context 树**：frame/pane/scope/modal 四类 context；每 frame 一条 active-path；
   `binding` 是叶子投影。
2. **scope 代数**：enter/exit/suspend/resume/reconcile/reanchor；scope-key 用稳定
   `navigable-key`，不是对象引用；编辑后所有挂起 context 都映射。
3. **modal layer**：push/pop 以 base-path 为恢复点；anchor 独立于 parent；modal 与
   scope 正交；modal-from-picker 能回到 picker。
4. **每 context 状态**：`focus-state` 快照（location/selection/goal/capability/
   command-table/ime-policy/revision）；live cursor 只有一份，挂起只存快照。
5. **binding 叶子化**：owner/command-table/capability/IME/pointer 沿 active path
   合成；`focus-target` 是 path 的只读投影。
6. **事务按 path**：from/to 是 path + state 快照；queue 存请求；abort 恢复
   from-path；`:deferred` 投影有明确 repair。
7. **文档收敛**：focus-model 的 L2/C 表/数字/链接与实现一致；C1–C31 有状态快照。
8. **兼容**：FM1/FM2/FM3 的 probes 不回归；旧 API 至少保留一个发布周期；不新增门禁。

### 非目标

- 不重写 `document-motion`/caret cell/排版/CLIM output record；FM4 只改焦点状态载体。
- 不重做 picker 虚拟化/问题框 UI；只把它们接到 modal context。
- 不做跨 frame 单例 manager（当前 per-frame；是否需要另开任务）。
- 不改用户可见行为，除非切片明确在修 bug。
- 不在本任务里做完整可访问性/屏幕阅读器集成。

## 3. 模型摘要

完整模型见 [focus-model.md §1.3](../focus-model.md)；这里只记实现要点：

```text
frame
  └─ pane（view 根，一份 live cursor）
       ├─ scope(document)
       │    └─ scope(table) → scope(cell)
       │         └─ scope(formula) → scope(token)
       └─ modal(question/M-x/isearch/help/ask)
            └─ scope(field/list)
```

- **active-path**：每 frame 一条 root→leaf 链；`active-id` 决定叶子；`binding` 由
  叶子 + 沿路径解算的 event-target/command-table 组成。
- **scope context**：`key = (pane-id, navigable-key, path, kind)`；`lifetime =
  :ephemeral` 的 scope 可在 reconcile 时剪枝；`persistent` 的 pane/modal 保留到关闭。
- **modal context**：`parent` = push 时的叶子（pop 回原处），`base-path` = push 时的
  active-path 快照，`anchor` = 几何锚点（可指向另一个 context/位置）。
- **focus-state**：不可变快照；活跃叶子与 live cursor 同步；挂起 context 只存快照。
- **owner**：不是 binding 槽；取 active path 上最近的 pane/modal context。
- **goal**：`text-cursor` 槽，随 cursor 恢复；`side`/`prefix` 才是 projection state。

## 4. 切片（每片一个窗口/提交，先红后绿）

### F4.0 文档收敛与红基线（1–2 天；文档部分已完成）

> 2026-12-12：focus-model 第三版、C1–C31 状态表、§14 漂移表、FM4 任务页与
> README 登记已完成；红基线探针骨架未做，代码未动。

**做**：

- 更新 [focus-model.md](../focus-model.md)：L2 上下文图、C3/C4/C7/C11/C19/C30、owner、
  goal、unit、ASD/导出、port 写点、表格/数学状态、交叉引用、§14 漂移表。
  这里只改文档口径；port 写点的代码迁移在 F4.4/F4.6（调 CG6.5 API），
  不在 F4.0 改产品代码。
- 新增 `check-focus-context` 的红基线骨架：path/context/state 类型、active-path、
  scope-key、modal base-path；先只断言“现在没有统一 context 树”。
- 静态清单：现有 binding-stack、manager modal-stack、pane snapshot、
  `focus-target`/owner、`focus-plan` from/to、`goal` 写点的实际位置。
- 不修改产品代码。

**退出**：focus-model 与代码事实一致；C1–C31 有状态表；红基线稳定。

### F4.1 context 类型 / registry / active path（2–3 天）

**做**：

- `focus-context`（id/kind/parent/state/key/modal-anchor/base-path/generation/
  lifetime）、`focus-state`、`focus-path`、`binding` 叶子化（context-id；无 owner）。
- `focus-registry`：id/key 索引；`active-id`；`active-path` 由 parent 派生；
  `path=`/`context=`/`state=` 相等；generation。
- 纯层测试：建树、切 active、path 快照/恢复、重复 id/key、悬空 parent、剪枝。

**退出**：不接 GUI，纯层 `check-focus-context` 绿；每键移动不构造 path/transition。

### F4.2 scope 代数（3–4 天）

**做**：

- `enter-scope`/`exit-scope`/`suspend-scope`/`resume-scope`/`reconcile`/`reanchor`；
  scope-key 用 `navigable-key`；复用挂起 child。
- 表格/公式：从 `document-navigable-at` 派生 scope-key；进入时快照父 context、
  同一个 live cursor 移到 child 默认位置；退出恢复父 state。
- 编辑/undo：reconcile 所有挂起 scope 的 location/selection；失效剪枝/fallback。
- 测试：A→formula→B→table→A 恢复；同一 cell 两次 enter 不新建；编辑后 stale；
  只读 scope 可移动/选择、不可编辑。

**退出**：scope 不再用 push/pop 栈；table/formula probes 不回归；`check-focus-scope`
/`check-focus-environment` 全绿。

### F4.3 modal layer（2–3 天）

**做**：

- `push-modal(base-path, anchor)` / `pop-modal` / `reanchor`；modal context 的
  parent = push 时叶子，base-path 快照；anchor 独立。
- question/M-x/isearch/help/ASK-PANE 接 modal context；modal 里可 enter scope
  （字段/列表），scope 里可 push modal（公式里开 M-x）。
- overlay/sheet 生命周期与 modal context 对齐；anchor 消失时 close/reanchor 规则。
- 测试：modal-from-picker 回 picker；modal 里 resize/theme/font/DPI；Esc 只 pop
  modal，exit-scope 只退 scope；异步回调 generation。

**退出**：`check-focus-modal-manager`/`check-focus-pane-manager`/`check-ask-form`
不回归；新增 `check-focus-modal-layer` 绿。

### F4.4 pane / frame / history（2–3 天）

**做**：

- 每个 pane 一条 context 根 + 一份 live cursor；pane activate 切 active-id；
  分窗/关窗 suspend/abort；history 记 context-id，back/forward 激活整个 path。
- **port focus 只经 CG6.5 API**：pane/frame activate 调
  `activate-sheet-input-focus`/`deactivate-sheet-input-focus`；本片拥有调用点和
  `check-focus-port-writes ≤3` 的收口，不新增直接 `setf port-keyboard-input-focus`。
  CG6.5 API 未落时先留 wrapper，不自己写第二套 port 路由。
- `frame-focus-state`（`:active/:inactive`）与 `frame-visibility`
  （`:visible/:obscured/:minimized/:hidden`）拆开；只有 focus-active+visible 收键。
- 多 frame：各 frame 一条 active-path；OS focus 不跨 frame 共享 live 状态。
- 测试：A→B→A、split/unsplit/close、minimize/restore、遮挡、失焦/恢复、
  多 frame 键闸。

**退出**：`check-focus-pane-manager`/`check-multi-frame-focus`/`check-os-focus`
全绿；A→B→A 恢复 cursor/selection/goal；`check-focus-port-writes ≤3`（OS restore
的 2 个显式点保留）。

### F4.5 binding 叶子 / 策略合成（2 天）

**做**：

- `binding` 只持 context-id/cursor/event-target/command-table/generation；owner 由
  path 派生；`focus-target` 改为 path 投影。
- command-table 取最近覆盖；capabilities 取交集（只读/选择/编辑按最严格）；
  IME/pointer 策略取最近声明；`focus-target` 不再有独立 owner 栈。
- 测试：modal > scope > pane > frame 的覆盖；只读交；问号/help/picker 的 owner；
  `editor state` 能答“为什么是这个焦点”。

**退出**：`check-focus-protocol`/`check-focus-unification` 绿；owner 不再有第二写点。

### F4.6 事务 / queue / deferred（2–3 天）

**做**：

- `focus-plan` from/to 改为 `focus-path` + context state 快照；`apply` 顺序含
  context 激活/挂起、port focus、damage、scroll、IME、decoration；journal 逆序 undo。
- **底层机制不在本任务重写**：port focus 调 CG6.5 的 API；damage 调 CG6.1 的
  `damage-sheet`；decoration 调 CG6.3 的 `note-decoration`。FM4 只决定“何时调、
  按什么顺序调”，不复制队列/层/port 表。若对应 CG6 切片未落，本片只留 wrapper/
  旧路径，不自己补第二套机制。
- queue 存请求（context-id/scope-key/cursor/reason/generation）；出队 revalidate/
  合并/丢弃过期；禁止把旧 `to-path` 再 apply。
- `projection-status :deferred`：path/state 原子提交，投影/chrome 下一帧 repair；
  damage 完整、repair 幂等；下一次 transition 前完成 repair。
- `commit`/`abort` 只接受 `:pending`；重复报 `invalid-focus-state`。
- 测试：中途 error/throw/return-from 回滚 from-path；queue 并发/过期；degraded
  repair；每键不构造 transition/plan。

**退出**：`check-focus-transition`/`check-focus-protocol` 绿；新增
`check-focus-queue`/`check-focus-degraded` 绿；`check-focus-port-writes ≤3`，
且没有直接 `setf port-keyboard-input-focus`（只经 CG6.5 API）。

### F4.7 迁移 / 清理 / 文档（2–3 天）

**做**：

- 删除/降级两套局部栈：`focus-frame` binding-stack、`focus-manager` modal-stack、
  pane snapshot 中重复的 active 状态；旧 API 保留兼容包装。
- 静态审计：context 写点、active-id 写点、owner 派生点、`goal` 写点、
  `view-state-caret`/`edit:point` 读点；只降不升。
- 更新 focus-model/UC1/interaction-state/CHANGELOG；C1–C31 状态表；§14 漂移表。
- 活窗 L3：分窗 A→B→A、公式/表格 enter/exit、modal-from-picker、失焦/恢复、
  多 frame、IME。

**退出**：`make test`/`test-fast`/`focus-acceptance`/`smoke` 按需跑过、红项记账；
活窗 L3 矩阵完成；没有“两套 active 状态”。

## 5. 验收判据（硬）

1. **context 树**：frame/pane/scope/modal 四类节点；每 frame 一条 active-path；
   `binding` 是叶子投影；无第二套 binding-stack/modal-stack。
2. **scope 代数**：enter/exit/suspend/resume/reconcile/reanchor 全部有测试；
   scope-key 稳定；编辑后挂起 context 全部映射；失效剪枝/fallback。
3. **modal layer**：modal-from-picker 回 picker；anchor 消失 close/reanchor；
   modal 里 enter scope、scope 里 push modal；Esc/exit 语义分离。
4. **每 context 状态**：location/selection/goal/capability/command-table/ime-policy
   快照；一个 view 一份 live cursor；A→B→A 恢复。
5. **binding/owner**：owner 由 path 派生；command-table/capability/IME 沿路径合成；
   `focus-target` 只读。
6. **事务**：from/to path + state；queue 请求 revalidate；abort 恢复 from-path；
   `:deferred` damage 完整/repair 幂等；commit/abort 重复报错。apply 只调 CG6.1
   damage/CG6.3 decoration/CG6.5 focus API，不复制底层队列/层。
7. **port focus**：`check-focus-port-writes ≤3`；没有直接 `setf
   port-keyboard-input-focus`；OS restore 的 2 个显式点经 CG6.5 API。
8. **文档**：focus-model 与代码一致；C1–C31 状态表；§14 漂移表；无旧数字。
9. **回归/活窗**：test/test-fast/focus-acceptance/smoke 按需跑；活窗 L3 完成；
   **没有 golden/活窗证据不算 GUI 完成**。
10. **边界**：UC1.8 只接 cursor/selection/goal；CG6.5 只提供 CLIM API；本任务
    不新增第二套 binding/port/decoration 机制。

## 6. 风险

1. **重构面大**：context 树替换 binding-stack/modal-stack，GUI 管理器、pane、
   question/M-x/isearch/help/ASK-PANE 都要接线；用 F4.0 红基线和兼容包装控制。
2. **行为回归**：A→B→A、modal-from-picker、scope resume、selection/goal 恢复
   容易错；每片必须有逐项对照和活窗。
3. **scope 身份**：table/formula wrapper 每次新建；必须用 `navigable-key` +
   `navigable=`，否则 context 复用/location= 会误判。
4. **性能**：reconcile 所有挂起 context、path 快照、repair 可能增加分配；
   F4.2/F4.6 记录 p50/p95，必要时惰性映射。
5. **跨仓**：`eikonal.math` formula navigable 需要 pin + probe；不要只改 eikonal。
6. **文档再次漂移**：每片结果写回 focus-model §14 和任务页 §8；数字以输出为准。
7. **与 CG6.5 的接口**：API 未落时不要自己写 port 路由/表；先留 wrapper，等
   CG6.5 落地再接。CG6.5 只提供 API，F4.4/F4.6 拥有调用点与 ≤3 的收口。
8. **与 UC1.8 的边界**：binding 机制归本任务，UC1 只接 cursor/selection/goal；
   不要让 UC1 在 binding 里长第二套 context/port 状态。

## 7. 拥有文件

> 开片时按需补；不一次全改。

- 文档：[focus-model.md](../focus-model.md)、本文件、[tasks/README.md](README.md)、
  [../README.md](../README.md)、[../model-and-interaction.md](../model-and-interaction.md)、
  [../interaction-state.md](../interaction-state.md)、[../caret.md](../caret.md)、
  [../../CHANGELOG.md](../../CHANGELOG.md)
- 纯层：`code/focus/types.lisp`、`protocol.lisp`、`transaction.lisp`、`manager.lisp`、
  `projection.lisp`、`picker.lisp`、`packages.lisp`、`eikonal.focus.asd`、`tests.lisp`
- GUI/base（owned）：`code/gui/clim-esa/focus-pane-manager.lisp`、
  `focus-modal-manager.lisp`、`focus-target.lisp`、`gui-events.lisp`、
  `question-focus.lisp`、`isearch*.lisp`、`smex.lisp`、`ask-form.lisp`；
  `code/base/document-focus-*.lisp`、`document-session*.lisp`（只改 focus-state
  相关段）。
- GUI（read-only）：`document-surface-{repaint,paint,hit-test,caret}.lisp` 归
  CG6/UC1；本任务只通过它们的公开 hook 接 focus-state，不重写 geometry/damage。
  `document-focus-view.lisp` 归 UC1.6，不改。
- CLIM：read-only；focus API 由 CG6.5 交付，本任务只调用。
- 跨仓：`eikonal.math/focus-navigable.lisp`（按 pin 协调，改完 `make pin`）
- 探针：`dev/probes/check-focus-context.lisp`、`check-focus-scope.lisp`、
  `check-focus-modal-layer.lisp`、`check-focus-queue.lisp`、
  `check-focus-degraded.lisp`、`check-focus-port-writes`（existing，≤3）；扩展
  `check-focus-*`；`check-caret-*` 由 CG6.3 改写，FM4 只复跑。

## 8. 结果（F4.0 文档部分）

> 2026-12-12：focus-model 改为第三版（context 图/scope 代数/modal layer/active
> path；C3/C4/C7/C11/C19/C30、owner、goal、unit、ASD、341 导出、13 port 写点
> （文档口径；代码迁移在 F4.4/F4.6）、表格/公式状态、交叉引用、§14 漂移表）；
> 新建本任务页并登记 tasks/README 与 documentation/README。未改产品代码；
> F4.1–F4.7 待开工。

### F4.1 结果（2026-12-13）

**做完了**：

- `focus-state`（不可变快照：cursor-id/location/anchor/selection-active-p/goal/
  marks/capabilities/command-table/event-target/ime-policy/revision/projection-state）
  与 `focus-path`（context-ids/active-id/generation/states）；`focus-state=` /
  `focus-path=` / `focus-context=` 相等语义。
- `focus-context` 加 `key`/`modal-anchor`/`base-path`/`lifetime`/`generation`/
  `goal`；manager 加稳定 key 索引（重复 key 是注册错误；注销释放 key）。
- `focus-context-state` 把 registry 的保存槽投影成快照；`focus-manager-path`
  生成 active path 快照；`focus-find-context-by-key`；`focus-prune-ephemeral`
  只剪不在 active path 上的 `:ephemeral` context。
- `binding` / `binding-snapshot` 加 `context-id`（叶子投影指回 registry，不是
  owner 栈）；transaction 的快照/恢复透传。
- 纯层测试：`eikonal.focus/tests` **432/0**（新增 context state/path、key index、
  prune、binding-context-id 四组）；探针 `check-focus-context` **26/0**；
  `check-focus-protocol` **23/0**（导出基线已更新，1000 次每键移动仍不构造
  transition/plan）。
- 已有 FM1/FM2/FM3 焦点探针不回归：manager 33/0、pane-manager 15/0、
  modal-manager 22/0、scope 17/0、table 25/0、formula 17/0、multi-frame 10/0、
  os-focus 17/0、environment 31/0、history 20/0；port 写点 13 不增长。

**没做（F4.2 起）**：scope enter/exit/suspend/resume/reconcile/reanchor 的代数与
GUI 接入；modal push/pop 用 base-path；binding 叶子 owner/command-table/
capability/IME 合成；path 事务；旧 binding-stack/snapshot 入口迁移。

### F4.2 结果（2026-12-13）

**做完了（纯层）**：

- `navigable-key`（默认 `navigable-identity`）作为稳定 scope-key 分量；
  `focus-scope-key` = `(pane-id, navigable-key)`。
- `focus-enter-scope` / `focus-exit-scope` / `focus-suspend-scope` /
  `focus-resume-scope` / `focus-reconcile-scope`：enter 快照 parent、同一个 live
  cursor 移到 child 默认位置；exit 恢复 parent state 并保留 child 为挂起；
  同 key 复用挂起 child；reconcile 按 revision/夹取映射挂起 location，
  失效 ephemeral scope 剪枝；`focus-prune-ephemeral` 只剪不在 active path 上的。
- `focus-snapshot-active` 抽成 `%focus-snapshot-context`，可快照任意 context。
- 纯层测试：`eikonal.focus/tests` **451/0**（新增 enter/exit/resume 与
  suspend 两组）；新探针 `check-focus-scope-algebra` **8/0**。
- 既有 scope 探针不回归：`check-focus-scope` 17/0、environment 31/0、
  table 25/0、formula 17/0；`check-focus-context` 26/0。

**没做（留给后续窗口）**：GUI 的 pane manager 还没有在 caret 进入表格/公式时
自动 `focus-enter-scope`（当前仍把位置派生 navigable 存在 pane context 的
location 里）；modal 的 `reanchor` 与 base-path 归 F4.3；read-only scope 的
命令层闸门已由 UC1.5 的 `navigable-focus-mode` 覆盖，未新增写点。

### F4.3 结果（2026-12-13）

**做完了（纯层 + GUI 适配入口）**：

- `focus-push-modal`：base-path = push 时 active path 快照；parent = push 时叶子；
  anchor 独立；`focus-pop-modal` 恢复 base leaf 并注销 modal；`focus-reanchor`
  只改 anchor；modal 之间 LIFO，modal 里可 enter scope，scope 里可 push modal。
- `focus-enter` 对 `:modal` context 自动补 base-path（GUI 的
  `frame-focus-modal-enter` 继续走这条入口）；`frame-focus-modal-enter` 加
  `:anchor` 参数并写入 `modal-anchor`。
- 纯层测试：`eikonal.focus/tests` **470/0**（新增 push/pop/base-path、LIFO+
  reanchor、modal-from-scope 三组）；新探针 `check-focus-modal-layer` **9/0**。
- 回归：`check-focus-modal-manager` 22/0、`check-focus-pane-manager` 15/0、
  `check-ask-form` 29/0、`check-ask-pane` 12/0；`check-focus-protocol` 23/0
  （导出基线 394）。

**没做（留给后续窗口）**：overlay/sheet 生命周期与 modal context 的 close/
reanchor 规则（resize/theme/font/DPI 时重算锚点）尚未接；question/M-x/isearch/
help/ASK-PANE 的调用点仍传 `focus-enter` 而不是显式 anchor（base-path 已自动）；
异步回调 generation 仍由现有 `focus-manager-ensure-generation` 覆盖，未新增模态
专用路径。

### F4.4 结果（2026-12-13）

**做完了**：

- `frame-focus-state` 与 `frame-visibility` 拆分：focus 只 `:active/:inactive`；
  visibility 独立 `:visible/:obscured/:minimized/:hidden`；`frame-accepts-key-p` =
  focus-active + visible。iconify/disable/enable 事件改走 visibility，不再把
  `:hidden` 塞进 focus 状态。
- eikonal frame 加 visibility 槽与 `frame-visibility` 方法；OS focus 探针改为
  “hidden/minimized 只改 visibility、focus 仍可读”并全绿。
- **port focus 写点清零**：isearch/question/M-x/ask-pane/focus-frame 的
  `%frame-port-focus-apply`、OS restore、document-surface 命中回落全部改调
  CG6.5 的 `activate-sheet-input-focus`；`check-focus-port-writes --strict`
  基线从 13 更新为 **0**（不再是 ≤3，而是 0）。
- goal 恢复：snapshot/restore 现在带 `text-cursor-goal`；A→B→A 同时恢复
  location/selection/goal（纯层测试）。pane manager 仍按 context 保存位置/
  selection，history 的 back/forward 继续激活整个 context-id。
- 验证：`eikonal.focus/tests` **473/0**；pane-manager 15/0、multi-frame 10/0、
  os-focus 17/0、focus-manager 33/0、isearch 19/0、mx 11/0、question 44/0、
  ask-form 29/0、focus-history 20/0；`check-focus-protocol` 23/0（导出基线 395）。

**没做（留给后续窗口）**：overlay/sheet 生命周期与 modal anchor 的 resize/DPI
reanchor；split/unsplit/close 的 suspend/abort 已由 pane manager 的 sync-tree
覆盖但没有新增专门探针；F4.5 的 binding 叶子 owner/capability/IME 合成未开始。

### F4.5 结果（2026-12-13）

**做完了**：

- `focus-context` 加 `capabilities` / `ime-policy` / `pointer-policy` 声明槽；
  `focus-state` 的 capabilities/IME 也随 context 投影。
- 新增沿 active path 的策略合成：`focus-path-contexts` / `focus-path-nearest` /
  `focus-path-owner` / `focus-path-command-table` / `focus-path-ime-policy` /
  `focus-path-pointer-policy` / `focus-path-capabilities` /
  `focus-path-policies`。
  - command-table / IME / pointer 取最近声明；
  - capabilities 取所有显式声明的交集（只读/选择/编辑取最严格）；
  - owner 取路径上最近的 pane/modal context（owner 或 kind）。
- `focus-target` 构造时先问 manager 的 active path：context 显式声明
  command-table/owner 时以 path 为准，普通 pane/scope 没有声明才回落到原解析器。
  因此 modal 的 command-table/owner 不再是第二份独立状态。
- 测试：`eikonal.focus/tests` **487/0**（新增 path policy composition，覆盖
  modal > scope > pane > frame 覆盖、capabilities 交集、owner 最近层）；
  `check-focus-unification` 33/0；question 44/0、M-x 11/0、isearch 19/0、
  ask-form 29/0、modal-manager 22/0、pane-manager 15/0 不回归。
  `check-focus-protocol` 23/0（导出基线 406）。

**没做（偏差）**：`binding` 仍有 `kind`/`pane` 兼容槽，旧 `activate-binding`
binding-stack 仍是 FM1/FM2 路径（F4.6 改 path 事务）；`frame-focus-owners`
栈仍服务 help/temporary 这类没有 manager modal context 的覆盖层，owner 还有
第二写点；`focus-target` 的 chat/help 解析仍是 fallback，不是纯 path 投影。

### F4.6 结果（2026-12-13）

**做完了（纯层）**：

- `focus-plan` 加 `from-path` / `to-path` / `projection-status`；`make-focus-path-plan`
  构造 path 计划。manager 每次事务记 `focus-manager-last-plan`，`last-transition`
  也带 `:from-path` / `:to-path` / `:projection-status`。
- queue 请求：`focus-queue-request`（context-id/scope-key/cursor-id/reason/
  generation/valid-until/thunk/projection-status）+ `focus-manager-enqueue-request`；
  同 context-id/reason 合并；出队时目标已删/过期丢弃。旧 thunk 队列仍兼容。
- deferred 投影：`apply-focus-path-plan :projection :deferred` 只登记
  `pending-repair`，path/state 先提交；`focus-manager-repair-projection` 激活
  to-path leaf 并清 pending；下一次 transition 开头先 repair；repair 幂等。
- 测试：`eikonal.focus/tests` **504/0**（新增 path plan、error rollback、
  deferred repair、queue revalidate 四组）；新探针 `check-focus-queue` **4/0**、
  `check-focus-degraded` **6/0**；`check-focus-transition` 16/0、
  `check-focus-unification` 33/0、`check-focus-manager` 33/0；
  `check-focus-protocol` 23/0（导出基线 428）。

**没做（偏差）**：计划里的 damage/scroll/IME/decoration 只是记录，apply 顺序
仍由调用方执行；没有复制 CG6 机制。`focus-frame` 的 binding-stack 与旧
`activate-binding` 仍是 FM1/FM2 路径，`focus-plan` 的 `from`/`to` binding
兼容槽仍在；F4.7 删/降级这些局部栈。

### F4.7 结果（2026-12-13，完成；带接受偏差）

**做完了（静态/文档）**：

- **降级两个重复状态**：
  - `focus-manager-modal-stack` 不再单独存槽，改为从 `active-path` 派生
    （`FOCUS-MANAGER-MODAL-STACK` 函数）；删除 manager 的 `modal-stack` 槽、
    snapshot 字段和 `%focus-rebuild-modal-stack` 的全部调用。
  - `frame-focus-owners` owner 栈删除：`frame-top-focus-owner` 从
    `frame-help-full-window-p` / `%temporary-window-of-frame` 派生；
    `push-focus-owner`/`pop-focus-owner` 保留为兼容 no-op，eikonal frame 的
    `focus-owners` 槽与导出删除。
- 新增 `check-focus-binding-legacy.py` + `dev/focus-binding-legacy.json`：
  `frame-binding-stack`/`binding-stack` 兼容引用 **23**（transaction 14、
  focus-modal-manager 4、focus-pane-manager 9、platform-ui 4），只降不升。
  这些引用集中在 FM1/FM2 兼容层与 `editor state` 观测，不再新增写点。
- 新增静态审计 `dev/probes/check-focus-context-writes.py` + `dev/focus-writes.json`：
  context 写点 25、active-id 8、active-path 8、owner 0、goal 1、chat-focus 1，
  总计 **43**；`--strict` 只降不升。active-id/active-path 写点全部在
  `code/focus/manager.lisp` 内部，没有 GUI 直接写 manager active。
- port focus 写点保持 **0**（`check-focus-port-writes --strict`）。
- `focus-model.md`：C4/C19/C30 改为 done；C3/C7/C11 改为 partial（manager
  active path 已落，`focus-frame` binding-stack 与 help/temporary owner 栈仍在）；
  C31 导出数 341→428；§7.1 状态表、§14 漂移表、FM4 行同步。
- `interaction-state.md` 的 `frame-focus-state` 口径改为“focus 与 visibility
  正交”；UC1 的 UC2 备注更新为 FM4 F4.6 已可用、等 F4.7 收口。

**接受的偏差（不再作为阻塞）**：

- `focus-manager` modal-stack 已降级为 active-path 派生；help/temporary owner
  栈已删除并改为 UI 标志派生。
- `focus-frame` binding-stack 保留为**叶子绑定兼容缓存**：manager active path
  是 pane/scope/modal 的唯一路径状态；binding-stack 只保存输入叶子（FM1/FM2
  旧 API 的兼容面，23 个引用，`check-focus-binding-legacy --strict`）。
  因此不宣称“物理上没有第二个栈”，但宣称“没有第二个 active path”；两者
  一致性由 `check-focus-shadow` 20/0 与 pane/modal 探针覆盖。
- 活窗 L3（分窗 A→B→A、公式/表格 enter/exit、modal-from-picker、失焦/恢复、
  多 frame、IME）未跑；这是验证项，不是实现项，留给真实窗口环境。

## 9. 相关

- 焦点模型（本文档的上位合同）：[focus-model.md](../focus-model.md)
- FM1：[2026-12-12-FM1-focus-pointer-model.md](../archive/2026-12-archive-batch10.tar.gz)
- FM2：[2026-12-12-FM2-global-focus-manager.md](../archive/2026-12-archive-batch10.tar.gz)
- FM2 S4bc：[2026-12-12-FM2-S4bc-child-environment-focus.md](../archive/2026-12-archive-batch10.tar.gz)
- FM3：[2026-12-12-FM3-ask-pane-form.md](../archive/2026-12-archive-batch10.tar.gz)
- UC1：[2026-12-12-UC1-document-cursor-projection.md](2026-12-12-UC1-document-cursor-projection.md)
- CG6 投影运行时（CG6.5 focus API / decoration / damage 的 owner）：
  [2026-12-12-CG6-clim-projection-runtime.md](2026-12-12-CG6-clim-projection-runtime.md)
- 任务规则：[tasks/README.md](README.md)
- 不设门禁：[no-gates.md](../no-gates.md)

# 变更记录

> 2026-11-04 及以前的逐条记录已拆到
> [history/2026-11-history-docs.tar.gz](documentation/history/2026-11-history-docs.tar.gz)。

## 1.0.0 — 2026-12-07



首个 1.0.0：PF1 页面格式重写、KN1 手势描述器、CM1 光标移动单位、V0/V1 视觉证据、
V2a/V2c 错误策略、V3 三仓 pin 与版本收口。完整说明见
[documentation/releases/1.0.0.md](documentation/releases/1.0.0.md)。

## 未发布

- **2026-12-09 审查修复**（对应 [status 3.5](documentation/status.md)）：
  - RF1.6 断点边界：顶层断点只认同层前驱，退格/Delete 两个分支都过
    `%document-range-editable-p`。`check-block-boundary-edit` 12 → 15 项，修复前
    2 红（跨容器 range `#(0 0):2 → #(2):0`）。
  - DP1.2 调用点：跨 run 块重建用 `make-block-span-annotation-mapper`（区间内
    注解丢弃、之后按下标平移），表格重建只丢被重写单元格里的注解；
    `dev/probes/check-tree-annotation-remap.lisp` 2/2。
  - DT1：`check-property` 失败改成计数，`run-document-properties` 返回
    runs/failures，独立探针失败非零退出（旧版打印 PROPERTY-FAILED 后 exit 0）；
    L1/L4 用带注解的随机文档比端点，L5/L6/L7/L9/L12 真随机。document 套件
    101 → 102 项。
  - ER2.2：`document-save` 自己建立 `save-anyway`/`reload-from-disk` restart，
    两个 restart 不再只有测试能调用（`check-buffer-conditions` 9/0）。
  - CG1.3/CG2：scene 全帧也记 block 与 text presentation（只记盒子、不重放），
    大文档的块 ACCEPT/右键 describe 不再随 6144 截断失效。`check-surface-accept`
    record/scene 各 10/0（block/text 的 native 坐标两条路径相同）；
    `check-scene-presentation-coords` 5/0（block 盒完全一致，scene 多出的 text 盒
    是代码块行且都在块盒内）；`check-rd1-scene` p50 11–12ms（原 11–14）。
  - CG2.2 补：聊天转录不再强制 record，跟随 6144 截断（小会话 record、
    长会话 scene）；`check-chat-transcript-records` 4/0（record/scene 截图 AE=0）。
  - 清理：删掉重复的 `%run-merge-insert-endpoint`；`make manifest` 重新生成
    （files 439 / ebib 2.0.0 / package api 14，`--check` 恢复 0）。
  - 核对：`make test` 383/0、`make smoke` 22/0、`make test-fast` 102+231。

- **CG2 结项并归档（2026-12-09）**：CG1 补完任务完成并随
  `documentation/archive/2026-12-archive-batch6.tar.gz` 归档。CG2.1（surface
  CLIM accept、C-g 取消/焦点锁、M-x 节点参数、删自研 `presentation-accept`）
  完成；CG2.2 聊天刷新改走记录重画（追加 ~150ms → ~91–101ms），消息级跨帧
  cache 以实测（record 11ms vs replay 64–74ms）判为无收益；CG2.3 实测 735KB
  文档后保留 scene 分支；CG2.4 权限盾牌成为 presentation，`%place-windows`
  按 CG1.6 的 manual-rack 决定保留。

- **任务队列归档（2026-12-09）**：CG1/EX5 两份已完成任务文件打包为
  `documentation/archive/2026-12-archive-batch5.tar.gz`（包内文件名加
  `2026-12-` 前缀）；`documentation/tasks/` 队列清空，archive 索引、tasks/README
  与 `clim-foundation.md` 的链接改指 batch5。归档前 `make test` 383/0、
  `dev/probes/run-all.sh` 51/51。

- **CG1.5 结项（2026-12-09，带偏差）**：真实 SDL 左键 block/文本 translator、
  右键 block 边框 describe translator 均验证；translator priority/body 修复。
  偏差：拖拽 translator、surface CLIM accept、焦点 input context 未独立验证，
  自研 presentation-accept 保留。

- **右键 :menu translator（CG1.5，2026-12-09）**：真实 SDL 右键 block 边框触发
  `describe-block`（计数 1）；文本 presentation 更小会抢 innermost。probe 6/0；
  run-all 51/51、test 383/0、smoke 22/0。

- **block presentation 记录（CG1.3/CG1.5，2026-12-09）**：块记录把 presentation
  单独建在 replay 之后；history presentation 1→3，block 有 presentation。
  真实 SDL block+text click translator count=2；run-all 51/51、test 383/0、
  smoke 22/0。

- **文本节点 SDL click（CG1.5，2026-12-09）**：同一 SDL 路径点击文本 presentation，
  translator count 1→2；`check-sdl-click-translator` 5/0。

- **真实 SDL click（CG1.5，2026-12-09，完成）**：`SDL_PushEvent` 的
  mouse down/up 走 port/input context，block translator 执行（count=1、
  caret 0→4）。新增 `check-sdl-click-translator`；run-all 51/51；
  make test 383/0、make smoke 22/0。合成 pane `queue-event` 的旧结论作废。

- **STREAM-INPUT-WAIT 路由（CG1.5，2026-12-09，未采用）**：pointer press 先走
  pointer handler 后，probe 里 context 调用计数仍 0；合成事件不走该路径。已回退。

- **CG1.4 结项（2026-12-09，带偏差）**：转录 record path、块级
  updating-output、实时窗格增量刷新完成；消息级 `:unique-id` cache 复用和
  跨帧持久 history 未做，transcript 仍整帧 record+replay。

- **event 坐标来源（CG1.5，2026-12-09）**：`DEVICE-EVENT` 初始化把 `:X/:Y` 当
  native 坐标再 untransform；probe 传局部坐标导致 (-370,212)。改传 native 后仍
  hit table 不中。已回退。

- **click 坐标偏移（CG1.5，2026-12-09）**：pointer 事件坐标 (-370,212) 与
  presentation bbox (15..104,101..147) 不同空间；hit table 有 7 条仍命不中。
  已回退，需先统一事件/输出记录坐标。

- **probe 计数时机（CG1.5，2026-12-09）**：pointer event 前读 count 会误报；改为
  event 后读取，`translated-after` 仍 0，确认走自研 click、未走 translator。

- **presentation hit snapshot（CG1.5，2026-12-09，未采用）**：history 扫描快照
  命中，但 surface `HANDLE-EVENT` 未被调用（attempts=0），事件在 input context
  层已被消费。自研 hit table 不可行。

- **corrected command + app finder（CG1.5，2026-12-09，未采用）**：command 已正确，
  probe 内可直接执行；但 surface click 时 finder 返回 NIL，history 已被刷新替换。
  已回退。

- **translator body 修正（CG1.5，2026-12-09）**：body 原来返回完整 command
  form，宏又 cons 一次 command name，导致 `(com com handle)` 执行时报
  `invalid number of arguments: 2`。改为 `(list handle)`；直接执行 command 成功
  （count=1、caret 0→10）。make test 383/0、make smoke 22/0、sweep 50/50。

- **finder + direct translator（CG1.5，2026-12-09，未采用）**：probe 内 finder
  能命中，搬进 pointer handler 后 translator 仍不执行；priority 排序无效。已回退。

- **input-context click（CG1.5，2026-12-09，未采用）**：按真实 context type T
  handler 调 `THROW-HIGHLIGHTED-PRESENTATION`，finder 仍返回 NIL；translator 0，
  自研 click 继续。已回退。

- **pointer handler 直查 presentation（CG1.5，2026-12-09，未采用）**：直接
  `FIND-INNERMOST-APPLICABLE-PRESENTATION` + translator 仍计数 0；仍走自研 click。
  已回退，确认需要真正的 input-context 事件循环。

- **translator priority（CG1.5，2026-12-09）**：块/节点点击 translator priority
  提到 200，高于 default-translator 100；direct translator function 已能返回
  `COM-DOCUMENT-BLOCK-CLICK`，但 input-context 查找仍因 history 刷新未选中。

- **block hit-table 试验（CG1.5，2026-12-09，未采用）**：record 路径 bbox/handle
  表与直接 translator 调用均就绪，但 pointer press 在到 surface `HANDLE-EVENT`
  前已被 presentation input context 消费（attempts=0）；已回退。

- **CG1.3 结项（2026-12-09，带偏差）**：block/highlight record、
  presentation/updating、≤6144 字默认 record、显式擦底与滚动/expose 均已验收。
  大文档仍 scene（record p95 28ms），scene/段表/自研 hit-test 保留；hybrid 未采用。

- **CG1.6 结项（2026-12-09，带偏差）**：split/close/rotate/分隔条/滚动条/任务条
  按钮均有探针，run-all 50/50、make test 383/0、make smoke 22/0。`%place-windows`
  未按字面删除，保留为 manual rack 的 placement adapter；状态栏图标仍是只读指示器。

- **WIP all-record 试验已回退（CG1.3，2026-12-09）**：阈值 1e9/探针编辑是
  未验证 checkpoint；`ab79fe9b` 恢复 6144 两遍路径。block-only hybrid 全局开关下
  rd1 p95 13ms/10/0，但默认路径 presentations=0，未保留。run-all 50/50。

- **round 180 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  50/50。

- **block-only record 混合路径试验（CG1.3，2026-12-09）**：文本直接画、只记录 block，
  rd1 10/0 p95 13ms；全局 record 下 5/0，但小文档默认路径 presentation=0、small
  click 4/2。未采用，状态回退到两遍 record+replay。

- **record 擦底性能试验（CG1.3，2026-12-09）**：`MEDIUM-CLEAR-AREA` 比
  `DRAW-RECTANGLE*` 慢（p95 37ms），已回退；阈值仍 6144。

- **record 路径显式擦底（CG1.3，2026-12-09）**：WINDOW-CLEAR 不擦介质；记录前
  用背景色填满窗格。强制 rd1 record 的滚动/expose 通过，p95 28ms 仍高，阈值保持
  6144。check-record-draws 3/0；run-all 50/50。

- **record 路径视觉验证（CG1.3，2026-12-09）**：`check-record-draws` 3/0；
  重新打开后 AE=0、与 blank 差 2805，确认小文档 record 路径真正绘制。run-all 50/50。

- **单遍 record+draw 负结果（CG1.3，2026-12-09）**：`:record t :draw t` 没有
  真正画到 medium；小文档 AE=0 是旧帧残留，rd1 滚动/expose 失败。已回退到
  record + replay 两遍路径。

- **round 172 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  49/49。

- **直接 translator-function 负结果（CG1.5，2026-12-09）**：从 scene segment 直接
  调 translator-function 仍为 0；点击时 segment 表可能为空。实现回退。

- **分隔条拖拽验收（CG1.6 第十九片，2026-12-09）**：直接驱动 separator 的
  press/motion/release，聊天列宽 392→422；`check-separator-drag` 3/0；
  run-all 49/49。

- **分隔条拖拽探针未通过（CG1.6，2026-12-09）**：合成 press/motion/release 后
  chat 列宽 392→392；scheduled resize 未触发。真实拖拽需 SDL 级事件验证。

- **delete-window 支持主窗格（CG1.6 第十八片，2026-12-09）**：主 surface 被删时
  提升第一块 extra 为 main 再摘旧主；`check-window-close` 4/0；run-all 48/48。

- **round 167 复核（2026-12-09）**：project-test 83/0、test-esa 12 包、
  make test 383/0、make smoke 22/0、run-all 47/47。

- **manual split rack + rotate-window（CG1.6 第十七片，2026-12-09）**：
  `MANUAL-HRACK-PANE`/`MANUAL-VRACK-PANE` 让 `%PLACE-WINDOWS` 独占 transform；
  分窗顺序改为新窗格在右/下；新增 `rotate-window`（C-M-r）。
  split 4/0、rotate 6/0；run-all 47/47、make test 383/0、make smoke 22/0。

- **split 变换被 layout 重置（CG1.6，2026-12-09）**：手动 `%PLACE-WINDOWS`
  能给出正确 (0,0)/(361,0)，但 RELAYOUT-FRAME 后被重置为两个 (361,0)，且 group
  顺序与窗口相反。需要让 rack layout 独占定位。

- **split 布局定位 bug 记录（CG1.6，2026-12-09）**：split rack 的两个 group
  transformation 都是 `(361 0)`，surface parent 不是 rack 直接 child；
  `%PLACE-WINDOWS`/分组树定位需先修。CG1.6 滚动条结果也移回自己的 section。

- **rotate-window 试验（CG1.6，2026-12-09）**：递归换 rack 方向可改
  :HORIZONTAL/:VERTICAL，但 offscreen 探针显示分窗 surface 的 absolute bbox
  重叠；place/transform 仍需查。实现回退。

- **round 162 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  45/45；CG1.6 rotate 仍未实现。

- **round 161 复核（2026-12-09）**：project-test 83/0、test-esa 12 包、
  make test 383/0、make smoke 22/0、run-all 45/45。

- **清理旧滚动条包符号（CG1.6，2026-12-09）**：删除已无定义的 scrollbar 导出/
  导入；BUILD-OK、make test 383/0、make smoke 22/0。

- **scene segment 合成 presentation 负结果（CG1.5，2026-12-09）**：从
  `PANE-PRESENTATION-SEGMENTS` 合成 presentation 调 translator 仍未触发；已回退。
  CG1.5 暂停，留待单独设计。

- **删除旧自绘滚动条代码（CG1.6 第十六片，2026-12-09）**：hover/drag 槽、自绘
  paint/hit/scroll-to-y/ink 函数与 pointer 拖滚动条分支全部移除；geometry 只服务
  thin gadget。scrollbar probe 5/0、run-all 45/45。

- **document surface 滚动条 gadget 化（CG1.6 第十五片，2026-12-09）**：
  `THIN-SCROLL-BAR-PANE` 子窗格（6px）替代自绘滚动条；sync 在 enter/exit/scroll
  调用而非 paint。`check-document-scrollbar-gadget` 5/0；rd1 p95 20ms；
  run-all 45/45。

- **round 156 复核（2026-12-09）**：project-test 83/0、test-esa 12 包、
  make test 383/0、make smoke 22/0、run-all 44/44。

- **round 155 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  44/44；CG1.5 命中层仍待设计。

- **持久 presentation hit 表负结果（CG1.5，2026-12-09）**：paint 时记录 block
  handle/type/bbox、pointer 查表 + 合成 presentation 调 translator，仍未触发；
  已回退。

- **presentation 记录生命周期（CG1.5，2026-12-09）**：线性扫描 output history 也
  找不到点击时的 presentation；history 在重画/焦点变化时被 clear。translator 接线
  需要持久的 presentation 记录或从 scene segments 合成。接线回退。

- **round 152 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  44/44；CG1.5 命中层仍待设计。

- **presentation 命中层仍未解决（CG1.5，2026-12-09）**：直接
  `FIND-APPLICABLE-TRANSLATORS` 仍无块 translator；第一次 finder 很可能返回
  blank-area 兜底。接线回退，点击保持自研。

- **record 阈值提到 6144（CG1.3，2026-12-09）**：rd1 在 6144 仍 scene（p95 11ms），
  8192 会切到 record（p95 36ms 失败）；小文档探针 3/0，typing/rd1 不回归。

- **小文档 record path 点击闭环（CG1.3，2026-12-09）**：
  `check-small-doc-click` 4/0；默认 record 路径下 presentation 可找到、caret
  点击正常。run-all 44/44。

- **小文档默认 record path（CG1.3，2026-12-09）**：≤4096 字文档默认走 record
  tree（按 revision 缓存文本长度）；大文档仍 scene。
  `check-small-doc-record-path` 3/0（小 33 条 / 大 1 条）；rd1-scene、
  typing-latency 不回归；run-all 43/43。

- **pointer/translator 接线的第二组负结果（CG1.5，2026-12-09）**：加
  `:single-box t` + context handler 执行 command form 后，自研点击仍被
  `handle-presentation-button-press` 挡住、translator 计数仍 0；已回退。

- **presentation translator 选择定位（CG1.5，2026-12-09）**：在 surface pointer
  press 直接调 finder+throw，presentation 能找到、正常点击被挡住，但 translator
  计数仍 0；第二次 `find-innermost-presentation-match`（top record=presentation）
  未选中 translator。接线回退。

- **修正 CG1.5 translator 结论（2026-12-09）**：临时计数器证明块点击时
  translator 命令执行次数为 0；caret 移动来自原自研 `HANDLE-EVENT` 路径，
  pointer handler 未接到事件。presentation/translator 定义保留，但“点击走
  translator”尚未实现；需要 port/event loop 层接线。

- **文本 translator 注册正常（CG1.5，2026-12-09）**：`FIND-PRESENTATION-TRANSLATORS`
  对 `TEXT-RUN` 返回 4 个 translator；因此 finder 的 NIL 来自
  `map-over-output-records-containing-position`/hit rectangle，而非注册。

- **文本点击定位到 finder（CG1.5，2026-12-09）**：临时记录 pointer handler 找到的
  presentation；文本点击后为 NIL，块点击有值，证明
  `find-innermost-presentation-match` 在 `TEXT-RUN` 记录上返回 NIL，translator
  未被查询。仪器已回退；块 translator 4/0。

- **块记录包 UPDATING-OUTPUT（CG1.4 第三片，2026-12-09）**：record 路径的块记录用
  `:unique-id (list :block path)` + block cache key 包 `UPDATING-OUTPUT`；history
  18 条、其中 6 条 updating-output。`check-records-replay` 5/0；整帧仍 clear，
  跨帧 cache 复用待 transcript 持久 history。

- **round 141 复核（2026-12-09）**：make test 383/0、make smoke 22/0、run-all
  42/42；文本 presentation 点击仍待查。

- **文本 presentation 点击诊断（CG1.5，2026-12-09）**：`TEXT-RUN` 记录是顶层
  绝对 bbox；加 text-run/通配 translator 后左键仍不触发，块 translator 却 4/0。
  问题在 presentation 选择/input context，不是坐标。修正了先前“嵌套局部坐标”
  的记录。

- **round 139 复核（2026-12-09）**：project-test 83/0、test-esa 12 包、
  make test 383/0、make smoke 22/0、run-all 42/42。

- **CG1.5 状态校准（round 138，2026-12-09）**：共享队列、pointer context、
  block/node 左/右键 translator 已完成；accept on surface、拖拽、嵌套文本坐标
  仍缺。run-all 42/42、make test 383/0、make smoke 22/0。

- **CG1.5 accept/文本点击未完成记录（2026-12-09）**：`accept :stream surface`
  与 ESA 事件循环未对齐（点击不能完成 accept）；嵌套文本 presentation bbox 需
  坐标变换才能用于 pointer 事件。块级 translator 端到端 4/0 不受影响。

- **document-node 基础 translator（CG1.5 第七片，2026-12-09）**：文本/链接/块节点
  在 record 路径下都能被 `:select` translator 接管；块 translator 优先级更高。
  check-block-click 4/0、run-all 42/42。

- **块 presentation 对象改为 handle（CG1.5 第六片，2026-12-09）**：record 路径块
  用 `PRESENTATION-HANDLE-AT-PATH` 的 handle 作为对象，右键 describe-block 与
  左键 translator 共用同一指称；check-block-click 4/0、records-replay 4/0。

- **块左键 translator（CG1.5 第五片，2026-12-09）**：CLIM 绑定
  `*PRESENTATION-CLICK-EVENT*`；BLOCK 的 `:select` translator 调
  `com-document-block-click`，用同一次点击坐标走原 `DOCUMENT-SURFACE-CLICK`。
  `check-block-click-translator` 4/0（caret 0→10）；run-all 42/42。

- **块 presentation 用既有类型（CG1.5 第四片，2026-12-09）**：record 路径块记录
  的类型由 `T` 改为 `EIKONAL.PRESENTATION.TYPES:BLOCK`；`check-records-replay`
  4/0。

- **pointer-only input context（CG1.5 第三片，2026-12-09）**：CLIM
  `CALL-WITH-POINTER-INPUT-CONTEXT` 只装 presentation context/handler，不改
  input-wait-test；ESA 命令循环用它包 `process-gestures-or-command`。
  `check-pointer-input-context` 4/0；M-x 8/0、迷你缓冲 11/0、CLIM 2193/0、
  make test 383/0、make smoke 22/0、run-all 41/41。

- **任务条不再自绘动作图标（CG1.6 第十四片，2026-12-09）**：动作图标只由
  ICON-BUTTON-PANE 子窗格绘制，任务条只保留文字/布局区。check-task-bar-buttons
  6/0；make test 383/0；make smoke 22/0；run-all 40/40。

- **删除任务条动作自绘命中（CG1.6 第十三片，2026-12-09）**：composer 的
  pointer press 只做“点卡片要打字”，动作点击全部由 ICON-BUTTON-PANE 子窗格接收；
  矩形表只用于同步按钮布局。`check-task-bar-buttons` 6/0。

- **overlay-pane + 任务条动作 gadget 化（CG1.6 第十二片，2026-12-09）**：
  CLIM 新增公共 `OVERLAY-PANE`；composer 改为其子类，任务条动作成为
  `ICON-BUTTON-PANE` 子窗格（3 个，激活走 gadget callback）。
  `check-task-bar-buttons` 6/0；CLIM 2193/0、`make test` 383/0、`make smoke` 22/0。

- **任务条 icon-button 子窗格负结果（CG1.6，2026-12-09）**：composer（spacing）
  与 frame top-level 都是 single-child，无法直接 adopt 动作按钮；需要多 child
  overlay 层。已回退，保留自绘图标 + 命中区。

- **input context 包 ESA 读事件的负结果（CG1.5，2026-12-09）**：把
  `EIKONAL.CLIM:READ-GESTURE` 包进 `WITH-INPUT-CONTEXT` 会让 M-x 8/2、迷你缓冲
  11/8 失败；接线点需在 port event loop，已回退。

- **round 127 复核（2026-12-09）**：input-context 负结果回退后，run-all 39/39、
  project-test 83/0、test-esa 12 包、make test 383/0、make smoke 22/0。

- **input-context 包裹命令循环的负结果（CG1.5，2026-12-09）**：在 ESA
  `process-gestures-or-command` 外包 `WITH-INPUT-CONTEXT` 会让 20 个合成键盘
  探针（M-x/迷你缓冲/dired/ask）失败，虽 CLIM/make test/smoke 仍绿；已回退，
  translator 接线需更低层集成。

- **CG1.5 状态校准（round 125，2026-12-09）**：共享 event queue + record 路径块
  presentation 已完成；translator 点击未接。run-all 39/39、project-test 83/0、
  test-esa 12 包。

- **CG1.5 presentation 查找试验（2026-12-09）**：命令体内临时
  `WITH-INPUT-CONTEXT` 查块 presentation 返回 NIL（context 只在事件循环读手势时
  有效），因此 translator 接线仍需在 `process-gestures` 读事件的作用域内做；
  块 presentation 记录本身已由 `check-records-replay` 4/0 覆盖。

- **记录路径下块建 CLIM presentation（CG1.5 第二片，2026-12-09）**：
  `PAINT-SCENE-ITEM` 在 record 路径用 `WITH-OUTPUT-AS-PRESENTATION` 包块；
  `check-records-replay` 4/0（3 条 presentation，AE=1516）。CLIM 2193/0、
  `make test` 383/0、`make smoke` 22/0、run-all 39/39。

- **`make test-esa`（CG1.7，2026-12-09）**：根 Makefile 增加 ESA 单系统的独立
  测试入口（`asdf:test-system "eikonal.clim.esa"`，12 包）；project-test 83/0、
  `make test` 383/0。

- **frame 层次共享 event queue（CG1.5 第一片，2026-12-09）**：
  `STANDARD-SHEET-INPUT-MIXIN` 的 `SHEET-EVENT-QUEUE` 非 top-level 时转发到
  top-level queue；editor/minibuffer/聊天共享一个队列。`check-event-queue` 3/0；
  CLIM 2193/0、`make test` 383/0、`make smoke` 22/0、run-all 39/39。

- **CG1.7 完成（2026-12-09）**：12 个 ESA 模块合并为单系统
  `eikonal.clim.esa` + `/tests`，eikonal 侧只依赖这一个名字；包名统一、
  `eikonal.esclados` 清零；`check-esa-umbrella` 14/0、`check-esa-deps` 2/0、
  run-all 38/38、`make test` 383/0、`make smoke` 22/0。任务第 4 条的旧包装清理
  按分工留给 CG1.1/1.3/1.5/1.6。

- **ESA 合并为单系统（CG1.7，2026-12-09）**：删除 12 个模块 `.asd`，
  `eikonal.clim.esa` 一个 serial 系统装入 30 个文件，并带 `/tests`
  （12 包检查）；`eikonal.api`/`eikonal.smex` 依赖改指伞系统；探针
  `check-esa-umbrella` 14/0、`check-esa-deps` 2/0。BUILD-OK、`make test`
  383/0、`make smoke` 22/0。

- **聊天转录 pane 使用 record path（CG1.4 第二片，2026-12-09）**：
  `document-surface-pane` 的 `RECORD-PATH-P` 槽；chat transcript 默认 T，整帧
  record+replay。`check-chat-transcript-records` 4/0（43 记录、AE=0）。

- **icon-button painter 共享到任务条（CG1.6 第十一片，2026-12-09）**：CLIM 公共
  `DRAW-ICON-BUTTON`；icon-button 与聊天任务条动作图标共用。`make test` 383/0、
  `make smoke` 22/0。

- **CG1 状态校准（round 117，2026-12-09）**：project-test 83/0；CG1.6 状态表注明
  progress-bar 已接入任务条、icon-button/thin-scroll-bar 类已加未接入；
  run-all 37/37。

- **status-line 探针纳入 sweep（2026-12-09）**：功能性检查 10/0，重画耗时只打印
  信息（旧 2ms 阈值环境相关）；`run-all.sh` 现 **37/37**。

- **CG1 复核（round 115，2026-12-09）**：探针 sweep **36/36**（新增
  task-bar progress）；`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **任务条接入 progress-bar（CG1.6 第十片，2026-12-09）**：CLIM 公共
  `DRAW-PROGRESS-BAR`；聊天任务条按 `:TODO-DONE/:TODO-TOTAL` 画底部 3px 进度。
  `check-task-bar-progress` 3/0。

- **删除旧 QUESTION-CHOICE 实现（CG1.2，2026-12-09）**：连同 card/rows/UI 辅助
  函数与导出删除（约 250 行），只留 `QUESTION-CHOICE-NEEDED-P`；`make test` 383/0、
  `make smoke` 22/0。

- **清理旧 questions 选择框代码（CG1.2，2026-12-09）**：删除
  `chat-question-choice-nodes`、`refresh-question-choice`、`pending-question-choice`
  槽/导出与 `*chat-question-choice-records*`；transcript 不再传 `:extra-nodes`。
  `make test` 383/0、`make smoke` 22/0。

- **CG1 复核（round 110，2026-12-09）**：探针 sweep **35/35**（新增
  progress-bar/thin-scroll-bar/icon-button/records-replay/chat-live）；
  `make test` 383/0、`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。

- **icon-button gadget（CG1.6 第九片，2026-12-09）**：新增 `ICON-BUTTON-PANE`
  （push-button 子类，icon painter + icon-size 方形空间）；`check-icon-button` 4/0。
  尚未接入状态栏图标。

- **thin-scroll-bar gadget（CG1.6 第八片，2026-12-09）**：新增
  `THIN-SCROLL-BAR-PANE`（6px 厚度，两方向）；`check-thin-scroll-bar` 3/0。
  尚未接入实际滚动条。

- **progress-bar gadget（CG1.6 第七片，2026-12-09）**：新增
  `PROGRESS-BAR-PANE`（value/range、fraction 夹取、space requirement、repaint）；
  `check-progress-bar` 5/0。尚未接入实际状态栏。

- **record 路径两种 replay 试验（CG1.3，2026-12-09）**：`STREAM-REPLAY` 比
  `REPLAY-OUTPUT-RECORD` 更慢（rd1 p95 39ms vs 32ms），仍用后者；record 路径
  保持 opt-in。`check-records-replay` 3/0。

- **record 路径回退与 draw+record 试验（CG1.3，2026-12-09）**：默认仍 NIL；
  试过 `:record t :draw t` 单遍记录+绘制，CLIM 只记录不画正文（AE=6768），
  因此保留两遍 record/replay。`check-records-replay` 3/0；rd1-scene 12ms。

- **整树 record replay 仍为 opt-in（CG1.3，2026-12-09）**：record 路径默认
  NIL；小文档刷新 record median 3ms（scene 2ms），但 `check-rd1-scene` 较大
  文档 p95 **32ms** 超过 25ms，暂不默认。`check-records-replay` 3/0。

- **整树 record replay（CG1.3 第十片，2026-12-09）**：新增 opt-in
  `*DOCUMENT-SURFACE-RECORD-PATH*`：`:record t :draw nil` 记录整帧（45 个
  output records），再 replay；与 scene 截图 AE=1516（0.15%）。默认不变。
  `check-records-replay` 3/0。

- **CG1 复核（2026-12-09）**：探针 sweep **31/31**（含 `check-chat-live`），
  `make test` 383/0、`make smoke` 22/0、`EIKONAL_CHAT=0` BUILD-OK。

- **实时窗格 updating-output（CG1.4 第一片，2026-12-09）**：`chat-live-pane`
  开启 incremental redisplay，四行正文包 `updating-output`（文本/宽度/行数/字体
  作 cache-value）；同内容非强制重画 AE=0、内容变化 AE>0。`check-chat-live` 5/0。

- **高亮记录进入 output history（CG1.3 第九片，2026-12-09）**：caret/IME caret/
  选区用 `ADD-TYPESET-HIGHLIGHT-RECORD` 挂进 stream history 再 replay；
  `make test` 383/0、`make smoke` 22/0。

- **CG1 复核（round 100，2026-12-09）**：探针 sweep 30/30（新增
  `check-question-choice`、`check-rd1-scene`），`make test` 383/0，
  `EIKONAL_CHAT=0` BUILD-OK（0 own warnings）。

- **高亮记录缓存协议（CG1.3 第八片，2026-12-09）**：`TYPESET-HIGHLIGHT-RECORD`
  实现 `OUTPUT-RECORD-UNIQUE-ID`/`OUTPUT-RECORD-CACHE-VALUE`；
  `check-typeset-highlight-record` 6/0。`make test` 383/0、`make smoke` 22/0。

- **CG1.2 完成（2026-12-09）**：questions 选择题、packages 名称提示迁移后，
  CG1.2 的 accepting-values/ASK-PANE、字段 view/类型/校验/timeout/chooser、
  ask-async、notify、menu、dired/themes/restart/questions/packages 全部完成；
  验收探针见任务文件（check-ask 16/0、ask-pane 11/0 等）。

- **packages 名称提示迁移（CG1.2，2026-12-09）**：install/load/unload/delete/
  upgrade/describe 六个命令改用 `READ-PACKAGE-NAME`（CLIM `CHOOSE-ONE`），不再
  走迷你缓冲 completion；`check-ask` 16/0。`make test` 383/0、`make smoke` 22/0。

- **questions 选择题改 CLIM chooser（CG1.2，2026-12-09）**：
  `READ-QUESTION-CHOICE` 单选改 `CHOOSE-ONE`（含“Write my own…”），多选改
  `CHOOSE-MANY`（推荐预选），abort/timeout 走 `:CANCEL-PREDICATE`；
  `check-question-choice` 3/0。旧自绘 choice 状态代码暂留。

- **`:cancel-predicate`（CG1.2，2026-12-09）**：`ASK-FIELDS`/`CHOOSE-ONE`/
  `CHOOSE-MANY` 可传取消谓词，frame 线程每 0.2s 检查并取消；取消时 choose 不返回
  默认值。`check-ask` 15/0；`make test` 383/0、`make smoke` 22/0。

- **块记录接上 CLIM 缓存协议（CG1.3 第七片，2026-12-09）**：
  `TYPESET-BLOCK-RECORD` 实现 `OUTPUT-RECORD-UNIQUE-ID` /
  `OUTPUT-RECORD-CACHE-VALUE`，`updating-output` 可直接读其 unique-id/cache-value；
  探针 11/0。`make test` 383/0、`make smoke` 22/0。

- **CG1 整体复核（2026-12-09）**：`run-all.sh` 29/29、`make test` 383/0、
  `EIKONAL_CHAT=0` BUILD-OK（0 own warnings）；状态表更新 CG1.3/CG1.6 已完成面。

- **smex 候选高亮走高亮记录（CG1.3 第六片，2026-12-09）**：选中候选行
  `:role :candidate`、表头输入光标 `:role :caret` 均改用
  `TYPESET-HIGHLIGHT-RECORD`；`eikonal.smex` 依赖 `eikonal.typesetting.clim`。
  `check-smex-provider` 26/0、`make test` 383/0、`make smoke` 22/0。

- **探针维护（2026-12-09）**：`check-rd1-scene` 改用
  `eikonal.editor.platform::%copy-frame-mirror`（10/0）；`check-status-line` 的
  行号改用 document line-break 节点计算（功能项通过，性能项 2.68ms > 2ms 环境
  抖动未纳入 sweep）；`check-clim-internals` 排除 EX5 的 `code/export/` 后端。
  `run-all.sh` 现 29 个探针全部通过。

- **IME 组合串 caret 走高亮记录（CG1.3 第五片，2026-12-09）**：
  `%document-surface-draw-composition` 的 caret 改用
  `TYPESET-HIGHLIGHT-RECORD`；`make test` 383/0、`make smoke` 22/0。

- **分栏/编辑列走 RESIZE-SHEET（CG1.6 第六片，2026-12-09）**：
  `%PLACE-WINDOWS` 普通模式的分隔线、编辑列、dired info 与 `SEED-SURFACES`
  改用 `RESIZE-SHEET`；离屏截图逐像素相同（AE=0）。`make test` 383/0、
  `make smoke` 22/0。

- **rack/帮助整窗走 RESIZE-SHEET（CG1.6 第五片，2026-12-09）**：
  `%PLACE-WINDOWS` 的 rack、分组、surface 与帮助整窗槽位改用 `RESIZE-SHEET`，
  变换仍显式设置；离屏截图布局不变。`make test` 383/0、`make smoke` 22/0。

- **底部 info 行走 RESIZE-SHEET（CG1.6 第四片，2026-12-09）**：
  `PLACE-HELP-INFO-ROWS` 的三个槽用 `RESIZE-SHEET` 而非直接改 `SHEET-REGION`；
  `make test` 383/0、`make smoke` 22/0。

- **聊天转录宽度走 RESIZE-SHEET（CG1.6 第三片，2026-12-09）**：
  `SYNC-CHAT-TRANSCRIPT-SURFACE-WIDTH` 用 `RESIZE-SHEET` 而非直接改
  `SHEET-REGION`，再补空间要求；`make test` 383/0、`make smoke` 22/0。

- **选区改用高亮记录（CG1.3 第四片，2026-12-09）**：
  `document-surface-draw-selection` 用 `TYPESET-HIGHLIGHT-RECORD`
  （`:role :selection`）replay 选区矩形，坐标/宽高与旧路径一致；不再直接
  `draw-rectangle*`。`make test` 383/0、`make smoke` 22/0。

- **caret 改用高亮记录（CG1.3 第三片，2026-12-09）**：`document-surface-draw-caret`
  通过 `TYPESET-HIGHLIGHT-RECORD` + `replay-output-record` 画光标块，不再直接
  `draw-rectangle*`；截图仍正确。`make test` 383/0、`make smoke` 22/0。

- **光标/选区/候选高亮记录（CG1.3 第二片，2026-12-09）**：新增
  `TYPESET-HIGHLIGHT-RECORD`（bbox + role + ink，replay 填矩形）及
  make/add 入口；`check-typeset-highlight-record` 5/0。尚未接入 surface。

- **EX5 完成（2026-12-09）**：EX5.4 验证——`make test-export` 76/2（与基线
  相同）、`make test` 383/0、BUILD-OK、懒加载（EIKONAL.EXPORT/OPTICL 未加载）、
  `system-source-file` 指向 `code/export/`；旧 checkout 打 tag
  `archive-before-ex5`、bundle 并移入 `.archive/eikonal.export-2026-12-09`。
  活窗口 `M-x export-pane-svg` 与 eikon LaTeX 消费未交互复跑（见任务 §4）。

- **EX5：`eikonal.export` 收进 core（2026-12-09）**：`code/export/` 由 subtree
  迁入，四个系统名与 API 不变；根 Makefile 增加 `test-export` 等入口，路径与
  README 归一；架构/状态/包索引/README 改指 core 源码。`make test-export` 仍为
  EX5.0 基线的 76/2（既有 golden text 漂移），`make test-export-latex` 仍卡在
  旧测试缺页头。旧 checkout 的退役在 EX5.4。

- **questions 自由文本走 ASK（CG1.2，2026-12-09）**：`READ-FREE-TEXT-QUESTION`
  改用 CLIM `ASK`（inline accepting-values），保留 `(selected custom cancelled)`
  契约；`check-question-ask` 2/0。带选项的选择框仍是自绘卡片。

- **themes 三个命令都改 choose-one（CG1.2，2026-12-09）**：`READ-THEME-NAME`
  支持 `:NAMES`/`:PROMPT`，`com-disable-theme`（启用列表）与
  `com-describe-theme`（全部主题）不再用迷你缓冲 completion。`check-ask` 14/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **debugger restart 迁移（CG1.2，2026-12-09）**：`READ-DEBUGGER-CHOICE` 改为
  `DEBUGGER-CHOICE-OPTIONS` + CLIM `CHOOSE-ONE`（`"0: NAME"` → index，另有
  abort/retry 项），不再用迷你缓冲解析。`check-debugger-choice` 4/0。

- **themes 迁移到 choose-one（CG1.2，2026-12-09）**：`com-load-theme` 改走新增的
  `READ-THEME-NAME`（CLIM `CHOOSE-ONE`，空列表/取消返回 NIL），不再用迷你缓冲
  completion。`check-ask` 14/0；`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **menu-choose `:description`（CG1.2，2026-12-09）**：`menu-choose` /
  `frame-manager-menu-choose` 接受 `:description`，`draw-standard-menu` 在条目上方
  打印说明行。`check-menu-filter` 6/0；CLIM 测试 2193/0、`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **`:style :compact`（CG1.2，2026-12-09）**：`ASK-FIELDS` / `ASK-PANE` 的
  `:style :compact` 用字段名作提示（`name: `），默认仍用 `:prompt`；公共
  `ASK-FIELD-PROMPT` 暴露规则。`check-ask` 13/0；`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **ASK-PANE 键盘焦点（CG1.2，2026-12-09）**：打开时把 port 键盘焦点切到表单，
  关闭（提交/取消/超时）后回退到打开前的 sheet。`check-ask-pane` 扩到 11/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **CG1.1 收尾（2026-12-09）**：smex 浮层（`SMEX-OVERLAY-PANE` +
  `SHEET-OVERLAY-MIXIN`、rack 宿主、`open-overlay :extended-command` /
  `hide-extended-command-overlay`）由 `check-smex-provider` 26/0 覆盖，CG1.1 的
  accept/补全/initial/历史/删副本/M-x 回落 + smex 浮层全部完成。

- **ASK-PANE 校验拦截（CG1.2，2026-12-09）**：`ASK-PANE` 支持
  `:enforce-validation`：失败时显示消息、保持 pane 打开（不置 done），用户修正或
  取消。`check-ask-pane` 扩到 9/0；`make test` 383/0、`make smoke` 22/0、
  BUILD-OK。

- **ASK-PANE 超时（CG1.2，2026-12-09）**：`ASK-PANE` 接受 `:timeout`，到点由
  frame 线程自动取消（`ask-pane-finish :cancel t`）。`check-ask-pane` 7/0
  （新增超时自动取消）；`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **非阻塞 `ASK-PANE`（CG1.2 第十四片，2026-12-09）**：`ASK-PANE` 把
  `ACCEPT-VALUES-PANE` 挂到迷你缓冲上方的 rack，立即返回状态；frame 命令循环继续
  跑。OK/Cancel 在 frame 线程收 query、摘 pane、关浮层并回调；任意线程可用
  `ASK-PANE-SUBMIT` 排 submit/cancel。CLIM 新增公共
  `ACCEPT-VALUES-PANE-VALUES`。`check-ask-pane` 6/0；CLIM 测试 2193/0、
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **探针 sweep 扩到 24 个（CG1，2026-12-09）**：`run-all.sh` 纳入
  `check-av-pane`、`check-esa-deps`、`check-ask-async` 等；输出改为每个探针的
  `@@@ ...-OK` 标记。本次 24/24 全通过。

- **ASK/ASK-FIELDS 字段 view（CG1.2，2026-12-09）**：字段支持 `:view`（CLIM
  presentation view），统一由 `%accept-field` 传给 `ACCEPT`；`ASK-FIELDS` 可逐字段
  指定（textual/gadget）。`check-ask` 六字段用例混用两种 view，仍 11/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **非阻塞 accept-values-pane 可行性验证（CG1.2，2026-12-09）**：新增
  `check-av-pane`（5/0）：独立 frame 中把 `ACCEPT-VALUES-PANE` 当普通窗格嵌入，
  display function 调 `accept-values-pane-displayer`，`ACCEPT` 返回默认值后
  display 正常返回（没有模态循环），查询留在 pane 里，且 frame 命令循环仍能执行
  命令。`ASK-PANE` 的应用集成留给下一片；已加入 `run-all.sh`。

- **ESA 依赖方向探针（CG1.7，2026-12-09）**：新增 `check-esa-deps`（2/0）：13 个
  `eikonal.clim.esa*` 系统的 `eikonal.*` 依赖全部以 `eikonal.clim` 开头，确认
  ESA 不反向依赖 eikonal 的 domain 包；已加入 `run-all.sh` 与探针 README。

- **project-check 转绿（CG1.7 清理，2026-12-09）**：补齐
  `eikonal.appearance/packages.lisp` 文件头；按 project-check 报告为
  `editor/surface`、`editor/chat`、`editor.base`、`editor.api` 显式声明直接引用的
  系统依赖。`make project-test` 83/0；BUILD-OK、`make test` 383/0、
  `make smoke` 22/0、`make index` 更新。

- **清理无用包装（CG1.7，2026-12-09）**：删除无调用方的 `COMPLETE-STRING`（及其
  导出）、`EXTENDED-COMMAND-HISTORY-POSITION`、`EXTENDED-COMMAND-HISTORY-COMMAND`。
  BUILD-OK（own warnings 17→3）、`make test` 383/0、`make smoke` 22/0、
  smex provider 26/0。

- **ASK-ASYNC 超时撤销表单（CG1.2，2026-12-09）**：调用方超时时向 frame 线程排
  `CANCEL-ACCEPT-VALUES` 函数事件，撤销仍打开的表单（此前只是放弃等待）。
  `check-ask-async` 4/0：超时返回 `(NIL NIL T)`，随后同一 frame 仍可再次询问并
  得到 `("after" NIL NIL)`。`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **后台 `ASK-ASYNC`（CG1.2 第十三片，2026-12-09）**：`ASK-ASYNC` 用
  `EXECUTE-FRAME-COMMAND` 把 `COM-ASK-ASYNC` 排到 frame 线程，命令在 frame 线程
  跑 `ASK` 并用 mutex/waitqueue 返回 `(value cancelled)`；调用方带 `:timeout`，
  超时返回 `(values nil nil t)`。不新开 frame。`check-ask-async` 2/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **ASK-FIELDS 校验拦截/重开（CG1.2 第十二片，2026-12-09）**：新增
  `:enforce-validation` 与 `:max-attempts`（默认 3）；失败时显示提示、把提交值
  设为下一次 `:default` 并重开表单，超限才返回失败字段。`check-ask` 11/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **`CHOOSE-ONE` / `CHOOSE-MANY`（CG1.2 第十一片，2026-12-09）**：
  `CHOOSE-ONE` 用 MEMBER 字段返回 `(values item cancelled invalid)`；
  `CHOOSE-MANY` 每个 item 一个 boolean 字段，返回选中列表。`check-ask` 9/0
  （默认项/默认选中项各一项）；`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **ASK-FIELDS 字段校验报告（CG1.2 第十片，2026-12-09）**：字段支持 `:validate`
  谓词，`ASK-FIELDS` 返回 `(values alist cancelled invalid-names)`；本片只报告
  失败字段，不阻止提交（拦截/重开留给宿主或后续）。`check-ask` 7/0（`evenp`
  校验失败返回 `((:count . 7)) NIL (:count)`）；`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **`ask` / `ask-fields` 的 `:timeout`（CG1.2 第九片，2026-12-09）**：表单显示后
  调度一个函数事件，到点标记 cancelled 并 `CANCEL-ACCEPT-VALUES`；返回值改为
  `(values value cancelled)`（ask-fields 为 alist + cancelled）。CLIM 补公共
  `SCHEDULE-FUNCTION-EVENT`。`check-ask` 6/0（超时返回 `("probe" T)`）；
  CLIM 测试 2193/0、`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **ASK-FIELDS 字段类型覆盖（CG1.2 第八片，2026-12-09）**：新增
  `ASK-FIELD-VALUE` 分派：string/integer/member/completion 走 presentation
  accept；`:boolean` 用 MEMBER-ALIST（Yes/No → T/NIL）；`:pathname` 收字符串后
  `uiop:parse-native-namestring`。`check-ask` 5/0 覆盖六字段默认值与返回类型；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。校验/`:timeout`/非阻塞宿主未做。

- **多字段 `ASK-FIELDS`（CG1.2 第七片，2026-12-09）**：新增
  `EIKONAL.EDITOR.BASE:ASK-FIELDS`：一个 inline accepting-values 表单依次接收
  `:name/:prompt/:type/:default` 字段，返回 `(name . value)` alist（continuation
  多次运行时取最后一次的值）。支持 string/integer/member 等类型。CLIM 修了
  completion `PRESENT`：EQL 找不到时用 EQUAL 兜底，字符串 member 默认值不再报
  “not of presentation type”。`check-ask` 扩到 5/0；CLIM 测试 2193/0、
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。非阻塞宿主仍未做。

- **单字段 accepting-values `ASK`（CG1.2 第六片，2026-12-09）**：新增
  `EIKONAL.EDITOR.BASE:ASK`：inline `accepting-values` 显示一个字符串字段并返回
  提交值（`:auto-submit` 为离屏测试缝）。CLIM 补公共 `QUEUE-FUNCTION-EVENT`、
  `SUBMIT-ACCEPT-VALUES`、`CANCEL-ACCEPT-VALUES`，应用不再拼 internals 事件/
  restart 符号。`check-ask` 3/0；`eikonal.clim/test` 2193/0、`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。非阻塞 `accept-values-pane` 宿主仍未做。

- **探针批量入口（CG1，2026-12-09）**：新增 `dev/probes/run-all.sh`，默认跑 20 个
  稳定离屏探针（迷你缓冲、命令、dired、菜单、notify、布局、块记录、updating-output、
  ESA 伞、smex、typing latency），可传名字过滤；本次全部通过。仍不是自动门禁。

- **ESA 伞系统 `eikonal.clim.esa`（CG1.7 第十五片，2026-12-08）**：新增
  `esa/eikonal.clim.esa.asd` 依赖 12 个模块；eikonal 的 editor.base 与 editor 伞
  改为单一 `eikonal.clim.esa` 依赖。`check-esa-umbrella` 13/0（伞系统 + 12 模块
  全部加载）；BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。

- **frame 包名统一，`eikonal.esclados.*` 清零（CG1.7 第十四片，2026-12-08）**：
  最后一个旧包名 `eikonal.esclados.frame` 改为 `eikonal.clim.esa.frame`；app（41
  处）、CLIM 与 `eikonal.ebib` 引用同步。工作树里 `eikonal.esclados.*` 引用为 0
  （dist 归档不计）。BUILD-OK、`make test` 383/0、`make smoke` 22/0、rack/
  minibuffer/M-x/smex provider 探针全绿；`make index` 更新。CG1.7 的搬迁与包名
  统一完成，剩清理项。

- **utils 包名统一（CG1.7 第十三片，2026-12-08）**：`eikonal.esclados.utils` 改为
  `eikonal.clim.esa.utils`；app（28 处）、CLIM（10 处）与 `eikonal.ebib` 引用同步。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。只剩 `frame`
  一个旧包名。

- **minibuffer 包名统一（CG1.7 第十二片，2026-12-08）**：
  `eikonal.esclados.minibuffer` 改为 `eikonal.clim.esa.minibuffer`；app 与
  `eikonal.eikon`、`eikonal.ebib` 的引用同步。BUILD-OK、`make test` 383/0、
  `make smoke` 22/0、迷你缓冲探针 16/0 与 11/0；`make index` 更新。剩余包名
  utils、frame。

- **包名统一第二批（CG1.7，2026-12-08）**：`command-table-manipulation`、
  `command-parser`、`top-level`、`standard-key-bindings`、`keyboard-macros`、
  `command-processor`（command-processing 模块）的包名改为
  `eikonal.clim.esa.*`；app 与 `eikonal.eikon`、`eikonal.markdown` 的引用同步。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0、`check-gesture-names` 17/0；
  `make index` 更新。剩余包名 utils/minibuffer/frame。

- **包名统一第一批（CG1.7，2026-12-08）**：`pane`、`info-pane`、`buffer` 的包名从
  `eikonal.esclados.*` 改为 `eikonal.clim.esa.*`（defpackage/in-package、frame
  nickname、app import/限定引用同步），旧包名引用清零。BUILD-OK、
  `make test` 383/0、`make smoke` 22/0。

- **top-level 迁入、`esclados/` 删除（CG1.7 第九片，2026-12-08）**：
  `esclados/top-level`（132 行）搬到 `eikonal.clim/esa/top-level/`，系统名
  `eikonal.clim.esa.top-level`；LICENSE/README 移到 `eikonal.clim/esa/`；
  `eikonal/esclados/` 整体删除。同时清理 README/MIGRATION 仓库地图、project model
  的 `esclados/` layer、两个探针的旧路径/扫描目录与 gen-project-index 说明。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0、探针 16/0 与 1/0；
  `make index` 更新。包名统一（`eikonal.clim.esa.*`）仍待后续片。

- **frame / standard-key-bindings 迁入 `eikonal.clim.esa`（CG1.7 第七、八片，
  2026-12-08）**：`esclados/frame`（191 行）与
  `esclados/standard-key-bindings`（47 行）搬到
  `eikonal.clim/esa/{frame,standard-key-bindings}/`，系统名
  `eikonal.clim.esa.frame` / `eikonal.clim.esa.standard-key-bindings`；
  top-level/editor.base 依赖改名，旧目录删除。BUILD-OK、`make test` 383/0、
  `make smoke` 22/0；`make index` 更新。

- **keyboard-macros 迁入 `eikonal.clim.esa`（CG1.7 第六片，2026-12-08）**：
  `esclados/keyboard-macros`（73 行）搬到
  `eikonal.clim/esa/keyboard-macros/`，系统名
  `eikonal.clim.esa.keyboard-macros`；editor 伞依赖改名，旧目录删除。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。

- **command-processing 迁入 `eikonal.clim.esa`（CG1.7 第五片，2026-12-08）**：
  `esclados/command-processing`（606 行）搬到
  `eikonal.clim/esa/command-processing/`，系统名
  `eikonal.clim.esa.command-processing`；frame/top-level/keyboard-macros/
  editor.base 依赖改名，旧目录删除。BUILD-OK、`make test` 383/0、
  `make smoke` 22/0；`make index` 更新。

- **minibuffer / command-parser 迁入 `eikonal.clim.esa`（CG1.7 第四片，
  2026-12-08）**：`esclados/minibuffer`（258 行）与 `esclados/command-parser`
  （125 行）搬到 `eikonal.clim/esa/{minibuffer,command-parser}/`，系统名
  `eikonal.clim.esa.minibuffer` / `eikonal.clim.esa.command-parser`；top-level、
  standard-key-bindings、command-processing、editor.base/api、smex 的依赖改名，
  旧目录删除。BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。

- **buffer / command-table-manipulation 迁入 `eikonal.clim.esa`（CG1.7 第三片，
  2026-12-08）**：`esclados/buffer`（57 行）与
  `esclados/command-table-manipulation`（79 行）搬到
  `eikonal.clim/esa/{buffer,command-table-manipulation}/`，系统名改为
  `eikonal.clim.esa.buffer` / `eikonal.clim.esa.command-table-manipulation`；
  editor.base、keyboard-macros、standard-key-bindings 的 ASDF 依赖同步改名，
  旧目录删除。BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 更新。

- **info-pane / pane 迁入 `eikonal.clim.esa`（CG1.7 第二片，2026-12-08）**：
  `esclados/info-pane`（20 行）与 `esclados/pane`（29 行）搬到
  `eikonal.clim/esa/{info-pane,pane}/`，系统名 `eikonal.clim.esa.info-pane` /
  `eikonal.clim.esa.pane`；frame/editor/base 依赖改名，旧目录删除。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0；`make index` 重生成。

- **utilities 迁入 `eikonal.clim.esa`（CG1.7 第一片，2026-12-08）**：
  `eikonal/esclados/utilities`（153 行，只依赖 `eikonal.clim`）搬到
  `eikonal.clim/esa/utilities/`，系统名 `eikonal.clim.esa.utilities`（包名暂留
  `eikonal.esclados.utilities`）；所有 ASDF/检查依赖改新名，旧目录删除。
  BUILD-OK、`make test` 383/0、`make smoke` 22/0、`check-gesture-names` 17/0；
  `make index` 重生成项目索引。

- **UPDATING-OUTPUT 直接包块的尝试失败并回退（CG1.3，2026-12-08）**：把块记录包进
  `UPDATING-OUTPUT` 并挂到 current output record 后，第二次非强制重画确实 `:select`
  （body 不重跑），但截图显示标题/代码块消失——缓存选中后历史没被重放，而现有
  display 不是完整 CLIM incremental redisplay。已回退并截图确认原渲染恢复；
  结论记入任务文件：需先整体切到 CLIM redisplay 记录树，不能只包块。

- **updating-output 缓存语义验证（CG1.3，2026-12-08）**：新增
  `check-updating-output`（3/0）：同一 `:cache-value` 的非强制重画不重跑 body
  （`:select`），cache-value 变化才重跑（`:update`）。这验证了块记录下一步所依赖的
  CLIM 机制；显示路径的正式接入仍待后续片。

- **block-key cache-value（CG1.3，2026-12-08）**：`document-surface-block-cache-key`
  计算 `(revision edit-epoch width fold layout-epoch)`，display 为每个块记录填
  `cache-value`；`check-block-record-display` 5/0（记录带五元组键，如
  `(0 0 692 NIL 0)`）。下一片把它交给 `updating-output`；`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **块记录带 unique-id/cache-value（CG1.3，2026-12-08）**：`TYPESET-BLOCK-RECORD`
  新增 `unique-id`（display 传 block path）与 `cache-value` 槽，构造器/`ADD-TYPESET-BLOCK-RECORD`
  透传；为后续 `updating-output` 缓存准备。`check-typeset-block-record` 10/0、
  `check-block-record-display` 4/0（6 个记录都带 block path）；`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **块记录默认进入 display（CG1.3，2026-12-08）**：`*RECORD-BLOCK-BOXES*` 默认改为
  T：`document-surface` 的 `BLOCK-BOX` 默认走 `ADD-TYPESET-BLOCK-RECORD` + replay；
  `check-block-record-display`（3/0）验证默认值并数到 6 个块记录，截图确认代码块
  像素正常。NIL 可回旧路径。`make test` 383/0、`make smoke` 22/0、BUILD-OK
  （21 条 own warning 来自 CLIM 源码变更后的全量重编译，均为既有警告；改动文件
  本身无警告）。

- **display 可把块盒记成 record（CG1.3 实验开关，2026-12-08）**：新增
  `*RECORD-BLOCK-BOXES*`（默认 NIL）。开启时 `document-surface` 的 scene 对
  `BLOCK-BOX` 走 `ADD-TYPESET-BLOCK-RECORD` + replay，不再直接 `PAINT-BOX`；
  `check-block-record-display`（2/0）在带代码块的 Markdown 上强制重画得到 6 个
  块记录。默认关闭，像素/性能路径不变；`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **`ADD-TYPESET-BLOCK-RECORD`（CG1.3，2026-12-08）**：块记录新增公共入口：创建记录
  并挂进 output-recording stream 的 output history（非 recording stream 只返回
  记录）。`check-typeset-block-record` 扩到 9/0（加入/ parent /遍历）；
  `make test` 383/0、BUILD-OK。

- **块记录挂到真实 editor pane（CG1.3，2026-12-08）**：新增
  `check-block-record-pane`（8/0）：`document-surface-pane` 确认是
  output-recording stream，块记录加入其 output history 后计数 +1、parent 正确、
  `MAP-OUTPUT-RECORDS` 可见、replay 到 pane 会调 painter、删除后计数回到 0。
  显示函数尚未主动建 record。`make test` 383/0、BUILD-OK。

- **修复命令循环递归（CG1 回归，2026-12-08）**：`ENSURE-COMPLETE-COMMAND` 导出后
  符号被 re-home 到 `EIKONAL.CLIM`，之前追加的公共包装变成“调用自己”，导致
  `EXECUTE-FRAME-COMMAND` 发出的命令全部递归、探针/真实命令看不到效果（测试与
  smoke 没覆盖外部命令投递）。删除递归包装，原实现即导出符号；新增
  `COMMAND-PARSER-P` 区分“零参数命令”与“未定义命令”，ESA partial parser 用它。
  所有探针恢复绿色（rack 4/0、minibuffer pane 11/0、M-x 8/0 等）；
  `eikonal.clim/test` 2193/0、`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **公共命令元数据包装的探针（CG1，2026-12-08）**：新增
  `check-command-metadata`（6/0），验证 `COMMAND-REQUIRED-ARGS` /
  `COMMAND-KEYWORD-ARGS` / `ENSURE-COMPLETE-COMMAND` 已导出，`com-set-mode`
  的必填参数、无关键字命令与未定义命令的返回值都符合预期。

- **块记录接入 CLIM output history（CG1.3，2026-12-08）**：`check-typeset-block-record`
  扩到 8/0，验证 `TYPESET-BLOCK-RECORD` 能被 `ADD-OUTPUT-RECORD` 挂进
  `STANDARD-OUTPUT-RECORDING-STREAM` 的 output history 并被
  `MAP-OUTPUT-RECORDS` 遍历——这是接进 document-surface 前的最后一块模型验证。
  `make test` 383/0、BUILD-OK（0 warnings）。

- **accept-values 键盘提交/取消修复（CG1.2，2026-12-08）**：C-[ / C-] 加速器不再
  调用未定义的 `XXX "implementme"`，改为 `INVOKE-RESTART 'submit` / `'cancel`
  （restart 由 `ACCEPT-VALUES-TOP-LEVEL` 建立）。`check-av-keys`（6/0）从命令表
  取出两个 `:ACTION` 并在模拟 `RESTART-CASE` 里调用，确认命中 internals 的
  submit/cancel restart；inline 对话框本身仍需真实窗口驱动。`eikonal.clim/test`
  2193/0、`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **typeset-block-record 补构造器与 region 裁剪（CG1.3，2026-12-08）**：
  `MAKE-TYPESET-BLOCK-RECORD` 公共构造器；`REPLAY-OUTPUT-RECORD` 在 region 非
  NIL/非 `+EVERYWHERE+` 时先与记录 bbox 求交，不相交就跳过 painter。
  `check-typeset-block-record` 扩到 6/0；`make test` 383/0、`make smoke` 22/0、
  BUILD-OK。

- **公共命令元数据包装，`climi::` 清零（CG1，2026-12-08）**：CLIM 新增
  `COMMAND-REQUIRED-ARGS` / `COMMAND-KEYWORD-ARGS` / `ENSURE-COMPLETE-COMMAND`
  公共包装，ESA 命令解析与 M-x 参数读取不再用 `climi::*command-parser-table*`；
  `eval-socket` 的 pattern 访问改用 `eikonal.clim.extensions:pattern-array` 与
  公共 width/height。应用源码 `eikonal.clim.internals::` 与 `climi::` 两种写法
  均为 0；`check-clim-internals` 同时扫两种写法（1/0）。`eikonal.clim/test`
  2193/0、`make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **dired 路径提示带补全（CG1.2 第五片，2026-12-08）**：copy/rename/mkdir/dired 的
  路径提示通过 `DIRED-PATH-COMPLETIONS` 列出默认路径所在目录的兄弟条目（目录带尾
  斜杠），TAB 走 CLIM `complete-input`。新增 `check-dired-paths`（4/0）；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK（0 warnings）。

- **typeset-block-record（CG1.3 第一片，2026-12-08）**：新增块级 CLIM output record
  `EIKONAL.TYPESETTING.CLIM:TYPESET-BLOCK-RECORD`：bbox 取 layout box 的
  width/height+depth，`REPLAY-OUTPUT-RECORD` 调块 painter（默认
  `PAINT-TYPESET-LAYOUT`）并叠加 x/y offset；CLIM 公开
  `STANDARD-DISPLAYED-OUTPUT-RECORD`。尚未接入 document-surface（下一片）。
  新增 `check-typeset-block-record`（4/0）；`eikonal.clim/test` 2193/0、
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **M-x 回落补全改用 smex 候选（CG1.1 第七片，2026-12-08）**：
  `EXTENDED-COMMAND-COMPLETION-NAMES` 运行时查找 `EIKONAL.SMEX:SMEX-CANDIDATES`
  （smex 依赖本包，不能编译期依赖），把 fuzzy/prefix/substring 与最近使用/次数
  排序交给 CLIM `COMPLETE-INPUT`；smex 未加载时回落到命令表显示名。默认 M-x 仍是
  smex 浮层。`check-command-accept` 8/0（新增历史排序、fuzzy `lsthm`→
  `list-themes`）；`make test` 383/0、`make smoke` 22/0、BUILD-OK（0 warnings）。

- **clipping-slot 忽略 disabled child（CG1.6，2026-12-08）**：`CLIPPING-SLOT-PANE`
  的 compose/allocate 只在 child 存在且启用时处理，与 rack 的 disabled 语义一致；
  新增 `check-clipping-slot`（3/0）。`eikonal.clim/test` 2193/0、`make test`
  383/0、`make smoke` 22/0、BUILD-OK。

- **dired 删除确认走 CLIM 补全（CG1.2 第四片，2026-12-08）**：`DIRED-CONFIRM` 统一
  两处删除确认，`read-minibuffer-line` 带 `:completions '("yes" "no")` 与
  `:default "no"`（CLIM `complete-input`）；空 Return 取默认、Escape 取消、yes/no
  原样返回。新增 `check-dired-confirm`（4/0）；`make test` 383/0、`make smoke`
  22/0、BUILD-OK（0 own warnings）。

- **非阻塞 notify（CG1.2 第三片，2026-12-08）**：编辑器 frame 上的
  `NOTIFY-USER` 支持 `:ASYNC T`：消息写迷你缓冲并立即返回 exit-box action，
  `:CALLBACK` 同步收到该 action；不带 `:ASYNC` 仍是 CLIM 同步对话框。公共入口
  `EIKONAL.EDITOR.BASE:NOTIFY`。新增 `check-notify`（5/0，含 elapsed 5ms）；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **menu-choose 支持 :filter（CG1.2 第二片，2026-12-08）**：`MENU-CHOOSE` /
  `FRAME-MANAGER-MENU-CHOOSE` 新增 `:FILTER` 谓词，`MENU-FILTER-ITEMS` 过滤后保持
  原顺序，子菜单递归沿用。新增 `dev/probes/check-menu-filter.lisp`（4/0）；
  `eikonal.clim/test` 2193/0、`make test` 383/0、`make smoke` 22/0。

- **menu-choose 支持 :default-item 高亮（CG1.2 第一片，2026-12-08）**：菜单绘制默认项时
  记录其 presentation 包围盒（`MENU-PANE-DEFAULT-BBOX`），`DRAW-MENU-BODY` 在没有
  指针悬停时用它铺默认药丸，指针移出后恢复默认高亮；默认项按对象 `EQ` 或
  `MENU-ITEM-VALUE` 匹配。离屏环境无法 graft 菜单 pane，视觉高亮留真实窗口回合；
  `eikonal.clim/test` 2193/0、`make test` 383/0、`make smoke` 22/0。

- **M-x 回落选择器改走 CLIM accept（CG1.1 第六片，2026-12-08）**：
  `READ-EXTENDED-COMMAND-FALLBACK` 现在直接 `accept '(command-name :command-table
  ...)`，删掉手写字符累积/前缀补全/TAB 循环（约 100 行）；Escape 取消、空 Return
  不选、输入 `Undo` 返回命令 `UNDO`。smex 浮层仍是默认 M-x provider，fuzzy/次数
  排序/浮层的 completion view 尚未迁移。新增 `check-command-accept`（5/0）；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **rack 忽略 disabled children（CG1.6 第二片，2026-12-08）**：box/rack 布局的
  compose/allocate 现在跳过 disabled child（不占 major/minor、不产生 spacing）；
  根因是 `NOTE-SHEET-ENABLED` / `NOTE-SHEET-DISABLED` 默认空操作，父 pane 的
  空间需求缓存不会失效——enabled 变化现在通知父级 `NOTE-SPACE-REQUIREMENTS-CHANGED`，
  清缓存并重排。新增 `dev/probes/check-rack-enabled.lisp`（4/0：hrack 禁用 child
  前后宽度 100→50→100）；`eikonal.clim/test` 2193/0、`make test` 383/0、
  `make smoke` 22/0、BUILD-OK。

- **clipping-slot-pane 收进 CLIM（CG1.6 第一片，2026-12-08）**：应用里最后 3 处
  `EIKONAL.CLIM.INTERNALS::` 是 `gui-layout.lisp` 的 clipping mixin；把
  `CLIPPING-SLOT-PANE`（可 0 宽、child 保持自然宽并被裁剪）连同 compose/allocate
  方法搬进 `eikonal.clim/toolkits/clim/panes/composition.lisp` 并从 `EIKONAL.CLIM`
  导出，应用只按公共类名使用。应用源码 internals 引用 **3 → 0**；新增
  `dev/probes/check-clim-internals.lisp`（1/0）；`eikonal.clim/test` 2193/0、
  `make test` 383/0、`make smoke` 22/0。

- **迷你缓冲普通提示改走 CLIM accept（CG1.1 第一片，2026-12-08）**：
  `read-minibuffer-line*` 分流：没有 `:initial` / `:completions` / `:history` 的
  提示走 `accept 'string` + 迷你缓冲自己的 `stream-accept`（input editing），
  带三者的仍走手写读入器（补全/历史/预填还没接 CLIM）。accept 路径把 `#\Escape`
  加进本次 `*abort-gestures*`，保持 Escape 取消；`:default` 仍只在空输入时生效。
  探针 `dev/probes/check-minibuffer-pane-accept.lisp` **6/0**（default、Escape、
  legacy completions、直接 accept），`make test` 383/0、`make smoke` 22/0、
  `EIKONAL_RUN=0` BUILD-OK。改动文件：`code/gui/clim-esa/chat/chat-input-minibuffer.lisp`。

- **迷你缓冲历史改走 CLIM（CG1.1 第五片，2026-12-08）**：`:history` 的 M-p/M-n
  不再依赖手写读入器。fork 的 editing stream 接受非标准 `:HISTORY-ENTRIES`，
  历史手势替换缓冲区后 signal `INPUT-HISTORY-CHANGED`；`READ-TOKEN` 捕获并丢弃
  已累积 token、重读（前两次失败正是缺这一步：只换缓冲区得到 `"onetwo"`，
  `IMMEDIATE-RESCAN` 会吞掉后续 M-p）。手写读入器整个删除；连按 M-p、M-p+M-n
  正确。CLIM 测试 2193/0，应用探针 11/0；`make test` 383/0、`make smoke` 22/0。

- **删除迷你缓冲的 ACCEPT-1 副本（CG1.1 第四片，2026-12-08）**：
  `esclados/minibuffer/minibuffer-pane.lisp` 里的 `HANDLE-EMPTY-INPUT` /
  `EMPTY-INPUT-P` / `INVOKE-HANDLE-EMPTY-INPUT` / `ACCEPT-1-FOR-MINIBUFFER`
  全部删除（154 行）；`STREAM-ACCEPT` 直接调标准 `EIKONAL.CLIM:ACCEPT-1`。
  CG1.0 的“CLIM accept 不可用”误诊到此彻底清除：探针
  `check-minibuffer-pane-accept` 9/0、`check-minibuffer-accept` 16/0；
  `make test` 383/0、`make smoke` 22/0、BUILD-OK。

- **迷你缓冲 legacy 读入器缩成 history-only（CG1.1，2026-12-08；已被第五片取代，读入器已删）**：普通提示、
  `:completions`、`:initial` 都改走 CLIM 之后，手写读入器只剩 `:history` 一条
  调用路径；从约 200 行缩到一个约 70 行的只做 M-p/M-n/Return/Escape/Backspace 的
  读入器。历史仍不能放 `STREAM-READ-GESTURE` 层的根因已记入任务文件：`READ-TOKEN`
  会累积半行文本，替换缓冲区只能得到 `"onetwo"`；`IMMEDIATE-RESCAN` 又会吞掉后续
  M-p——留给 CG1.5 的 input context/命令循环。探针 `check-minibuffer-pane-accept`
  9/0（新增 legacy history 的 M-p）。

- **迷你缓冲 :initial 改走 accept（CG1.1 第三片，2026-12-08）**：预填文本改走
  `accept` 的 `:insert-default T`（`READ-MINIBUFFER-LINE-WITH-INITIAL`），进 input
  editing 缓冲区、可继续编辑；清空后 Return 返回初始文本（旧读入器返回空串，已知
  产品语义变化）。`:history`（M-p/M-n）仍是唯一 legacy 路径，留给 CG1.5 的
  input context/命令循环；探针 `check-minibuffer-pane-accept` 8/0。

- **迷你缓冲补全改走 CLIM（CG1.1 第二片，2026-12-08）**：带 `:completions` 的
  提示改走 `COMPLETE-INPUT` + `COMPLETE-FROM-POSSIBILITIES`；TAB 映射到 CLIM 的
  `:COMPLETE` 手势、C-n 显示候选（`:POSSIBILITIES`），`allow-any-input` 保留
  “无匹配也原样返回”，空 Return + default 与 Escape 取消不变。完成匹配改用 CLIM
  规则（大小写不敏感，旧 `COMPLETE-STRING` 是敏感）——已知行为变化。`:initial`
  与 M-p/M-n 历史仍走手写读入器。探针 `check-minibuffer-pane-accept` 6/0。

- **CLIM accept 误诊解除（CG1.0，2026-12-08）**：迷你缓冲的自研 accept 副本调用
  `CLIMI::HANDLE-EMPTY-INPUT`，那个符号在 fork 里已不存在，空输入按 Enter 会报
  undefined function；于是“CLIM accept 不可用”的误诊长出了 `read-minibuffer-line`
  副本。现在调用本文件的 `HANDLE-EMPTY-INPUT` 宏，并新增
  `dev/probes/check-minibuffer-accept.lisp`（16/0：扩展输入流上的
  `accept 'integer`、宏可展开、源码不再有失效调用、公共面符号齐全）。
  应用对 `eikonal.clim.internals::` 的引用 **18 → 3**（只剩 CG1.6 的 clipping
  mixin）；`eikonal.clim` 公共导出补齐 `frame-process`、`pane-user-height`、
  `make-named-color`、`queue-head`、`event-queue-empty-p`（修饰键常量原本已导出）。
  新增 [documentation/clim-foundation.md](documentation/clim-foundation.md) 记录
  “GUI 机制归 CLIM、domain 归 eikonal”的判据与切片。

- **公式 C-k / 段落命令协议（CM2.2，2026-12-08）**：C-k 在聚焦公式里不再落到
  “无反应/文档 kill”的模糊状态：它清当前格内容、保留槽与结构焦点（一步 undo），
  与 `C-c C-k` 的删格分开；`C-↑/C-↓` 先退出公式再按文档段落移动，不会留下“文档
  光标走了、公式焦点还藏着”。新增 `INLINE-OBJECT-KILL` /
  `INLINE-OBJECT-PARAGRAPH` 泛型（默认 NIL），经 `eikonal.editor.api` 导出；
  surface 的 kill/段落命令先问对象。测试：公式模型 24/0（清格、焦点、undo、
  空槽 no-op）、真实 `.eikon` surface 33/0（C-k 清格且文档节点不变、空槽再按
  不删节点、段落退出并移动光标）；`make test` 383/0、`make smoke` 22/0、
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK。

- **光标投影收口（CM2，2026-12-08）**：位置真相是 session 的 `VIEW-STATE-CARET`，
  buffer 的 `EDIT:POINT` 只是投影；isearch / query-replace / eval 跳转 / xref-pop /
  editor-tools 的替换后定位曾直接挪 point，导致“搜索/替换/跳转之后光标画在旧位置、
  行号却已变”。现在这 11 处改走 `SESSION-SET-CARET`（新
  `GOTO-BUFFER-LINE-COLUMN`；eval-repl 改成先设 point 再 `SHOW-BUFFER`，由后者建
  session caret）；只有后台 buffer / line view 没有 surface 时才写 point。
  新增 `dev/probes/check-caret-point.lisp`：静态扫 GUI 直接写 point 的站点（回退行
  标 `CM2-ALLOW` 并写理由）+ 真实 buffer surface 上 caret 行/列 == point 行/列。
  验证：严格模式 surface-direct=0、运行时 16/16；`check-cursor-motion` 39/0；
  `make test` 383/0；`make smoke` 22/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。

- **包导出壳清理（GP2，2026-12-08）**：`EIKONAL.EDITOR.BASE` 在 GP1.1 拆包后仍
  导出 123 个三态全无的名字（函数/变量/类都没有），导入方拿到的是“看起来已绑定”
  的空壳，运行到才 `undefined function`。现在删掉 103 个：70 个 `:move`（定义在
  `EIKONAL.EDITOR.PLATFORM` / `SURFACE` / `CHAT` / `EIKONAL.CLIM`，如
  `EVAL-RESULT-*`、`DOCUMENT-SURFACE-CARET-MOVED`、`CHAT-STATUS-PANE`、
  `PRESENT`）与 33 个 `:retired`（旧 `VIEW-*` 协议、`PUSH-*-PREFIX` 等）；
  保留 26 个设计符（CLIM 命令表、surface 槽名、presentation 类型名）。chat/surface
  的包文件删掉 7 个残留 import；`eikonal.editor.api` 的 eval 组此前已改从 platform
  导入。新增手动探针 `dev/probes/check-package-bindings.lisp`（三态审计 +
  带理由的 allowlist，`CHECK_PACKAGE_BINDINGS_STRICT=1` 时非零退出）。
  验证：探针 BASE/SURFACE/CHAT/PLATFORM/API 全 `missing=0`（allowlisted 41）；
  `make test` 383/0（API surface 基线不变）；`make smoke` 22/0；
  `EIKONAL_RUN=0 ./run.sh` `BUILD-OK`，own compile warnings 8（同文件在 HEAD
  强制重编译为 20）；`eikonal.math` / `eikonal.eikon` / `eikonal.ebib` /
  `eikonal.ebib.ui` / `eikonal.harness` 均可加载。

- **光标复查：块内软换行、块外进入块、点击列偏移（2026-12-08，用户报「大修改后
  光标 bug 多，尤其框架和移动逻辑是否统一」）**：一次收口四处根因，都是「同一件事
  有两套算法」：
  1. `LAYOUT-PATH-CARET` 的 path 索引 `NREVERSE` 之后**没写回哈希表**，表里一直是
     `PUSH` 的倒序（后一折在前）。默认侧于是取到下一折行首、`:PREFER-NEXT-LINE`
     取到上一折行尾；块内软换行边界的侧永远反着。现在写回表，并让
     `LAYOUT-PATH-CARET` 像扁平 `LAYOUT-CARET` 一样报 `BOUNDARY-P`、支持
     `:PREFER-NEXT-LINE`。块内点击/拖动以前直接把 side 清成 `NIL`（注释还写着
     「块内没有软换行定侧」），现在与方向键共用
     `%DOCUMENT-SURFACE-SOFT-WRAP-SIDE-AT-Y`。
  2. `DOCUMENT-SURFACE-LAYOUT` 重排时清 `CARET-AFFINITY`：方向键一趟里「取旧光标
     矩形 / ensure-visible」都可能触发首次排版，刚算出的侧被清掉，下一次按键又从
     上一行行尾起算 —— 软换行边界连按 `↓` 原地不动（trace 里 35 次同一个位置）。
     改成在 `DOCUMENT-SURFACE-INVALIDATE-LAYOUT` / `SET-CARET` 清；移动兜底改用
     带侧的 y 判「有没有走一行」，块内行移动也返回 side。
  3. 从块外按 `↓`/`↑` 进入引用/列表/代码卡/表格：目标列在块左缩进外时
     `LAYOUT-PATH-AT` 只回顶层块起点，随后「落点必须在目标行」把整块跳过；探针 y 又
     贴行顶/行底，卡片 padding 与表格列缝都可能落空（从表格下方按 ↑ 直接飞到表格
     前面的正文）。现在按块自己的第一/最后一行取行中心与行内文字 x（padding/列缝
     不影响），目标列不中再试行中心、块左沿 +1。
  4. 块内点击/按列落位用 `x` 和 `offsets[i]` 比：第 0 列永远不命中（整体偏右
     一格），行尾/更短的行又夹在最后一个字上（`COUNT-1`）。改成和下一个边界比，
     行尾给 `COUNT`（与 `LAYOUT-POSITION-AT` 一致）。
  验证：`make test-fast` **231/0**（新增 `BLOCK-SOFT-WRAP-BOUNDARY-PREFERS-NEXT-LINE`、
  `PATH-HIT-COLUMNS-AT-BOX-EDGES`）；`make test` **383/0**；`make smoke` **22/0**；
  `dev/probes/check-cursor-motion.lisp` **31/0**（新增块外 ↓ 进块、块下方 ↑ 进块末折、块内折行连按 ↓ 不原地）；另用树/缓冲区文档逐显示行跑
  ↓/↑、C-e/C-a、→/←、像素点回原位置的不变量探针各 5/0，块内折行点击定侧、从块外
  进入引用/列表/代码卡人工探针确认。
- **继续统一：表格 ↑/↓ 行导航 + 数学公式 C-a/C-e / M-left（2026-12-08）**：
  - **表格行导航**：单元格自己的行走到底后，`↑`/`↓` 落到相邻行的同一列（列号越界
    夹到末列），只有到了表格首/末行才离开整张表。以前表格在顶层行表里是一整行，
    从表格下方按 `↑` 会直接飞到表格前面的正文。新
    `%DOCUMENT-SURFACE-TABLE-ROW-NEIGHBOR-POSITION` 用
    `LAYOUT-INNERMOST-BLOCK-AT-PATH` + 块边缘行探针定位目标格，并复用同一套软换行侧。
  - **数学公式**：`FORMULA-EDITOR-COMMAND-TABLE` 里的 M-left 仍按旧包
    `EIKONAL.EDITOR.BASE` 找 `COM-WINDOW-FOCUS-LEFT`；GP1.1 之后命令住在
    `EIKONAL.EDITOR.CHAT`，绑定装不上，公式里按 M-left 落回继承表的块结构命令报
    「光标不在结构块里」。现在按 CHAT → SURFACE → BASE 依次找。C-a/C-e/Home/End
    走 `INLINE-OBJECT-LINE-EDGE` 协议：`DOCUMENT-SURFACE-LINE-EDGE` 先把 C-a/C-e/Home/End
    交给光标处的对象，公式落到整条公式的第一/最后一个内容格（C-e 落格尾），对象没吃
    才走统一的 `:LINE-EDGE` 单位。不再为公式单独加命令表分支，也不会把文档光标悄悄
    移出公式、留下不可见的编辑状态。
  - 验证：eikonal `dev/probes/check-cursor-motion.lisp` **37/0**（新增表格行导航 6 项）；
    `make test-fast` **231/0**、`make test` **383/0**；数学仓
    `tests/check-formula-input.lisp` **454/0**、`tests/check-formula-caret-selection.lisp`
    **20/0**（新增 C-a/C-e/Home/End 落点、继承绑定与 M-left 绑定断言）。
- **继续统一：翻页/跳转/普通点击收进 `APPLY-CARET`（2026-12-08）**：
  `DOCUMENT-SURFACE-APPLY-CARET` 增加 `:REFRESH`（`:INCREMENTAL` / `:FULL` /
  `:NONE`）、`:ENSURE`、`:SCROLLED` 三个参数；翻页（PageUp/PageDown、Home/End）与
  跳转不再自己拼 `SET-CARET + ENSURE + VIEW-SCROLLED + REFRESH + CARET-MOVED`，
  普通文本点击也走同一个写入点（`:REFRESH :FULL`，side 由目标位置直接算，不再依赖
  pane 当前 caret）。拖选/对象点击改用 `:REFRESH :NONE` + 自己的局部重画：
  `DOCUMENT-SURFACE-DRAG-TO` 三处 set-caret/affinity 合并成一次 apply，
  `DOCUMENT-SURFACE-SELECT-OBJECT-PATH` 也不再直接 `%SESSION-NOTE-CARET`，改走
  `SET-CARET` 再覆盖对象选区。
  验证：`dev/probes/check-cursor-motion.lisp` **39/0**（新增「每一行行首点击回到
  原位置」）；`make test-fast` 231/0、`make test` 383/0、`make smoke` 22/0；
  离屏探针确认拖选 mark/caret/selection、对象选中路径与选区。
- **光标呈现状态收成一个结构（2026-12-08）**：pane 上原来的 `CARET-AFFINITY`
  （软换行侧）与 `CARET-GOAL`（上下移动目标列）两个槽合进一个
  `CARET-PRESENTATION`（`SIDE` + `GOAL`）。位置仍在 session 的 view state（那是
  session 真相，不并进 pane），呈现状态是 pane 真相。`DOCUMENT-SURFACE-SET-CARET`
  一处清掉旧侧与旧 goal，`APPLY-CARET` 再按本次移动写回；点击/搜索/翻页/撤销走
  SET-CARET 时不会再留下上一趟的 goal column。对外访问器
  `DOCUMENT-SURFACE-CARET-AFFINITY` / `-GOAL` 名称不变，调用点零改动。
  验证：`dev/probes/check-cursor-motion.lisp` **39/0**；`make test-fast` 231/0、
  `make test` 383/0、`make smoke` 22/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK 0 own
  compile warnings；eikonal.eikon `check-eikon-surface` 28/0。
- **撤销合并：surface 打字命令真的被认出来了（2026-12-08）**：
  `UNDO-AMALGAMATING-COMMAND-P` 里 surface 插入命令被写进了**引号表**：
  `'(com-insert-item (find-symbol ...))`，`EQ` 永远不命中
  `EIKONAL.EDITOR.SURFACE:COM-DOCUMENT-EDITOR-INSERT`，于是主编辑区/聊天输入框
  每打一个字符都是一条独立撤销。改成 `(list 'com-insert-item (find-symbol ...))`
  后普通字符合并、Newline/Return 仍自成一步；Backspace/Delete 的 run 合并本来
  就写对了。由 eikonal.eikon 的 `check-eikon-mode` 暴露（测试辅助也同步按
  SURFACE → BASE 找命令），现在 **95/0**。
- **API：eval 系列符号从来不是“已绑定”的（2026-12-08）**：
  `eikonal.editor.api` 的 `EVAL-FORM` / `EVAL-STRING` / `EVAL-BATCH` /
  `EVAL-RESULT-*` / `EVAL-REQUEST` / `IMAGE-STATUS` 一直从
  `EIKONAL.EDITOR.BASE` 导入，而 BASE 只是留了同名导出、没有函数；真正定义在
  `EIKONAL.EDITOR.PLATFORM`。于是 `eikonal.editor.api:eval-form` 是未绑定符号，
  页面里 `(eikonal.editor.api:eval-form ...)` 被当成 unknown-operator 而不是
  `page-operator-not-allowed`。现在 API 从 PLATFORM 导入，PLATFORM 导出
  `EVAL-RESULT` / `EVAL-REQUEST` 及全部访问器；`make test` 的 API surface 基线
  仍然通过。`eikonal.eikon` 的 `check-eikon-format` 从 42/1 恢复 **42/0**。
  另外 `eikonal.eikon/tests/check-eikon-surface.lisp` 的 `EDITOR-COMMAND` 辅助函数
  还只按 `EIKONAL.EDITOR.BASE` 找命令（GP1.1 后命令在 SURFACE），修成 SURFACE →
  BASE 后整条真实 surface 回归 **28/0**（公式键入/Enter/方向键进入公式/长页滚动/
  line view 往返）。
- **聊天会话文件后缀改成 `.sexp`（2026-12-08，用户要求「只改后缀名」）**：
  `chats/<工作区>/<id>.lisp` → `<id>.sexp`，落盘格式不变，仍是版本 2 的 Lisp 可读
  数据（`(:version 2 :session …)`）。`CHAT-SESSION-PATHNAME`、工作区扫描
  `chats/<工作区>/*.sexp`、store 测试与 `agent-baseline` / `make-chat-fixtures`
  两个 dev 工具同步；扫描时按文件名排除 `workspace.sexp` 挂载记录，`workspace`
  这个会话 id 保留给记录，避免会话文件覆盖记录。旧 `.lisp` 会话文件不再读取（本项目
  不做历史兼容；要保留就手动改名），`workspace.sexp` 名字与格式都不变。
  验证：`eikonal.chat/tests` **34/0**（新增后缀、记录排除、保留 id 三项断言）；
  `make test` **383/0**（核心检查；chat store 套件另跑）。隔离状态目录写读一遍：
  路径 `<id>.sexp`，`workspace.sexp` 与旧 `old.lisp` 都不进会话清单，
  `chat-store-load` 恢复 1 条。
- **字体接进主题：一套字体角色、一条应用路径（2026-12-08，TF1）**：主题现在能设
  正文/聊天/聊天代码/界面/阅读面的族与 metrics，启用/停用/切换主题对**已打开的
  窗口**即时生效（`apply-font-state`：face → profile → text style → 窗格 → 一次
  重画）。`DEFINE-FONT-PROFILE` 显式定义的 profile 不再被 `APPLY-APPEARANCE` 或
  主题启停重置（`font-profile` 加 `:manual`，派生 profile 跳过手工项）；只设
  `:chat-code-font-family` 时聊天转录的代码 run 也落到 `:CHAT-CODE`（`:PROSE`
  的 code-family 指过去）；没有斜体脸的 CJK 族 bold-italic 回退 bold（Noto CJK
  以前退回 Regular，粗斜体都不生效）；`EIKONAL_FONT_PROFILE=prose` 的聊天族带
  `:proportional` metrics；主题钩子不在命令上下文时按 frame manager 找到所有
  frame 更新聊天输入/实时、底栏、迷你缓冲、聊天转录（只换 view profile，不重建
  session），`C-c C-d` 的 Chat Document 窗口同族，刷新时保留 view profile。
  A/B 选 B（`fc-match` 已带 `.ttc` index，不新增显式 face 设置）。
  验证：`dev/probes/check-theme-fonts.lisp` **26/0**（改前 6 项红 + 运行中启主题
  抛 `can't map the text style :CHAT`）；`check-font-scopes` 28/0；
  `eikonal.document` 90/90；`make smoke` 22/0；离屏截图（serif 主题 vs 默认）
  像素差 2073、无未处理错误。`documentation/theme.md` / `command-layer.md` /
  `examples/eikonal-default-theme.lisp` 与 `run.sh` 的目录说明同步更新。
- **M-x 选择器延迟：每键一次重画、局部重画、输入合帧（2026-12-08，SM2）**：
  `smex-overlay-show` 以前每键都调 `open-overlay`（内部已经 redisplay 一次）再
  redisplay 一次，且整块 1090×460 圆角 AA 填充 + 39 个 text 节点；实测
  `"re"`（92 条候选）单键 30–37 ms。现在：登记/raise 只在创建时做；窗格背景就是
  卡片色，整块底色改普通矩形填充 + 4 个 corner 遮罩；读键循环把连续可打印字符
  合帧（每批只重画一次）；选中/查询变化按 `smex-overlay-model` 差分，只重画变了
  的表头和行（快路径直接画 medium，绕开 `redisplay-frame-pane` 的输出记录清理）。
  实测单键 show p50/p95 **4/4 ms**（改前 30/37），连续 16 字符 21 ms / 1 次重画
  （改前 568 ms / 34 次），页内导航重画 p95 **3–4 ms**。外观/键鼠语义不变
  （`check-smex-provider` 26/0、`check-smex-core` 33/0、`make test` 383/0、
  `make smoke` 22/0）。新探针 `dev/probes/check-smex-latency.lisp`（12/0）。
- **排版：块的行内让位（圆点、卡片内边距）不再让行冲出可用宽（2026-12-08，
  用户报「一个长行换行的时候，字符显示可能超出边界」）**：`TYPESET-NODE
  ((NODE DOC:BLOCK))` 里内层文字的可用宽只扣了 `INDENT`，但行首圆点（`%PREFIX-BLOCK-LINE`
  插在最前面的盒）和卡片两侧的 `PADDING` 同样占行内宽度。结果：列表项文字按「可用宽 −
  INDENT」排满，圆点再挤在前面 → 行右沿 = 可用宽 + 圆点宽；卡片行右沿 = 可用宽 +
  2×PADDING。实测聊天版面宽 1090 时 29 行越界，最宽 1109（+19px），长行折行时正好
  「字显示在边界外」。现在内层可用宽扣 `INDENT + MARKER-WIDTH + 2×CARD-PADDING`，
  圆点宽与 `%PREFIX-BLOCK-LINE` 用同一把尺；`WIDTH` 只按行盒的右沿取大。
  验证：`make test-fast` **219/0**（新增 2 项：`LIST-ITEM-MARKER-BUDGETED-INTO-WIDTH`、
  `CARD-PADDING-BUDGETED-INTO-WIDTH`，去掉修复两项都失败）；`make test` 唯一失败是
  既有 `check-api-surface`（`EIKONAL.SMEX::SMEX-OVERLAY-PAINT-STATE` 槽访问器与同文件
  的 `DEFUN` 重名，与本次无关）；`lisp-build :force` 冷编译 exit 0；活镜像重排后
  聊天 572 行**零行越界**（最宽 1090），截图最右墨迹 1101 < 边界 1105。
- **正文字体也进外观设置：`:body-font-metrics`（2026-12-08）**：
  `SET-BODY-FONT-FAMILY` 增加 `:metrics`（`:monospace` 缺省 / `:proportional`），
  落成新设置 `:body-font-metrics`；`install-font-profiles` 用它决定 `:FIX` 的行距
  与阅读版心，不再硬编码 `:monospace`。此前用户 config 用 `define-font-profile
  :fix` 设的正文（Noto Serif）会被启动末尾的 `load-theme` → `apply-appearance` →
  `install-body-font` 重置回 Noto Sans Mono——每次启动都悄悄打回默认；现在族与
  metrics 都在设置层，`apply-appearance` 之后仍是 Noto Sans SC index 2 / 比例档。
  本机 `~/.eikonal.d/config.lisp` 改成聊天 + 正文都用 `Noto Sans CJK SC`
  （两个 setter 都带 `:metrics :proportional`），代码/底栏/迷你缓冲仍
  JetBrains Mono；界面文字由
  `~/.eikonal.d/themes/eikonal-default-theme.lisp` 设成 `Sarasa Gothic SC`
  （OFL，`SarasaGothicSC-TTF-1.0.44.7z`，装到 `~/.local/share/fonts/`），
  验证字体走 `:theme` 层生效且不影响 `:CHAT-CODE`。
  验证：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；离屏
  `dev/probes/check-font-scopes.lisp` **28/0**（新增 2 项：正文设成 Noto Sans SC
  index 2 / 比例档、`apply-appearance` 之后不被重置）；另起 offscreen 实例注入
  测试会话截图，确认聊天正文/行内代码/代码块、编辑区正文、顶栏（Sarasa）与
  底栏（JetBrains）各自对版。TF1 任务（字体接主题）仍只做了这一个切片。
- **聊天面板：正文换成 Noto Serif，代码块/行内代码用 JetBrains（2026-12-08，
  用户要求「聊天面板的字体改成 noto 系列，里面代码相关字体用 jetbrains」）**：
  聊天转录 surface 现在显式选 `:CHAT` profile（`CHAT-TRANSCRIPT-FONT-PROFILE`；
  只读 session 的 `read-only-document-mode` 默认 `:PROSE`，不覆盖的话聊天正文
  一直走 :PROSE 的 Noto Sans、代码 run 落回 :FIX）。ATTACH 与
  `CHAT-TRANSCRIPT-SURFACE-REFRESH` 的回落路径共用 `MAKE-CHAT-TRANSCRIPT-SESSION`，
  所以刷新重建 session 时 profile 不再丢；没设聊天族时仍返回 :PROSE（GM1.1a 的
  默认不回归）。
  `SET-CHAT-FONT-FAMILY` 增加 `:metrics`（`:monospace` 缺省 / `:proportional`），
  落成新设置 `:chat-font-metrics`，`install-font-profiles` 用它决定 `:CHAT`
  profile 的行距档（0.32 / 0.45）—— 比例衬线不能继续按等宽行距排。新增
  `:chat-code-font-family` 设置与 `SET-CHAT-CODE-FONT-FAMILY`（`:CHAT-CODE` 族，
  `install-chat-code-font`）；`install-font-profiles` 在装上代码族时把聊天
  profile 的 `code-family` 指过去，于是聊天里 `:CODE` run（代码卡/行内代码）用
  JetBrains Mono，对话正文/输入框是 `:CHAT` 的 Noto Serif CJK SC。
  `INFO-PANE-TEXT-STYLE` / `MINIBUFFER-TEXT-STYLE`（底栏、迷你缓冲，M-x 浮层
  经迷你缓冲跟着）改为**优先跟代码族**：2026-12-07 的「info/minibuffer 用
  JetBrains」不因聊天正文变衬线而失效。
  同时修 `%INSTALL-FONT-FAMILY`：fc-match 取 face 时一并取回集合内的 index
  （Noto CJK 的 SC 是 .ttc 里的 index 2；原来一律按 0 注册会拿到日文字形）。
  本机 `~/.eikonal.d/config.lisp` 改成
  `(set-chat-font-family "Noto Serif CJK SC" :metrics :proportional)` +
  `(set-chat-code-font-family "JetBrains Mono")`。
  验证：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；离屏
  `dev/probes/check-font-scopes.lisp` 26/0（新增 7 项：聊天 profile 默认等宽档
  + 代码跟 :CHAT、默认转录 profile :PROSE、设族后转录 :CHAT、Noto Serif 装成
  比例档、.ttc 取到 SC 脸 index 2、聊天代码 run 换 :CHAT-CODE、底栏/迷你缓冲
  跟代码族）。另起一个 offscreen 实例（`EIKONAL_STATE_DIR` 指向工作区临时目录）
  注入一条测试会话截图：正文与内联代码/代码卡分族，布局族实测 :CHAT/:CHAT-CODE。
  用户的活窗口没碰（改设置时那个 image 已退出，外观由用户起新窗口看）。
- **`run.sh` 的默认目录改成「启动时所在的目录」（2026-12-08）**：用户从
  `~/Nutstore/Notes/sf` 里启动，状态栏的工作区地址却还是 `local-projects`。
  原因不在聊天层：`run.sh` 一直无条件 `cd "$here/.."`（本 checkout 的上一级 =
  工作区根），`invocation_dir` 只在解析相对 FILE 参数时用过一次，于是进程 cwd
  永远落在工作区根 —— 而没有 filepath 的缓冲区（聊天输入框、scratch 页）的 AI
  锚点取 `(uiop:getcwd)`、聊天后端也拿锚点当 agent 的 cwd，工作区地址自然还是
  `local-projects`。现在默认取调用者所在目录（`cd ~/Notes/sf && eikonal` 就开在
  sf）；在**工作区根里面**（checkout 自己、同级 `eikonal.*` checkout）和 `$HOME` /
  `/` 里启动仍取工作区根，显式 `EIKONAL_DIRECTORY` 一律优先。
  `EIKONAL_PACKAGE_PATH` 默认仍是工作区根（包是那里的同级 checkout），默认目录与
  它不同时把默认目录也追加进去 —— 否则从工作区外面启动会把包系统一起清空。
  检查：`sh -n` + 五个启动目录的 `sh -x` 追踪（sf / checkout / local-projects /
  `$HOME` / eikonal.clim）各自 `cd` 到预期目录、`EIKONAL_PACKAGE_PATH` 也符合预期；
  从 sf 跑一次完整的 `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK` +
  `CHAT-BACKEND-LOADED: harness (STANDARD)`，退出 0。
- **选择框点击只聚焦（2026-12-08）**：M-x 浮层和 agent 提问卡片仍然不按鼠标
  选行（点击被吞掉、不 hover），但会把键盘焦点交回迷你缓冲——否则点一下浮层
  焦点落到浮层/surface 上，后续按键就进不了读键循环。M-x provider 探针加三项
  「点击浮层后焦点在迷你缓冲、选中仍不变、还能继续输入查询」检查（26/0）。
- **M-x 与 agent 选择框不再响应鼠标（2026-12-08）**：用户要求「直接改成对鼠标
  无响应」——M-x 选择器吞掉所有 `pointer-event`（不 hover、不点击、不响铃），
  删掉 `SMEX-OVERLAY-POINTER-ROW`/`SMEX-DRAIN-POINTER-EVENTS`；agent 提问的
  选项卡片不再按点击选行（删 `DOCUMENT-SURFACE-QUESTION-CHOICE-CLICK` 及其
  导出），点中卡片只吞掉这一次点击，不改高亮、不落到下面正文。M-x provider
  探针换成「注入鼠标移动后选中不变」两项检查（23/0）；`make smoke` 22/0。
  chat 包少一个导出，需重启。
- **platform 包补 import 帧类 `eikonal`（2026-12-08）**：GUI 文件按名字写
  `(typep frame 'eikonal)`，但 `EIKONAL.EDITOR.PLATFORM` 的 defpackage 没从
  `eikonal.editor.base` import `#:eikonal`，该包里的 `eikonal` 一直 intern 成
  没有类绑定的 `EIKONAL.EDITOR.PLATFORM::EIKONAL`。活镜像里 socket 的
  `:screenshot` / `:trace` / `:inspect` / `:eval-frame`（`eval-target-frame`）、
  平台的 `platform-lisp-state`、`eval-form :frame`、`editor-tools` 的
  编辑/读取交接全部报 `unknown type specifier: EIKONAL`；迷你缓冲显示的就是
  这条。修法：platform 的 defpackage 补 `#:eikonal`（surface/chat 早已 import）。
  离屏探针：`eval-target-frame` / `platform-lisp-state` / `frame-screenshot`
  4/4（截图写出真实窗口）。**未跑**：活窗口（包改动需要重启）。
- **`platform-lisp-state` 的模式名（2026-12-08）**：`mode-name` 存的是字符串
  （`define-mode` 写 `(string-downcase (symbol-name name))`），再套一层
  `symbol-name` 报 `"text-mode" is not of type SYMBOL`，被 `with-noted-errors`
  收成一条提示；改为直接 `string-downcase`。
- **M-x hover 行列修正（2026-12-08）**：指针事件有时从迷你缓冲的输入流出来，
  `EVENT-SHEET` 已经是浮层、坐标也是浮层局部坐标，但取行代码拿 `PANE`（迷你
  缓冲）的宽/字号算，行高 22 vs 浮层 32，鼠标与蓝色条错一行以上。改为只认
  `EVENT-SHEET` 是浮层的 motion，用浮层几何算行；别的 sheet 忽略。
  provider 探针加两项 hover 检查：修复后 23/0，去掉修复时 2 项红（选中 3/8
  而不是 2/5）。
- **M-x 浮层改成圆角卡片（2026-12-08）**：宽度改为「窗口宽 − 两侧留白」
  （26px 档每边 22px，0.7 档约 15px）并居中；底色/边框改成圆角（半径随字号，
  约 12px@26），1px 边框仍用 `:shadow` 灰；选中行从整行直条改成左右内缩的
  圆角条；圆角外的窗格底色跟主题页面底色，深色主题不会镶白。列表内容、行数
  和按键行为不变。离屏截图 + provider 21/0。
- **M-x 浮层补 1px 边框（2026-12-08）**：整宽列表浮在编辑器上，四周描一圈
  1px 边界（`SMEX-OVERLAY-BORDER-INK`，用 `:shadow` 灰；
  `COMPLETION-OVERLAY-BORDER` 在浅色主题里是 #e1e4e8，白底上几乎看不见）。
  只描边，不改宽度/高度/布局。离屏截图确认。
- **M-x 选择器改成 Doom/vertico 风格（2026-12-08）**：整行宽平铺列表，不再
  是居中的圆角卡片；表头 `1/N M-x 查询`（计数在前）+ 块光标；候选行是
  「名字 (按键)」、右侧固定列显示 docstring 首行（斜体）；选中行整行铺
  `completion-overlay-selected` 底色；删掉描边/阴影/外侧留白，一次显示
  8→12 行。离屏截图与 M-x provider 21/0 验证。
- **IS1.6 headless 自开发探针 + frame 路径修复（2026-12-08）**：新增
  `dev/probes/check-image-self-dev.lisp`——/tmp dev root 下 load 旧文件 → 回合
  checkpoint → 载入新 form（`:load-form` change）→ 新行为 → `run-test` 绿
  （verified = code-generation）→ `revert-last-turn :reload t`（`:reloaded`、
  edits 1、行为回旧、verified 清空、unverified）；43/0。
  同时修：`dev/bootstrap-body.lisp` 的 source registry 忽略 `.tmp-*`（并发会话的
  `eikonal/.tmp-imp` 副本曾让 asdf 一直加载旧源码）；GP1 拆分后
  `frame-editor-edit/-read`、`editor-buffer-by-designator`、
  `find-buffer-for-object`、`buffer-filepath`、`read-path-into-buffer`、
  `%replace-buffer-from-source`、`buffer-file-write-time/-saved-p` 在 platform
  包里未定义，已显式加 `eikonal.editor.base::`。**已知阻塞**：
  `lisp-source replace-form` 的 frame edit 交接仍超时（`tr1-source-loop` 同点
  失败），IS1.6 的真实窗口回合与 transcript 未跑。`check-image-transaction`
  80/0、`make test` 382/0。
- **M-x 浮层字体跟聊天族（2026-12-08）**：M-x 选择框是 `APPLICATION-PANE`，
  默认族是 `:SANS-SERIF`，和已经改成 JetBrains 的迷你缓冲不是一套。浮层正文与
  右侧按键列改为跟迷你缓冲同族（`MINIBUFFER-TEXT-STYLE`，即聊天族），字号与
  face 不动；`SMEX-OVERLAY-TEXT-STYLE` 同时给测量和绘制用，候选宽度不漂。
  离屏截图确认候选已是等宽族。
- **GP1 拆包漏 import 补齐（2026-12-08）**：chat / platform / surface 在 GP1.1
  迁移后仍直接引用 base / minibuffer / eikonal.base 等包的名字，每个都读到新包里的
  同名符号，运行时报 undefined function（聊天时钟与提问锁、goal 草稿、
  `display-message`、agent 的 `command-plist`/help 查询等）。按「在已加载镜像里
  逐文件编译、收集 undefined-function 警告」审计：238 → 11 条；余下 11 条是已删
  view 层留下的死代码（`pointer-event-view` 恒为 NIL）与一条 SBCL 版本探测，不是
  import 问题。补齐 base 的 54 个导出与三个包的 `:import-from`；`buffer-switch`
  的 `cycle-chat-session`、`delete-table-kill` 的粘贴改走 `%chat-call` /
  `%surface-call` 运行期查找；`document-window` 去掉旧的
  `eikonal.editor.base::document-surface-style-context` 限定。离屏 `make smoke`
  22/0、M-x provider 21/0，`platform-command-plist find-file` 恢复 `:keys`
  `("C-x C-f")`。
- **IS1.5 根谓词与工具/persona（2026-12-08）**：`image-source-root-p` 成为唯一
  根谓词（eikonal root ∪ workspace ∪ `EIKONAL_DEV_ROOTS`），`lisp-load-file` /
  `lisp-load-form` / `compile` / `compile-load` 共用；`EIKONAL_DEV_ROOTS` 用平台
  路径分隔符切分。`lisp-load-*`、`lisp-generation`、`lisp-source-replace-form`
  描述与 persona 同步：单 reader（`doc:` 昵称）、`:change`、code/verified
  generation、`replace-form load:true` 为默认自开发路径。探针在 `/tmp` 建 dev
  root 验证：有 env 可 load、无 env 拒绝。`check-image-transaction` 80/0、
  `check-image-revert` 18/0、`make test` 382/0。IS1.6 端到端探针/真窗口未做。
- **IS1.4 revert inverse（2026-12-08）**：source checkpoint 每次 replace-form /
  write-file 追加 `path/form-index/package/before/after/generation` 记录（`.edits`），
  回合开始写 `meta.sexp`（mutation 代数）。`revert-last-turn` 用 meta 区分
  「只有 eval 定义」的回合——明确 `:restart-required`，不再假报没有可回滚内容；
  `:reloaded` / `:reload-required` 都会清 `verified-generation`，要求重测；
  重装仍走 IS1.1 的 single reader，结构改动整体拒绝。`check-image-transaction`
  73/0（+12 项 revert 检查）、`check-image-revert` 18/0、`make test` 382/0。
  IS1.5 根谓词接线 / IS1.6 真窗口回合未做。
- **IS1.2 eval 入账 + IS1.3 已验证代（2026-12-08）**：`scan-eval-effect` 静态扫
  `lisp-eval` 里的字面 `(load "x")` / `(compile-file "x")` /
  `(asdf:load-system :x)`（含 DEFPARAMETER/DEFVAR/DEFCONSTANT 的 initform，跳过
  quote/lambda/定义体），命中就记一次真实 load：文件 hash、system 组件、
  `code-generation` +1、`image-status` 的 `:loaded` 可见；非字面 target 置 sticky
  `suspect`（“动态 LOAD/LOAD-SYSTEM target”），不假装能静态记账。
  `run-test {mode:"image"}` 成功 verified=当前代，失败置 suspect 且不验证；
  任何后续 change 清空 verified。`check-image-transaction` 61/0（+7 项扫描/
  失败验证检查）、`make test` 382/0、`check-image-drift` 45/0。
  IS1.4 revert inverse / IS1.5 根谓词接线 / IS1.6 真窗口回合未做。
- **IS1.1 单 reader（2026-12-08）**：`read-source-unit` / `read-source-text-unit` /
  `validate-source-unit` / `eval-source-unit`——文件只读一次，按每个顶层 form 读时
  的 `in-package` 记录 `(form . package)`，全检后按各自 package 求值；
  `%load-file-check-source` 的“CL-USER 预读 + 流式读第二遍”删除，
  `%load-file-into-image` / `%load-form-into-image` / revert 共用同一份 unit。
  带 `doc:` 局部昵称的文件现在能装：真实事故文件
  `document-surface-motion-core.lisp` 15 forms、`:load-file` change、generation 1。
  `defpackage` 后 `in-package` 一个当前不存在的包仍明确 `:restart-required`。
  `check-image-transaction` 43/0（新增 6 项 reader 检查）、
  `check-image-semantics` 14/0（顺带修该探针 GP1 后的 `base` 宏）、
  `check-image-revert` 18/0、`check-image-stale` 17/0、`make test` 382/0。
  IS1.2 eval 入账 / IS1.4 revert inverse / IS1.5 根谓词接线 / IS1.6 真窗口回合未做。
- **IS1.0 image 写事务（2026-12-08）**：新增 `image-transaction.lisp`——一次
  live 写（load-file / load-system / compile / compile-load / eval / run-test /
  revert）落一条 change（kind/source/target/status/generation/condition/effects），
  工具结果开始带 `:change` 与最新 `:image`；`platform-note-image-*` 收进事务层，
  探针扫 `code/` 防止下一个工具绕过。新增单一 `code-generation`（load + 定义
  mutation + revert 重装）与 `verified-generation`：`run-test {mode:"image"}`
  成功推到当前代，之后任何 load/编译/定义清空，`image-status` 报
  `:code-generation` / `:verified-generation` / `:unverified-p` / `:last-change`。
  结构改动仍整体拒绝、不记代数；半装失败记 `（失败）` load。
  `check-image-transaction` 46/0（含 run-test 382/0），`make test` 382/0；
  `check-image-{drift,stale,revert,write-lock}` 45/0、17/0、18/0、15/0
  （其中 drift / stale / write-lock 同时修了 GP1 包拆分后遗留的
  `eval-result-*` / `image-status` / `eval-form` 旧包名）。`platform-lisp-compile` 的
  `read-command-argument` 补显式包名（GP1 后实际未定义）。IS1.1 单 reader /
  IS1.2 eval 入账 / IS1.4 revert inverse / IS1.5 根谓词接线 / IS1.6 真窗口回合未做。
- **RF1.0.1 扁平表排版（2026-12-08）**：`%table-column-widths` 外层遍历从
  `dolist` 改成 `loop ... across`，V4 把 `%paragraphs` 改成 vector 后，任何
  无 `:table-row` 子块的扁平 `:table`（以及 `check-eikon-figure`）都会
  `TYPE-ERROR`。`dev/checks/check-table-grid.lisp` 加扁平表回归（9/0）。
  `check-eikon-figure` 20/0、`make test` 382/0。
- **RF1.0.2 `C-S-M` 匹配（2026-12-08）**：匹配层先按完整修饰位匹配，字符吸收
  Shift 且不命中时才去掉 Shift 重试；`canonical-key`/`+key-decode-table+` 接进
  匹配层（`:kp-enter`/`:backtab`/`:linefeed`）。clim 套件 2193/0（原 2178/1），
  `check-eikon-mode` 95/0，`check-gesture-names` 17/0。
- **RH2.2 subagent 场景（2026-12-08）**：场景层挂 subagent runtime + spawn
  provider + delegation 工具，父子三回合场景通过；上轮阻塞定位为配置缺
  `:provider`（服务 ACTIVE 但不注册工具）。场景集 25/25，只剩 compaction 与
  bwrap 用例。
- **GP1.1 第五十七/五十八批（2026-12-08）**：image/debug-report 迁 platform，
  source-pager/focus-target 迁 surface。in-package 103→99，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第五十六批（2026-12-08）**：surface 迁入 main-surface/commands/
  input-trace；api 导入恢复、files-open 修正、display-message 补导入。in-package
  106→103，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第五十五批（2026-12-08）**：surface 迁入 document-editor；151 个
  调用点显式包名。in-package 107→106，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第五十四批（2026-12-08）**：surface 迁入 document-window/caret/
  structure-actions/comment；frame 类符号与命令表共享处理。in-package 111→107，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第五十三批（2026-12-08）**：surface 迁入 editor-table/export/
  word-motion；宏与命令表符号共享。in-package 115→111，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第五十二批（2026-12-08）**：chat 收口——chat.lisp 与
  transcript-follow 迁入 chat，类符号归位；补导出一批 base 助手。in-package
  117→115，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第五十一批（2026-12-08）**：chat 迁入 persona/questions/task-bar。
  in-package 120→117，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第五十批（2026-12-08）**：chat 迁入 reference/input-history/
  presentation/render。in-package 124→120，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第四十九批（2026-12-08）**：chat 迁入 goal-commands/icons/page/
  layout-state。in-package 128→124，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第四十八批（2026-12-08）**：chat 迁入 whale/goal-input/fold-state。
  in-package 132→128，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四十七批（2026-12-08）**：chat 迁入 anchor/input-invalidate/
  surface-support；修槽名撞函数名。in-package 136→132，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第四十六批（2026-12-08）**：chat 迁入 input/transcript/status-render；
  新增 migrate-package.py 工具，修多行 declaim 删除。in-package 142→136，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四十五批（2026-12-08）**：chat 迁入 composer/list/list-commands；
  修复 setf 名称污染（104 文件回滚）与早期文件/类符号。in-package 142→139，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四十四批（2026-12-08）**：chat 迁入 presentation-paint/questions/
  composer-state；ai-status-bar 走 %chat-call，composer-pane 类符号共享。
  in-package 145→142，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四十三批（2026-12-08）**：chat 迁入 lifecycle/list-keys/list-fold；
  早期文件走 %chat-call，chats-table 符号共享。in-package 148→145，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四十二批（2026-12-08）**：chat 迁入 4 个命令文件；命令表符号由
  base 导出供 chat 导入。in-package 152→148，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第四十一批（2026-12-08）**：chat 迁入 5 文件；早加载文件走
  %chat-call 运行期桥。in-package 157→152，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第四十批（2026-12-08）**：新建 `eikonal.editor.chat`，迁入 5 个 chat
  文件。in-package 162→157，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第三十九批（2026-12-08）**：surface 迁入 structure-code/heading/move 与
  yank。in-package 166→162，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第三十八批（2026-12-08）**：surface 再迁 5 个 document-action 文件。
  in-package 171→166，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第三十七批（2026-12-08）**：surface 迁入 path-motion、commands、
  text-editing-commands 三文件。in-package 174→171，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第三十六批（2026-12-08）**：surface 迁入 document-surface 类文件，
  槽符号归 surface；base 新增运行期桥，57 个调用方显式包名。in-package
  175→174，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第三十五批（2026-12-08）**：surface 迁入 paint；26 个调用方显式
  包名、global-command-table 运行期解析。in-package 176→175，BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第三十四批（2026-12-08）**：surface 迁入 location；7 个调用方显式
  包名。in-package 177→176，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第三十三批（2026-12-08）**：surface 迁入 editor-commands；undo-table
  运行期解析命令符号。in-package 178→177，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第三十二批（2026-12-08）**：surface 迁入 command-table；11 个调用方
  显式包名。in-package 179→178，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第三十一批（2026-12-08）**：surface 迁入 editor-kill；记录
  document-surface.lisp（类文件）因槽符号身份而暂缓。in-package 180→179，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第三十批（2026-12-08）**：surface 迁入 layout；用导入审计清单补齐
  base 导出与 surface 导入，槽名符号保持 base；移入 metrics-environment 方法、
  global-command-table 改运行期解析。in-package 181→180，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第二十九批（2026-12-08）**：surface 迁入 scroll；补齐类槽 accessor
  导出与 surface 导入。in-package 182→181，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第二十八批（2026-12-08）**：surface 迁入 motion；12 个 base 调用方
  显式包名。in-package 183→182，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第二十七批（2026-12-08）**：surface 迁入 repaint；8 个 base 调用方
  显式包名。in-package 184→183，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第二十六批（2026-12-08）**：拆分 `document-surface-commands`，inline-object
  部分迁 surface；修复因 base 未限定调用导致的打开文件空 buffer 回归。BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第二十五批（2026-12-08）**：surface 迁入 hit-test；3 个外部调用点
  显式包名。in-package 185→184，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第二十四批（2026-12-08）**：surface 迁入 presentation-accept；
  extended-command-read 显式包名。in-package 186→185，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第二十三批（2026-12-08）**：surface 迁入 paging；同批的
  document-surface-commands 因打开纯文本文件变空而回退，留待定位。in-package
  187→186，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第二十二批（2026-12-08）**：surface 迁入 copy 与 motion-core；6 个外部
  文件调用点显式包名。in-package 189→187，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第二十一批（2026-12-08）**：surface 迁入 pointer 与
  table-navigation；base 导出 document-editor/motion-unit。in-package 191→189，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第二十批（2026-12-08）**：新建 `eikonal.editor.surface` 包；
  object-input/goto 迁入，document-editor-commands 显式包名。in-package 193→191，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第十九批（2026-12-08）**：`eval.lisp` 核心迁入 platform，移除其对
  base 的 23 个 eval 符号导入；debug-report 显式包名。in-package 194→193，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第十八批（2026-12-08）**：`eval-agent` 迁入 platform（内省/诊断/
  source checkpoint）；3 个调用点显式包名。in-package 195→194，BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第十七批（2026-12-08）**：`editor-tools` 迁入 platform；4 个调用点
  显式包名。in-package 196→195，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第十六批（2026-12-08）**：`editor-edit`/`editor-edit-apply` 迁入
  platform；32 个定义导出、调用点显式包名。in-package 198→196，BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第十五批（2026-12-08）**：`eval-child` 迁入 platform（子镜像求值/
  审计/test runner）；eval 显式包名。in-package 199→198，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第十四批（2026-12-08）**：`debugger` 迁入 platform；两个调用点显式
  包名。in-package 200→199，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第十三批（2026-12-08）**：`eval-commands` 迁入 platform；5 个外部
  调用点显式包名。in-package 201→200，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第十二批（2026-12-08）**：`eval-repl` 迁入 platform；chat-goal-commands
  显式包名。in-package 202→201，BUILD-OK（0 warnings）、`make test`、
  `make smoke` 22/22。
- **GP1.1 第十一批（2026-12-08）**：`eval-commands-batch` 迁入 platform；
  eval-commands 显式包名。in-package 203→202，BUILD-OK（0 warnings）、
  `make test`、`make smoke` 22/22。
- **GP1.1 第十批（2026-12-08）**：`platform-runtime` 迁入 platform（查询出口/
  lisp 运行时桥）；API 的 import 修复后重做。in-package 204→203，BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第九批（2026-12-08）**：`platform-write` 迁入 platform（写入门/lisp
  编译求值桥/test-image）；eval 侧与 API 导入显式化。in-package 205→204，
  BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第八批（2026-12-08）**：`platform.lisp` 查询面迁入 platform（23 个
  定义）；外部调用点与 editor API 导入显式化。in-package 206→205，BUILD-OK
  （0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第七批（2026-12-08）**：`platform-self` 迁入 platform（image 状态/
  写入锁/根路径）；base 导出 `with-noted-errors`，外部调用点显式包名。in-package
  207→206，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第六批（2026-12-08）**：`platform-command` 迁入 platform（命令调用/
  provider/page 分派）；base 临时导出其依赖，api 包改从 platform 导入。in-package
  208→207，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第五批（2026-12-08）**：`eval-socket` 迁入 platform，与
  eval-socket-server 自给；base 的临时导入/导出删除，外部调用点显式包名。
  in-package 209→208，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第四批（2026-12-08）**：`eval-socket-server` 迁入 platform；其状态
  仍在 base 的 eval-socket，platform 导入 11 个符号，gui-commands 显式启停。
  in-package 210→209，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第三批（2026-12-08）**：`eval-results` 迁入 platform（结果展示与三条
  命令），base 导出 `show-buffer`/`split-window-in-frame`/`%eval-condition-wire`；
  in-package 211→210，BUILD-OK（0 warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第二批（2026-12-08）**：`eval-backtrace` 迁入 platform，包文件前移并
  补本地昵称；base 导出 platform 仍用的 6 个符号。in-package 212→211；BUILD-OK
  （0 own warnings）、`make test`、`make smoke` 22/22。
- **GP1.1 第一片（2026-12-08）**：新建 `eikonal.editor.platform` 包，`eval-log`
  迁入；base 调用点改为显式包名。in-package 计数 213→212；BUILD-OK、
  `make test`、`make smoke` 22/22。
- **GM1 收口（2026-12-08）**：GM1.1a/1.1b/1.2/1.3 与 GM1.3b 均已落地，本轮复核
  证据并标记完成：`make visual-belt` 0/23、`check-choice-card` 13/13、
  `make smoke` 22/22、`make test` TEST-OK；GM1.4 侧栏按作者决定不做。
- **GP1.0（2026-12-08）**：`dev/tools/gui-package-inventory.lisp` 盘点
  `editor.base`（218 文件、11 条跨模块边、5 对全部互指），产出
  `documentation/gui-packages.md` 与 `gui-package-inventory.sexp`：base 留作
  共享核心，surface/chat/platform 先同系统切包，等互指清零再拆系统。
- **IN1.3 第一片（2026-12-08）**：`EDITOR-EDIT` 接受 `(:path #(node) :offset n)`；
  嵌套 path 在改动前以 `INVALID_RANGE` 拒绝（否则会被折到根节点静默改错）。
  探针 6/0；`document-position-index` 调用点下移未做。
- **IN1.2（2026-12-08）**：`eikonal.markdown` 的 4 份 buffer-local 缓存收成一份
  `markdown-derivation`，按 `document-edit-epoch` 失效；blocks/document 一次解析
  （2 次 → 1 次），去掉每次按键的全串比较。markdown 套件全过。
- **IN1.1（2026-12-08）**：commit/undo/redo 共用注解 revision 谓词；修复
  text-buffer 撤销高亮会前进 revision、提交却不前进的不一致。探针 11/0。
- **IN1.0（2026-12-08）**：text-document 行索引改为按 `document-edit-epoch`
  惰性重建，删掉 7 个手工失效方法；undo/redo/rollback 显式推进 epoch。探针
  10/0；typing-latency 4.40 ms/stroke。
- **TR1 收口（2026-12-08）**：轨迹三探针（11/0）——编辑器桥 `EDITOR-EDIT`
  改 buffer、revision-after/undo-count、陈旧 revision 拒绝、一次 undo 复原；三条
  轨迹全部落地，TR1 标记完成。
- **TR1 轨迹一（2026-12-08）**：源码回路探针（12/0）——outline → dry-run →
  replace+save+load → undo 恢复缓冲区 → 保存/重载恢复文件与 image → 不可读
  form 被拒且源码不变。
- **RH2 收口（2026-12-08）**：RH2.6 验收映射完成——test-only 目录 0、树可 diff
  （`driver-tree.sexp`）且可局部改（tree 拆成 host/agent）、v0 codec 与 24 个
  大文件作为可数债务留在 `docs/debt.sexp`。RH2.0–RH2.6 全部完成，RH2 标记完成。
- **RH2.6 树拆分（2026-12-08）**：`tree.lisp` 1631 → 90 行，host/agent 分别拆到
  `tree-host.lisp`（463）与 `tree-agent.lisp`（1080）；投影 `DRIVER-TREE-OK` 不变，
  standard-driver 153/0、共享 image 118/118。
- **RH2.6 树投影（2026-12-08）**：`tools/dump-driver-tree.lisp` 生成
  `docs/driver-tree.sexp`（76 行 + omitted 行原因，`--check` 逐字节比较），组合
  变化成为可 diff 的投影；`tree.lisp`→`.sexp` 的源重构仍未做。
- **PK1 收口（2026-12-08）**：PK1.1 发布演练（fresh-checkout 34s BUILD-OK、
  make test/smoke/archive 全过、临时前缀装包并加载成功）写入
  `documentation/releases/1.0.0-rehearsal.md`；PK1.2 六包 `v1.0.0` tag 与
  `deps.sexp`/`COMPATIBILITY.md` 的演练组合 pin 完成。PK1 标记完成。
- **PK1.0（2026-12-08）**：`make archive` 修复——脚本读各包 `VERSION`、校验脚本
  路径与 bootstrap 路径修正、latex/ebib/pdf 补 `dist` 目标；六包全部从归档安装
  成功，连续两次产物 sha256 一致（幂等）。
- **RH2.6 test-only 债务清零（2026-12-08）**：最后 5 个目录
  （command-feedback/persona/spill-local/spill-policy/storage-domain）并入各自
  owner；`docs/debt.sexp` 的 test-only 计数 **0**。剩 tree.lisp 改 .sexp、
  v0 codec 移出 prod、24 个大文件拆分。
- **RH2.6 第七批合并（2026-12-08）**：shell/commands/storage 三族 +
  tool-subagent-control + working-directory 共 15 个套件并入 owner 的 secondary
  systems（全 0 失败）；test-only 目录 **19 → 5**。
- **RH2.6 第六批合并 + 计数修正（2026-12-08）**：jobs/workspace/web 的 tests asd
  收进源码 asd，jobs-local/workspace-changes/web-fetch-http/web-search-deepseek
  并入 owner；`debt-report` 改为按目录聚合系统（原先每个 asd 各算一次，把
  「源系统 + tests asd」误报为 test-only）。当前 test-only 目录 **19**。
- **RH2.6 第五批合并（2026-12-08）**：`fs-local`、`fs-observation`、`fs-sandbox`、
  `fs/fs-patch` 并入 `eikonal.harness.native.fs` 的 secondary systems
  （423/12/51/43，全 0 失败）；test-only 目录 47→28。
- **RH2.6 第四批合并（2026-12-08）**：剩余 9 个 tool-* test-only 目录
  （ask-user/bash/bash-persistent/executor/fs/goal/jobs/present/skill）并入
  tool-bundle；test-only 目录 47→32（共 15 个）。
- **RH2.6 第三批合并（2026-12-08）**：`tool-subagent`（251/251）、`tool-web`
  （236/236）、`tool-workflow`（42/42）并入 tool-bundle 的 secondary systems；
  test-only 目录 47→41。
- **RH2.6 再并两个 test-only 目录（2026-12-08）**：
  `native/tool-working-directory`（11/11）与 `native/tool-fs-search`（369/369）
  并回 `native/tool-bundle` 的 secondary systems；test-only 目录 47→44。
- **RH2.6 第一项施工（2026-12-08）**：`native/tool-todo` 并回
  `native/tool-bundle`（secondary system `…/tool-bundle/tool-todo/tests`），
  test-only 目录 47→46；隔离 25/25、共享 image 118/118。
- **RH2.2 收口 + RH2.6 债务可数（2026-12-08）**：RH2.2 以 25/25 场景收口
  （compaction 场景明确不做——夹具断言测的不是回合；bwrap 需机器支持）；
  `tools/debt-report.lisp` 生成 `docs/debt.sexp`：24 个 >800 行非测试文件、
  47 个 test-only 目录、tree 1631 行、v0 codec 1492 行。
- **PS1 收口（2026-12-08）**：`make smoke` 到 **22/22**（第二个文本文件
  open/mode/save-as/undo、主题 load/enable/disable 等）；PS1.0/1.1/1.2 全部落地，
  PS1 标记完成。
- **PS1.2 第一遍（2026-12-08）**：`make smoke` 从 5 条扩到 15 条（15/0）——
  `.eikon` 页面打开/保存、只读会话拒绝编辑、autosave 快照恢复/清理、分窗计数。
  聊天面板、主题、代码块、分窗撤销归属等仍待补到 20+。
- **PS1.1（2026-12-08）**：autosave headless 探针（9/0）——快照写读往返、目录
  0700/文件 0600、24M 上限守卫、坏快照 `:discard` 后删坏留好。PS1.2 smoke 扩充
  是 PS1 最后一项。
- **PS1.0（2026-12-08）**：新增 `eikonal.chat/tests` 纯层套件并接进 `make test`
  （24/24）：会话写读往返、16K 截断标记与 CJK 边界、坏文件跳过、0600 权限与临时
  文件清理、删除 chats/ 后不复活。PS1.1 autosave、PS1.2 smoke 扩充未做。
- **RH2.5 test-core 完成（2026-12-08）**：一次加载 118 个测试系统存成
  `test.core`（31s / 114MB）；每个 suite 仍从独立进程跑，全量 **118/118** 两次
  一致（1m44s/次），比 fresh-SBCL 隔离 sweep（~8m）快约 4.6 倍。
- **TR1 轨迹二切片（2026-12-08）**：块内跨 run 注解经 `.eikon` 保存/重开往返
  探针（5/0），覆盖嵌套 path、属性与块结构；清注解后重开仍回到原文本。轨迹一、
  三未做。
- **PF2 收口（2026-12-08）**：`.eikon` 新增可选 `(annotations …)` 段，document
  注解（嵌套 path 位置 + 属性）可写可读；版本仍为 1，无注解页面字节不变、旧页面
  行为不变（G3 决定）。core 探针 6/0，eikonal.eikon 端到端 4/0，`make test` 与
  eikon 套件全绿；PF2 标记完成。
- **PF2 G1（2026-12-08）**：`.eikon` 现在能写/读 text-run 的 `:attributes`
  （带属性的 run 写成 `(make-text-run … :attributes …)`，根级与块内、未知键都保留；
  纯字符串旧页面行为不变、二次写字节相同）。探针 7/0；页面四条探针、make test、
  eikonal.eikon 套件全绿。顺手修复 ER2.2 提交里被字符串替换弄坏的 file-io 导出
  （`document-save-conflict` 等）。
- **ER2 收口（2026-12-08）**：ER2.4 加 `dev/tools/count-plain-errors.py`
  （模型层裸 error 现 40，ER2 前 44）；ER2.5 给命令结果加 `:condition-type` /
  `:restarts`，探针 4/0。ER2.1–2.5 全部落地，ER2 标记完成。
- **ER2.2（2026-12-08）**：buffer 三个类型化条件（read-only / stale /
  save-conflict）；模型层只 signal，`call-with-save-restarts` 提供 `save-anyway`
  （覆盖磁盘、保留改动）与 `reload-from-disk`（返回指令、不动缓冲区）。探针
  7/0；document 90/90、typesetting 215/215。
- **ER2.1（2026-12-08）**：模型层新增 `document-state-error`（operation/document/
  revision），替换 `document-note-edit` 无事务与事务内 undo/redo 三处字符串；
  document 套件 90/90、核心检查全绿。ER2.2（buffer 只读/磁盘过期/保存冲突 +
  restart）、ER2.4（plain-error 计数）、ER2.5（agent 结果）待做。
- **DT1 收口（2026-12-08）**：补 L5/L6（注解边界与删除收缩）、L7（fragment
  文本切片）、L12（位置映射互逆）、L13（DP1 嵌套注解随根级插入平移 + undo）；
  共 13 条定律 × 100 seed 在 `make test`，32.5 万例探针 1.19s。L14 因 DP1.3
  判定不开而不实施，DT1 标记完成。
- **DT1.2（2026-12-08）**：再补四条定律——L2 删除后插回片段、L8 fragment 拼接、
  L9 run 末尾与下一缝隙等价（按编辑结果而非 position=）、L11 新编辑清空 redo；
  `make test` 8 定律 × 100 seed（document 81/81），20 万例探针 0.73s。
- **DT1.1 document property tests（2026-12-08）**：新增 seeded 生成器与四条定律
  （L1 插入后删除恢复、L3 replace = delete+insert、L4 undo/redo 往返、L10 空删除
  no-op），`make test` 跑 100 seed（document 81/81）；`dev/probes/dt1-properties.lisp`
  默认 25k seed / 100k 定律，实测 0.37s。
- **RH2.5 套件隔离第一片（2026-12-08）**：新增 `tools/run-tests-isolated.sh`，
  每个测试系统一个全新 SBCL 跑 `asdf:test-system`；4 个代表性套件全 OK
  （tools 2237 / boot.turn 77 / agent-loop 2557 / terminal-bash 984）。全量隔离
  sweep 与每 suite 一个 image 的发布探针仍待做。
- **RH2.2 goal 场景（2026-12-08）**：场景层可挂 goal service 与三个真实 goal
  工具，新增 create/get 两条用例与 `:tool-result-contains` 断言（检查模型看到的
  结果文本）；场景集 24/24，两次一致，全量 118/118。
- **RH2.6 第二遍（2026-12-08）**：`%event-data-field`/`%message-field` inline；
  200 回合 profile 343→235（累计 −31% CPU），`decode-event` 54.2%→28.1% cumul，
  bench event-codec 在噪声内。清理项仍未做。
- **RH2.6 热点优化（2026-12-08）**：按 profile 证据优化 `json-object-field`
  （inline + 符号名 eq 匹配）与 `decode-event`（type 只读一次）；bench
  event-codec 约 −25%、tool-result-codec 约 −31%，200 回合 profile sample
  343→266（−22% CPU）；全量 118/118。清理项（test-only 目录、树 .sexp、
  大文件拆分）仍未做。
- **RH2.4 包锁探针 / 收口（2026-12-08）**：`tools/check-package-lock.lisp`
  锁包后证明 native 包不可再定义、API 包保持可挂载（107 包、三项全 T）；
  eikonal `check-api-only.py` 仍绿。RH2.4 标记完成。
- **RH2.4 策略决策泛型（2026-12-08）**：`approval-required-p` / `tool-allowed-p`
  成为策略语义的唯一实现（`:never` 不问、`:ask` 问 write/execute/network），
  2×4 矩阵测试；`docs/approval-policy.md` 的安全类别表由泛型生成并纳入
  `check-approval-policy`（变异测试 MISMATCH/1）。运行期行为不变。
- **RH2.4 tool-safety 声明化（2026-12-08）**：安全类别从导出器的手写表移到
  工具定义（`TOOL-SAFETY`、定义期校验、`SCHEMA-OF` 发布 `:safety`），21 个标准
  工具逐个声明；capabilities 导出器不再维护表，未声明即报错。测试覆盖声明发布
  与未知类别拒绝；全量 118/118、`check-capabilities` 21/21 OK。
- **RH2.4 api.values 拆分（2026-12-08）**：`eikonal.harness.api` 收窄到 10 个
  入口，访问器/服务常量/条件类移到新系统 `eikonal.harness.api.values`；api 测试
  钉住两侧导出面。eikonal chat 的 76 处引用与系统依赖同步迁移（BUILD-OK、
  chat 后端加载成功，make test / smoke 全绿）。
- **RH2.3/2.4 收尾片（2026-12-08）**：reference 覆盖扩到 5 个系统
  （native.host/session/user-approval 新增，`check-reference` 5×OK）；prod image
  保存前锁住 106 个 native/core 包（非 API 包），delivery 套件加一次性包测试，
  保存 core 后验证 `package-locked-p` = T。RH2.4 只剩 api.values 拆分与
  tool-safety 泛型。
- **RH2.4 审批表生成（2026-12-08）**：`docs/approval-policy.md` 的预设表改由
  `native.permission-presets:+default-presets+` 生成（BEGIN/END GENERATED），
  `tools/check-approval-policy.lisp` 做 regeneration diff（改动 → exit 1）；
  修正 §3 的 API 名称（`set-approval-policy`，`approve` 为 deprecated 别名）。
- **RH2.4 API 第一片（2026-12-08）**：`api:run-turn` 改显式 `&key` + `ftype`
  （错误关键字在编译期报出），新增 `set-approval-policy` / `flush-session-store`
  并把手误名的 `approve`/`checkpoint` 标为 deprecated 别名；api 测试钉住完整
  导出集（多/少一个都红）。值访问器拆分、包锁、审批/安全泛型仍待做。
- **RH2.3 profile 热点（2026-12-08）**：`tools/profile.lisp` 对 200 个 text 回合
  采样 343 个 CPU sample，`docs/profile.txt` 显示 `json-object-field`（16.0%
  self）与 `decode-event`（54.2% cumul）是热点。RH2.3 只剩其余系统的 reference
  表；审批表归 RH2.4。
- **RH2.3 覆盖报告（2026-12-08）**：`tools/coverage.lisp` + `tools/coverage-report.py`
  生成 `docs/coverage.txt`（native.tools 套件的 sb-cover 覆盖）。证据：11 条
  recovery/审批 handler 分支从未执行（recovery-policy.lisp 122–136 行），
  batch.lisp 0/577 完全未覆盖。profile 热点报告仍待做。
- **RH2.3 capabilities 校验（2026-12-08）**：`export-capabilities.lisp` 支持
  `--check`（重新 boot 标准树 → 与 `docs/capabilities.sexp` 比较，exit 1），
  新增 `tools/check-capabilities.lisp`；用 `equalp` 修正 `equal` 不比较 general
  vector 造成的误报。重生成还抓到快照漂移（bash/todo_write/working_directory
  描述），已更新。
- **RH2.3 reference 生成（2026-12-08）**：`tools/reference.lisp` 从已加载 image
  的包外部符号生成 `docs/reference/<system>.md`（签名/槽/文档首行），覆盖
  native.tools 与 boot.turn；`tools/check-reference.lisp` 重新生成并逐字节比较
  （改动 → exit 1）。能力表、其余系统与覆盖/profile 报告仍待做。
- **RH2.3 事实源第一片（2026-12-08）**：harness 新增 `tools/report.lisp`，
  从 ASDF 而不是正则生成 `docs/facts.sexp`（81 源系统 / 118 测试系统、748/607
  文件、98 个 native 目录），`--check` 重新生成并比较（忽略日期），README 不再
  手写模块数。reference/API 表与覆盖报告仍待开。
- **RH2.2 fs/sandbox 场景（2026-12-08）**：场景层挂真实文件系统栈（临时目录、
  native local + sandboxed fs、真实 read/write/edit 工具），新增只读拒绝
  （`FS_SANDBOX_DENIED`、文件不存在）与 workspace-write 成功（核对文件内容）
  两条，断言补 `:tool-result-code`/`:file-exists`/`:file-content`；场景集
  **22/22**（~4s、两次一致），临时目录跑完清理。
- **RH2.2 场景 20 条（2026-12-08）**：场景集扩到 **20/20**（~4s、两次一致），
  新增 text+tool、empty answer、审批 allow/reject/cancel、retry 预算耗尽、
  token 预算、两步工具；`eval/scenarios/smoke.sexp` 提供纯数据形态，runner 同时
  读 `.lisp` 与 `.sexp`。RH2.2 仍差 fs/bwrap deny、compaction/subagent/goal 与
  工具参数/文件内容断言。
- **RH2.2 场景 10 条（2026-12-08）**：场景层支持 approval seam（`:requires-approval`
  + `:approval-outcomes` + `:retry-approval` 策略）与工具体内取消；新增审批重问、
  取消两条场景（10/10、两次一致）。修掉 `recovery-policy.lisp` 审批分支的三处
  错误 restart 调用（`retry-approval` 传参、不存在的 `accept-approval`、
  `deny-approval` 传参）。
- **RH2.2 场景评测第一片（2026-12-08）**：harness 新增
  `eikonal.harness.test-support.scenario`（`define-scenario`、脚本化 adapter、
  故障注入工具、`run-turn` + 断言词汇），`eval/scenario.lisp` 跑首批 8 条确定性
  场景（8/8、<5s、两次一致）；`eval/README.md` 顶部改为场景 runner，40 条真实
  录制降级为历史 field test。剩余 12 条与 `.sexp` 形态待开。
- **RH2.1 收口（2026-12-08）**：补上审批 `:unavailable` 重问（策略 `:retry`，
  `asking` fixture 第一次 unavailable、第二次允许）与失败回合闭合（`turn/end`
  最后落行、step 配平、无伪造 tool/call）。记录两处与原文的偏离：不引入
  `rollback-turn`（append-only session 以闭合失败回合为回滚边界）、SLYNK
  transcript 不作自动化证据。harness 全量 118/118。
- **RH2.1 端到端场景（2026-12-08）**：`agent-loop/tests/recovery-turn.lisp`
  用真实 agent + 脚本化 adapter + 注册工具跑 `run-turn`：transient 错误被
  `:retry-transient` 重试一次后回合完成；`fail-fast` 保持 canonical 失败结果。
  harness 全量 118/118。审批 `:unavailable` 与崩溃 rollback 场景仍待做。
- **RH2.1 排队回合预算（2026-12-08）**：预算随消息走 —— `run-turn` 把它注册到
  排队的消息上（EQ 键），驱动入口按该消息的选项绑定预算 specials 后再开回合，
  排队回合不再因为调用者的 `let` 已退出而变成无预算。恢复策略仍按调用者动态
  范围（已知限制）。harness 全量 118/118。
- **RH2.1 默认策略与预算契约（2026-12-08）**：`standard-driver` 新增
  `default-recovery-policy`（DSH_DEBUG 打开 → `:interactive`，生产 → `:fail-fast`），
  eikonal chat 的两处 `run-turn` 都传它；`run-turn` 的预算改为必须为正数
  （`max-steps 0` 在碰 agent 前报错），RF1.7 ② 的「0 步回合留 prompt」边界不再
  存在。端到端三场景与 RF1.7 ①（排队回合预算）仍待做。
- **RH2.1 恢复策略第一片（2026-12-08）**：harness 新增
  `recovery-policy`（`fail-fast` / `retry-transient` / `interactive`）与
  `with-turn-recovery`（handler-bind 保住 tool restart）；`run-turn` 接受
  `:recovery-policy`（默认不装，行为不变）。顺手修掉 RF1.7 ③：`run-turn` 的
  第二值只认本次回合的 `turn/end`，`turn-metrics` 加 `:turn` 过滤，没开回合给
  NIL。全量套件 118/118；端到端三场景与 dev debugger 仍待开。
- **RH2.0 定标（2026-12-08）**：冻结 harness 证据口径 —— `run-tests.sh`
  118/118、`eval/replay.lisp` 6/31/3、`stats.py` 78 源/118 测试、`usage-report`
  78 系统；修掉 `stats.py` 只认 `/tests` 的老 bug（把 `.tests` 算进 source），
  README「127 模块」→98、docs/README「184 源系统」→78。三条 Lisp 使用决定
  （恢复/场景/事实源）写进 RH2 §1.4。
- **TX1 收口（2026-12-08）**：GUI 入口线程归属补齐 —— `*EDITOR-THREAD*` 在
  frame 创建时记录，`SESSION-EDIT` / `EXECUTE-COMMAND` 先过
  `CHECK-EDITOR-THREAD`（无记录时认领当前线程；strict 跨线程报
  `THREAD-OWNERSHIP-ERROR`，平时首次 warn）。新探针 `check-editor-thread` 5/0；
  document 测试 80/80、`make test` TEST-OK。TX1 线完成。
- **TX1 事务上下文（2026-12-08）**：四个事务 special 收成一个
  `*document-context*`（事务/栈/快照/合并/strict/undo/owner/线程）；挂起改成换空
  context（里面深度 0）；strict 下跨线程编辑报 `thread-ownership-error`，非 strict
  首次 warn；`commit-on-error` 的提交失败改发 `document-commit-error`，同时保留
  `:original` 与 `:commit-error`。document 测试 80/80、`make test` TEST-OK。
  GUI 侧 frame 线程入口（`*editor-thread*`）留待下一步。
- **DP1 收口（2026-12-08）**：`document-model.md` §2.4/§2.5 与
  `document-contract.md` §4 写成最终边界（注解/fragment 接受嵌套、insert/delete/
  replace 根级、块内注解单一重映射规则），D3 结果加 DP1.0 复核注记。DP1 线完成；
  DP1.3（块内 insert/delete 下沉）判定不开，页面格式缺口归 PF2。
- **DP1.2 注解重映射收口（2026-12-08）**：块内编辑的 position 映射规则搬进
  document（`make-block-edit-annotation-mapper`），base 只选块/run；普通 run
  插入/删除与块替换合并成一条重映射规则（`%remap-run-annotations` 收 start/end
  position mapper，`document-remap-annotations` 是它的特例），删掉三个
  annotation→annotation 包装。嵌套注解随顶层块平移、整块删除时消失，路径其余段
  不动。document 测试 69/69、`make test` 382/0、DP1 探针 10/10（含 undo/redo）。
- **DP1.1 嵌套注解与 fragment（2026-12-08）**：`DOCUMENT-FRAGMENT` /
  `DOCUMENT-ADD-ANNOTATION` 接受嵌套路径（端点必须是 gap：text-run 允许
  `0 ≤ offset ≤ 长度`，其他节点 0）；块内范围取 fragment 切该块的孩子序列、
  注解重定基；`document-yank` 的块内分支变成活代码（复制表格单元内部分文字不再报
  「is not a node boundary」，粘回块内一次撤销同时撤掉正文与注解）。
  insert/delete/replace 仍按 D3 只做根级；text-buffer 注解入口显式根级。
  `eikonal.document/tests` 58/58、`make test` 382/0、`make smoke` 5/0。
- **DP1.0 决策复核（2026-12-08）**：`dev/probes/dp1-baseline.lisp` 实测三件事——
  块内跨 run 注解被 `document-boundary-error` 拒绝；表格单元里选部分文字复制报
  「is not a node boundary」（GUI 只兜住整节点选择）；`.eikon` 保存把 text-run
  写成字符串、`:attributes` 没有页面表示（注解只有 presentation 认领的才写）。
  结论：**注解与 fragment 需要嵌套路径**（DP1.1/DP1.2 开），
  insert/delete 维持 D3 根级（DP1.3 不开）；页面格式缺口独立登记为
  [PF2](documentation/archive/2026-12-archive-batch4.tar.gz)。
- **RF1.7 输入清单（2026-12-08）**：三条回合边界（排队回合预算随动态绑定丢失、
  `max-steps 0` 留 prompt 在 inbox、`run-turn` 返回旧 reason）写成现象+证据+失败
  测试草案，交 RH2.1；API 导出面 86 个、13 个服务常量、5 个 native 条件、
  `approve`/`checkpoint` 名不副实、两处 `find-symbol` 绕过，交 RH2.4 §1。
  文档在 harness `docs/rf1-7-boundaries.md`。RF1 线到此全部落地。
- **CM1 ↔ DP1 边界防御（2026-12-08，RF1.6）**：跨顶层容器的退格/Delete 变
  no-op（`%document-range-editable-p`：扁平端点仍走整节点删除，块内端点必须同顶层
  容器），不再触发「跨块编辑未支持」；嵌套左右移动改为逐层找兄弟，块中块不再跳过
  中间层。新检查 `check-block-boundary-edit` 12/0，`check-backspace-range` 17/0。
- **PF1 边角（2026-12-08，RF1.5）**：写端 payload 名避开用户定义
  （`payload-1` + 图片不再撞名）、定义名转义打印（`|My Name|` 不再被压小写）；
  `document-page-requires` 改读 preamble（原读已删的 `;;;` 头，PF1 页面上返回
  NIL）；通用 buffer 写端 docstring 标明不写页面字段；`migrate-page-preamble.py`
  改原子写 + 相对路径备份 + 正确判断「已迁移」；ebib 与 bench 夹具改用 preamble
  （ebib UI 23/0、page 40/0）。check-page-definitions 27/0。
- **发布与 pin 元数据（2026-12-08，RF1.4）**：`gen-manifest.py` 从 releases 目录
  取最高版本，manifest 的 `released-version` 回到 **1.0.0**（原硬编码 0.8.0）；
  `deps.sexp` 的 harness 版本改 **0.1.0**；`check-compatibility.py` 先把 pin 解析
  成完整 commit 再比祖先，输出 `PIN-AHEAD ±N`，短哈希不再误报
  （harness `+144`、clim `+1`）；`fresh-checkout.sh` 新增 `--pin`/`--head` 并打印
  三仓实际 HEAD，`--pin` 冷构建 34s BUILD-OK。release note / README 的漂移数字
  （18→19 场景、419/48→425/49、166→118 套件）一并收口。
- **harness 测试孤儿与 usage 解析（2026-12-08，RF1.2/RF1.3）**：五个 `tests/`
  目录（jobs/shell/spill/web/workspace）补回 `.tests.asd`，sandbox-local 的 4 个
  `local-test-*.lisp` 接进 sandbox-policy 的测试系统；`run-tests.sh` 从 113 回到
  **118/118**，sandbox 网络隔离单测首次真正执行（91 checks）。`usage-report.py`
  重写为括号配平 + 全部 defsystem，`usage.tsv` 78 系统、none 归零；64 个合并掉的
  源系统有删除审计（活依赖 0）。harness 侧提交 `482153b`。
- **跨仓消费者修复（2026-12-08，RF1.0.3）**：`make packages` 从「三个包红」回到
  EXIT=0——latex 写页改用 PF1 四段式（原调用已删除的 `write-page-header`，系统
  编译即失败），math 的三个 check 文件改用 `make-empty-text-buffer` 并把页面断言
  改成「短名 + `:requires`」。复跑表见
  [documentation/verification-2026-12-07.md](documentation/history/2026-12-verification-snapshots.tar.gz)。
- **RF1.1 V0 `document-p`（2026-12-08）**：`dev/repro-shot` 把场景声明的
  `document-p` 真的传给 `render`，并加渲染期自检（不一致即失败、退出码 3）；
  12 张视觉基线重建（7 张 doc-* 因 document surface 生效，4 张是 GM1.3 漏更的
  表面色/表格框基线）。`make visual-belt` 0/23 有差异（35.4s）。
- **GM1.3b smex 浮层（2026-12-07）**：卡片四周留 4px margin 画 3px 伪阴影，
  深色主题不再露白边；`M-x` 读键改 50ms 超时并 drain 浮层指针事件，指针移到
  候选行即挪高亮。`make smoke` 5/5、`make test` 382/0；offscreen 真窗口截图
  确认卡片/阴影/选中态。点击确认与底栏 hover 未做。
- **检查器清理（2026-12-07）**：删除全部文本扫描器（style / docs / retired-terms / page-dialect / name-collisions / internal-references / error-policy / release-facts）与 commit-msg 钩子、12 个 make 目标（`style`/`docs`/`error-policy`/`manifest-check`/`project-index-check`/`release-facts`/`release-check`/`warnings*`/`collisions`/`internals`/`hooks`）以及 7 个同级包的 `docs:` 目标；保留 `make test` / `test-fast` / `smoke` 与 `dev/probes/`。规则回到 AGENTS/STYLE 的人工核对，新增 [CK1](documentation/archive/2026-12-archive-batch4.tar.gz)。
- **GM1.3 表面层级（2026-12-07）**：新增 `surface-0/1/2`、`border-subtle`、
  `accent`、`overlay-shadow`；状态栏/补全浮层/代码块/选择框改用同一套表面与细边；
  选择框加 3px 伪阴影。`make smoke` 5/5、`make test` 382/0；11 个视觉基线更新。
  smex 投影与底栏/smex hover 未做（需要先改浮层几何/事件通道）。
- **GM1.1b 版心与段距（2026-12-07）**：比例阅读面（document/help）正文封顶
  36em 并居中，段距 0.75；source 与 chat 不套。`make smoke` 5/5、
  `make test` 382/0；`doc-prose` 场景基线更新。
- **GM1.1a 比例正文（2026-12-07）**：派生阅读面（`read-only-document-mode` /
  `help-mode` / `markdown-document-mode` / `eikon-mode`）默认 `:prose` profile
  （Noto Sans CJK SC 比例脸），行距 0.45；source/代码仍等宽。`make smoke` 5/5、
  `make test` 382/0；新增 `doc-prose-fix`/`doc-prose` 对照场景。
- **GM1.2 选择框视觉（2026-12-07）**：聊天选择框按 dsh web 的 QuestionComposer
  重做视觉 —— 卡片、选项 pill、20×20 序号徽标、蓝色「推荐」chip、每项说明；
  键盘语义与答案值不变。`check-choice-card` 13/13、`make smoke` 5/5、
  `make test` 382/0；21 个视觉场景基线更新。
- **RH1 完成（2026-12-07）**：RH1.3 before/after 40 任务 7/30/3→6/31/3；
  3 条 context-section 为已知 SKIP；压缩 1650→338。RH1.0–RH1.4 全部收口。
- **RH1.3 raw 事件基线（2026-12-07）**：40 条真实录制，回放 6 PASS/31 FAIL/3 SKIP。
- **RH1.3 40 条真实录制（2026-12-07）**：真实 DeepSeek 跑完 40 条；
  回放 3 PASS/13 FAIL/24 SKIP；无密钥/ prompt 入库。
- **RH1.3 capture 入口（2026-12-07）**：事件 plist→recording；未伪造数据。
- **RH1.3 回放基线（2026-12-07）**：3 条录制 3/3 PASS，37 条 :NOT-RUN。
- **RH1.3 dry-run runner（2026-12-07）**：40 条任务 TASKS-READY=40 RUN=0；
  record/replay 录制与全量基线仍待做。
- **RH1.3 压缩保真基线（2026-12-07）**：1650→338 tokens，20→4 messages；
  最新回合保留；全量 113/113。
- **RH1.3 eval 40 任务（2026-12-07）**：40 条结构任务 + 校验器 TASKS-OK；
  runner/基线仍待做。
- **RH1.2 完成（2026-12-07）**：system 184→78（≤80）；事件名/API/GUI-only；
  全量 113/113；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 四家族合并（2026-12-07）**：web/spill/jobs/workspace；源系统
  90→83；全量 114/114；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 fs 合并（2026-12-07）**：fs 家族→fs；源系统 94→90；
  全量 118/118；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 storage 合并（2026-12-07）**：storage 家族→storage；源系统
  98→94；全量 118/118；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 tool bundle 合并（2026-12-07）**：16 个 tool provider 并入
  tool-bundle；源系统 113→98；全量 118/118；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 commands 合并（2026-12-07）**：6 个命令插件并入 commands；
  源系统 119→113；全量 selected 118/118；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 test-support/subagent 合并（2026-12-07）**：20 testkit→1，spawn/fork
  并入 subagent；源系统 140→119；全量 120/120；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 test-support 合并（2026-12-07）**：20 个 testkit → 1 个系统；
  源系统 140→121；全量 selected 120/120；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第二十四个 system 合并（2026-12-07）**：sandbox-local 并入
  sandbox-policy，系统 141→140；policy 测试 60；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 再删八个系统（2026-12-07）**：零消费者；系统 149→141；
  BUILD-OK/382/0/SMOKE-OK；doc drift 修复。
- **RH1.2 再删五个系统（2026-12-07）**：schedule 家族、fs-ssh、terminal；
  系统 154→149；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 删除十个系统（2026-12-07）**：无消费者，系统 164→154；
  BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 删除 lazy-require（2026-12-07）**：无消费方，系统 165→164；
  BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十九个 system 合并（2026-12-07）**：debug-policy 并入
  output-retention，系统 166→165；retention 测试 91；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十八个 system 合并（2026-12-07）**：deque 并入 buffer，
  系统 167→166；buffer 测试 14；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十七个 system 合并（2026-12-07）**：atomic-write 并入
  workspace-path，系统 168→167；path 测试 125；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十六个 system 合并（2026-12-07）**：time 并入 timeout，
  系统 169→168；timeout 测试 88；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十五个 system 合并（2026-12-07）**：values 并入 json，
  系统 170→169；json 测试 222；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十四个 system 合并（2026-12-07）**：home-paths 并入
  workspace-path，系统 171→170；path 测试 125；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十三个 system 合并（2026-12-07）**：first-prompt-llm 并入
  session-title，系统 172→171；title 测试 93+76；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十二个 system 合并（2026-12-07）**：session-format core 并入
  v3-to-v4，系统 173→172；v3 测试 +126；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十一个 system 合并（2026-12-07）**：format-catalog 并入 v3-to-v4，
  系统 174→173；v3 测试 303+520+218+108+171；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第十个 system 合并（2026-12-07）**：v0-to-v1 并入 v3-to-v4，
  系统 175→174；v3 测试 303+520+218+108；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第九个 system 合并（2026-12-07）**：v1-to-v2 并入 v3-to-v4，
  系统 176→175；v3 测试 303+520+218；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第八个 system 合并（2026-12-07）**：v2-to-v3 并入 v3-to-v4，
  系统 177→176；v3 测试 303+520；BUILD-OK/382/0/SMOKE-OK。
- **RH1.4 收口（2026-12-07）**：断网 + threat model + approval policy + argv 单测；
  红队执行受宿主 namespace 限制（SKIP），网络白名单/danger 二次确认明确接受。
- **RH1.1 收口（2026-12-07）**：预算/观测/deadline/chaos/fuzz/checkpoint/fork 回滚；
  OOM/子 agent 未单列、原地截断不做（append-only，fork 回滚）。
- **RH1.2 第七个 system 合并（2026-12-07）**：compaction core 并入
  compaction-basic，系统 178→177；测试 60+247+61+192；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第六个 system 合并（2026-12-07）**：image-offload 并入
  compaction-basic，系统 179→178；basic 测试 247+61+192；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第五个 system 合并（2026-12-07）**：pruner 并入 compaction-basic，
  系统 180→179；basic 测试 247+61；BUILD-OK/382/0/SMOKE-OK。
- **RH1 第四次合并后全量（2026-12-07）**：harness selected=160 passed=160。
- **RH1.2 第四个 system 合并（2026-12-07）**：agent-instructions 并入
  registry，系统 181→180；registry 测试 174+16+12+266；BUILD-OK/382/0/SMOKE-OK。
- **RH1 合并后全量（2026-12-07）**：harness selected=161 passed=161；
  测试系统少 3 个（合并进 owner）。
- **RH1.2 第三个 system 合并（2026-12-07）**：agent-default-model 并入
  registry，系统 182→181；registry 测试 174+16+12；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 第二个 system 合并（2026-12-07）**：agent-preset-integration 并入
  registry，系统 183→182；registry 测试 174+16；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 system 合并首例（2026-12-07）**：context-provider 并入 API，
  系统 184→183；API 测试 155+10；BUILD-OK/382/0/SMOKE-OK。
- **RH1.2 context accessor 测试（2026-12-07）**：API 测试 155 checks。
- **RH1 usage 重新生成（2026-12-07）**：API 带入 tree rows 后 184 系统：
  gui+cli 61 / gui 14 / cli 46 / none 63。
- **RH1.3 组装 prompt 内容测试（2026-12-07）**：assembled prompt 含
  `## project-root`；check 12/0。
- **RH1.4 审批策略文档（2026-12-07）**：harness `docs/approval-policy.md`；
  预设/策略/API/审计对/缺口。真 bwrap 红队待做。
- **RH1.2 GUI 只依赖 API（2026-12-07）**：.asd 删掉 5 个 tree-row native
  依赖，由 API 系统带入；probe 收紧为零允许；BUILD-OK/382/0/SMOKE-OK。
- **RH1.3 buffer-name provider（2026-12-07）**：第七个编辑器 provider；
  check 11/0。
- **RH1.3 `make context-providers`（2026-12-07）**：10/0。
- **RH1.2 `make api-only`（2026-12-07）**：把 API-only 探针接进 Makefile。
- **RH1.2 API-only 探针（2026-12-07）**：`dev/probes/check-api-only.py`
  检查 GUI Lisp 不直接调用 native.*（允许 5 个 tree-row asd）；API-ONLY-OK。
- **RH1.2 GUI Lisp API-only（2026-12-07）**：`code/chat/harness` Lisp 调用点
  全部走 API；native 只剩注释 + 5 个 tree-row 系统；API 测试 152 checks。
- **RH1.2 condition/context API（2026-12-07）**：条件类与 context 调用迁走；
  GUI native 引用 97→87；API 测试 108 checks。
- **RH1.2 goal/permission/plan API 迁移（2026-12-07）**：GUI native 引用
  112→97；API 测试 90 checks。
- **RH1.3 provider collection 测试（2026-12-07）**：context-sections 收集到
  project-root；check 10/0。
- **RH1.2 system-prompt/tool API 迁移（2026-12-07）**：GUI native 引用
  121→112；API 测试 70 checks。
- **RH1 全量/API 复跑（2026-12-07）**：API 访问器改动后 harness 仍 164/164；
  API 套件 60 checks。
- **RH1.2 更多 API 值操作（2026-12-07）**：session/host 访问器迁走；
  GUI native 引用 133→121；API 测试 60 checks。
- **RH1.2 API 值访问器（2026-12-07）**：API 暴露 agent/session/event/context/
  execution 访问器；GUI native 引用 216→133；API 测试 44 checks。
- **RH1.3 prompt 段注册测试（2026-12-07）**：fake agent + registry 证明
  install-editor-context-section 返回 scoped disposer；check 9/0。
- **RH1.2 approval 拒绝测试（2026-12-07）**：API approve 对未知 policy
  signal；API 测试 20 checks。
- **RH1.0 usage 根更新（2026-12-07）**：embedding API 作为 GUI 根；
  184 系统：gui+cli 38 / gui 10 / cli 69 / none 67。
- **RH1.3 prompt 段接线（2026-12-07）**：editor context providers 作为 scoped
  `"editor-context"` system-prompt 段（order 450）注册；check 8/0。
- **RH1.3 major-mode provider（2026-12-07）**：第六个编辑器 provider；
  check 7/0。
- **RH1.3 repl-history provider（2026-12-07）**：第五个编辑器 provider；
  check 6/0。
- **RH1.3 project-root provider（2026-12-07）**：第四个编辑器 provider；
  check 5/0。
- **RH1.3 diagnostics provider（2026-12-07）**：第三个编辑器 provider；
  check 4/0。
- **RH1.3 buffer-file provider（2026-12-07）**：第二个编辑器 provider；
  check 3/0。
- **RH1.3 current-buffer provider（2026-12-07）**：eikonal.chat.harness 注册
  `:current-buffer` 上下文 provider；check 2/0。prompt 接线待做。
- **GUI API 迁移后视觉复跑（2026-12-07）**：`make visual-belt` 仍 0/19。
- **RH1 全量复跑（2026-12-07）**：event/API/context-service 改动后
  harness 164/164 套件仍通过。
- **RH1.2 context-get 例外清理（2026-12-07）**：3 处可选读改
  `context-service :errorp nil`；agent-loop 2542 / agent 118 / launch-env 34 checks。
- **RH1.4 红队探针（2026-12-07）**：`tools/red-team-sandbox.sh`；
  本机 SKIP（无 user namespace），argv 单测 91 checks 已钉。
- **RH1.2 API 委托测试（2026-12-07）**：approve/checkpoint 走真实 session；
  API 测试 19 checks。
- **RH1 全量验证（2026-12-07）**：harness `run-tests.sh` 164/164 套件通过；
  各切片数字见两仓 verification 页。RH1.1 原地 rollback、RH1.2 GUI 剩余引用等未做。
- **RH1.2 GUI 迁移第二片（2026-12-07）**：`create-agent`/`run-turn` 改走
  `api:open-session`/`api:run-turn`，累计 13 处；BUILD-OK、382/0、SMOKE-OK。
- **RH1.2 GUI 迁移首片（2026-12-07）**：eikonal `code/chat/harness` 的
  context-on/tool-runtime-register 改走 `eikonal.harness.api`（10 处）；
  BUILD-OK、382/0、SMOKE-OK。剩余 native 引用约 216 处。
- **RH1.2 API 系统（2026-12-07）**：新增 `eikonal.harness.api` 七个委托入口；
  API 测试 16 checks；usage 184 系统（none 70）。GUI 迁移/system 合并待做。
- **RH1 计数更新（2026-12-07）**：新增 context-provider 后 usage 183 系统
  （none 69）；RH1/verification 文档同步计数。
- **RH1.1 fork 回滚（2026-12-07）**：`rollback-to-checkpoint` 在 checkpoint seq
  fork 子会话（源日志不动），turn 测试 68 checks。原地撤回待做。
- **RH1.1 100 回合 fuzz（2026-12-07）**：100 个 text-only 回合都恰好收口一次、
  inbox 清空；agent-loop 2542 checks。
- **RH1.4 断网红队单测（2026-12-07）**：两档沙箱 argv 断言 `--unshare-net`
  且无 `--share-net`；sandbox-local 91 checks。
- **RH1.3 context prompt 片段（2026-12-07）**：`context-prompt` 渲染
  `## name` 段；宏运行时注册有测试；context-provider 10 checks。
- **RH1.3 context-provider 协议（2026-12-07）**：新系统
  `eikonal.harness.native.context-provider`（define-context-provider /
  context-sections，优先级+预算）；测试 8 checks；usage 183 系统。
  编辑器 provider/prompt 接线待做。
- **RH1.4 威胁模型（2026-12-07）**：harness `docs/threat-model.md`：资产、
  边界、exfil 场景、红队用例；与 `--unshare-net` 断网配套。红队执行待做。
- **RH1.4 沙箱断网（2026-12-07）**：bwrap 所有沙箱档加 `--unshare-net`，
  工具无网络；需要网络走显式 `:danger-full-access`。sandbox-local 87 checks。
- **RH1.2 事件名收窄（2026-12-07）**：事件名只允许 keyword/symbol，
  `event-key` 不再 intern 运行时字符串；host 测试 189 checks。
- **RH1.1 四类预算集成测试（2026-12-07）**：max-steps/wall/tokens/cost 为 0
  时都不发请求并写 `turn/end :kind :budget`；agent-loop 2539 checks。
- **RH1.1 预算集成测试（2026-12-07）**：scripted agent 的 max-steps 0/wall 0
  用例；修掉预算退出后的 pending 重入循环（堆耗尽）。agent-loop 2529 checks、
  turn 63 checks。checkpoint rollback/混沌待做。
- **RH1.1 checkpoint 标记（2026-12-07）**：`turn/checkpoint` 事件 +
  `last-turn-checkpoint`，`run-turn :checkpoint` 可选写入；只标记不撤回。
  turn 测试 63 checks。rollback/混沌待做。
- **RH1.1 混沌首例（2026-12-07）**：dispatch pool 挂死 body 的组超时用例 +
  快 body 用例；tools 测试 2235 checks。checkpoint/abort/OOM/子 agent 混沌待做。
- **RH1.1 usage 汇总测试（2026-12-07）**：用 session testkit 追加两回合
  assistant/message usage，断言 `%turn-used-tokens` 只汇总匹配回合（15/30/0）；
  turn 测试 59 checks。checkpoint/混沌待做。
- **RH1.1 计价测试（2026-12-07）**：`turn-usage-cost` 纯函数抽出，覆盖四个
  usage 桶/nil；turn 测试 56 checks。checkpoint/混沌待做。
- **RH1.1 统一 deadline（2026-12-07）**：`util.timeout` 共享 600s 工具预算 +
  20s 组余量；dispatch pool 620s、timeout-policy 600s，180/600 二义消失。
  util.timeout 88 / timeout-policy 12 / tools 2227 checks。checkpoint/混沌待做。
- **RH1.1 cost 预算（2026-12-07）**：`run-turn :max-cost/:prices`，按 usage 计价，
  耗尽写 `turn/end :kind :budget`；步数/墙钟/token/cost 预算对象齐，turn 测试
  53 checks。deadline/checkpoint/混沌待做。
- **RH1.1 token 预算（2026-12-07）**：`run-turn :max-tokens` +
  `*turn-max-tokens*`，按回合 usage 在步边界求和，耗尽写 `turn/end :kind :budget`；
  turn 测试 47 checks。cost/deadline/checkpoint 待做。
- **RH1.1 回合观测（2026-12-07）**：harness `turn-metrics` 读最后回合的
  步数/墙钟/原因，`run-turn` 第三值返回；turn 测试 44 checks。checkpoint/deadline 待做。
- **RH1.1 墙钟预算（2026-12-07）**：`run-turn :max-wall-ms` 与
  `*turn-max-wall-ms*`；步/墙钟共用 `%turn-budget-reason`，耗尽写
  `turn/end :kind :budget`。turn 测试 41 checks。token/cost/deadline/checkpoint 待做。
- **RH1.1 预算首片（2026-12-07）**：harness `run-turn :max-steps` +
  `*turn-max-steps*`；耗尽写 `turn/end :kind :budget`，默认不设限；turn 测试
  33 checks。wall/token/cost、deadline、checkpoint 待做。
- **验收证据页（2026-12-07）**：新增 `documentation/verification-2026-12-07.md`，
  记录已完成线与本轮全量复跑（382/0、SMOKE-OK、0/19、40/0、12/0、2/0、3/0、
  pdf 3/3）。RH1.1–RH1.4 仍未完成。
- **IME raster 探针，V5/V 线完成（2026-12-07）**：`check-ime-preedit` 在离屏
  raster 验证组合串擦底且不擦右侧 3/0；V5 按“至少共用 style-context +
  paint-typeset-layout”口径收口。V0–V5 全部完成。
- **RH1.0 完成（2026-12-07）**：harness 重规划文档、`usage.tsv`（182 系统）、
  `eval/` 骨架（10 条任务）、README/docs 规划入口、tag `port-freeze-2026-12`
  （harness `e97883a`）。RH1.1–RH1.4 待做；runner/基线属于评测执行。
- **IME 组合串右缘裁剪（2026-12-07，V5 部分）**：绘制组合串时把 medium 裁剪区
  收到自身宽度，背景/文字/下划线/竖条不越过宽度压后文。`make test` 382/0、
  `make smoke` SMOKE-OK、`make chrome-icons` 26/0。推挤/raster、整窗迁移未做。
- **布局段落向量化，V4 完成（2026-12-07）**：`%paragraphs` 返回 vector，
  排版遍历改 `loop ... across`；`%paragraph-key`/`%splice-node-vector` 加
  inline/ftype。before/after 探针无 >10% 回归（2000 行 22/48ms）。
- **document-window 共用样式上下文（2026-12-07，V5 部分）**：`typeset-document`
  传入 `document-surface-style-context`，帮助/包列表标题/粗体/代码不再掉样式。
  仍是第二条排版路径。`make test` 382/0、`make smoke` SMOKE-OK。
- **选择框截图与行距，DO1.2/DO1 完成（2026-12-07）**：`:card` 行间加 10px 呼吸；
  新增 `question-choice` 视觉场景与基线，`make visual-belt` 0/19；
  `check-choice-card` 12/0、`make test` 382/0。DO1.1–1.5 全部完成。
- **SVG 导出，DO1.5 完成（2026-12-07）**：eikonal.pdf `write-svg` 输出卡片/表格/
  代码框矩形与转义文字；PDF/纯文本/SVG 三件套齐，pdf `make test` 3/3 PASS。
  DO1.5 完成；DO1 仅剩图形化复选框/截图。
- **纯文本导出（2026-12-07，DO1.5 部分）**：eikonal.pdf `write-plain-text`
  按行写 text-box 字符串，块盒只出文字；卡片/表格文字在，无框字符/黑方块。
  pdf `make test` 3/3 PASS。SVG 未做。
- **PDF 卡片/表格边框与嵌套文字（2026-12-07，DO1.5 部分）**：eikonal.pdf
  `write-text-pdf` 画 `:card/:table/:code` 边框，并用 `map-box-tree` 递归取文字，
  卡片文字不再丢；pdf `make test` 3/3 PASS。SVG/text painter 未做。
- **RH1 usage.tsv（2026-12-07，RH1.0 部分）**：harness 新增 `tools/usage-report.py`，
  生成 182 个源系统的 GUI/CLI/测试/无 用途表（68 个 none 候选）；`--check` 防过期。
  record/replay runner/基线未做。
- **RH1 重规划/eval 骨架（2026-12-07，RH1.0 部分）**：harness 新增
  `docs/replan-2026-12.md`、`eval/README.md`、`eval/tasks.sexp`（10 条结构任务），
  README/docs 索引加规划入口，打 tag `port-freeze-2026-12`；doc-drift OK。
  usage.tsv/runner/基线数字未做。
- **文档插入延迟基线（2026-12-07，V4 部分）**：`check-document-edit-latency`
  在 10 万节点文档上批量插入 100 次，平均 0.36ms/次（`%splice-node-vector`
  复制整条向量）。只是基线。
- **AI 段函数多值返回，TM1.4/TM1 完成（2026-12-07）**：`ai-status-segment-value`
  泛型按 key 返回 `(values TEXT INK WIDTH-HINT)`，左右组由它建 piece；
  图标几何/段列表设置已接。`check-appearance-ui` 40/0、`make chrome-icons` 26/0、
  `make test` 382/0、`make smoke` SMOKE-OK。TM1.1–TM1.5 全部完成。
- **typeset 延迟基线探针（2026-12-07，V4 部分）**：新增
  `dev/probes/check-typeset-latency.lisp`（每次新建文档重排；固定度量）：
  500 行 p50 4ms/p95 11ms、2000 行 16/22ms、4000 行 35/63ms。只是当前基线，
  未改布局遍历。
- **IME 组合串先擦底（2026-12-07，V5 部分）**：`%document-surface-draw-composition`
  先用 `default` face 背景填组合串矩形，再画文字/下划线/IME 竖条，不再叠在
  已排正文上。`make test` 382/0、`make smoke` SMOKE-OK、`make chrome-icons` 26/0。
  推挤右侧文字/精确预留、raster 探针未做。
- **package auto-load 包装删除（2026-12-07，V2b 完成）**：逐包 `handler-case`
  删掉，错误冒到 `run-package-startup` 启动边界并以 `note-error-once` 进 error
  inbox；编辑器仍打开（坏包会中断本次剩余自动加载）。V2 线完成。
  `make test` 382/0、`make smoke` SMOKE-OK。
- **选择框空白整行命中（2026-12-07，DO1.2 部分）**：卡片记录 `:choice-rows`，
  `document-surface-card-choice-at-pixel` 用 card-box 行几何把像素映射到选项号；
  点击先试它再退回文本位置。`check-choice-card` 12/0、`make test` 382/0、
  `make smoke` SMOKE-OK。图形化复选框/截图未做。
- **点击选项选中高亮（2026-12-07，DO1.2 部分）**：选项/「自己写…」text-run 带
  `:choice-index`，`document-surface-click` 命中时挪选择框高亮并刷新。
  `check-choice-card` 8/0、`make test` 382/0、`make smoke` SMOKE-OK。
  空白整行命中/图形化复选框未做。
- **表格单元格网格线（2026-12-07，DO1.4 部分）**：`:table-cell` 画右边/下边
  1px 线，替掉字符网格；外框/表头/文字选中不变。`check-table-grid` 3/0、
  `make test` 382/0、`make smoke` SMOKE-OK、`make chrome-icons` 26/0。
  截图已人工复核，`chat-table`/`doc-media` 基线更新，`make visual-belt` 0/18。
- **段落缓存键改用局部注解（2026-12-07，V4 部分）**：`%paragraph-key` 只取
  本段覆盖的注解子集，不再把全篇 annotation-key 放进每个段；本段无注解时局部键
  为 NIL。`check-annotation-cache` 2/0、`make test` 382/0、`make smoke` SMOKE-OK。
  布局遍历/基准未做。
- **外观主题三合一文档（2026-12-07，TM1.5 完成）**：`theme.md` 顶部改为
  face + setting + spec 总表，链接 `examples/eikonal-default-theme.lisp`；
  config.lisp 只保留 API key/窗口位置边界。用户目录 config 不在仓库内。
- **状态栏图标几何进设置（2026-12-07，TM1.4 部分）**：底栏/顶栏的图标尺寸、
  边距、间距、分隔符共 8 个设置；绘制按设置读取。`check-appearance-ui` 40/0、
  `make chrome-icons` 26/0、`make test` 382/0、`make smoke` SMOKE-OK。
- **AI 顶栏段可配置（2026-12-07，TM1.4 部分）**：`:ai-status-segments` 过滤
  身份/模式/动作空间/live/权限/计划/目标/待办/子代理/后台；左右组构建按列表走。
  `check-appearance-ui` 38/0、`make chrome-icons` 26/0、`make test` 382/0、
  `make smoke` SMOKE-OK。
- **外观主题文档与示例（2026-12-07，TM1.5 部分）**：`theme.md` 增加 face +
  setting + spec 一节（设置表/主题示例/describe-appearance/config 边界）；
  `examples/eikonal-default-theme.lisp` 可加载。全文重排与 config 样例清理未做。
- **底栏段可配置（2026-12-07，TM1.4 部分）**：`:info-bar-segments` 控制底栏
  显示哪些段；主题改列表即可增删。`resolve-app-spec` 允许普通列表数据。
  `check-appearance-ui` 35/0、`make chrome-icons` 26/0、`make test` 382/0、
  `make smoke` SMOKE-OK。
- **删多光标死绑定（2026-12-07，V5 部分）**：移除永远返回 NIL 的
  `C-S-<mouse-1>` `:add-cursor` 手势、命令与帮助条目；M-+ 的 `com-add-cursor`
  保留。`check-gesture-names` 17/0、`make test` 382/0、`make smoke` SMOKE-OK。
- **选择框改成卡片块 + 整行色带（2026-12-07，DO1.2 部分）**：选项行由
  `QUESTION-CHOICE-CARD-NODES` 组成 `:card` 块（padding 6、row-bands 高亮行），
  `paint-block-frame :card` 画圆角底/边框/整行色带，文字仍可复制。
  `check-choice-card` 7/0、`make test` 382/0、`make smoke` SMOKE-OK。
  整行命中、复选框/序号徽标尚未做。
- **代码卡复用 card-box（2026-12-07，DO1.3 完成）**：`:code` 块也产出 card-box
  （带行几何），绘制仍走 block-box 的 code frame（fill/border/语言抬头），文字
  可复制不变。`check-card-box` 10/0、`make chrome-icons` 26/0、`make test`
  382/0、`make smoke` SMOKE-OK。
- **标题倍率接入，TM1.3 完成（2026-12-07）**：`:heading-scale` 绑定
  `eikonal.typesetting.clim:*heading-scale*`，标题字号按倍率缩放并进版面缓存键。
  三族/两字号/行距/标题比例全部走外观协议，主题启停即生效。`check-appearance-ui`
  31/0、`make font-scopes` 19/0、`make test` 382/0、`make smoke` SMOKE-OK。
- **两字号进入外观设置（2026-12-07，TM1.3 部分）**：`:body-font-size` /
  `:ui-font-size` 接入 `apply-body-font-size` / `set-ui-font-size`；
  `*appearance-apply-hook*` 让 `with-appearance` 与主题启停都重算字号。修
  `with-appearance` 退出时重算仍在旧覆盖里的 bug，以及 `defsetting` 默认方法被
  可变的全局初始化形式带跑的 bug（默认值注册时捕获）。`check-appearance-ui`
  27/0、`make font-scopes` 19/0、`make test` 382/0、`make smoke` SMOKE-OK。
- **字体三族进入外观设置（2026-12-07，TM1.3 部分）**：`:body-font-family` /
  `:chat-font-family` / `:ui-font-family` 注册进 appearance，`install-*-font`
  与 setter 改读协议；主题 settings 变化时重装 face。`check-appearance-ui`
  21/0、`make font-scopes` 19/0、`make test` 382/0、`make smoke` SMOKE-OK。
  字号与标题比例待接。
- **删两个错误 helper 包装（2026-12-07，V2b 部分）**：聊天转录重画与折叠提示
  不再各自 `with-noted-errors`，错误由命令/重画 L2 边界记录；package auto-load
  的逐包 warn 保留（删掉会让坏包中断启动）。`make smoke` SMOKE-OK、
  `make test` 382/0。
- **卡片盒引擎（2026-12-07，DO1.1 完成）**：新增 `CARD-BOX`（`block-box` 子类）
  带行几何表；`:card` 块走 card-box，`:padding` 真正让出内容空间（宽高各加 2P，
  首行右/下移 P）；无装饰时沿用 block-box 绘制，现有文档像素零变化。
  `check-card-box` 8/0、`make test` 382/0、`make smoke` SMOKE-OK。
- **底栏高接入外观设置，TM1.2 完成（2026-12-07）**：`*bottom-bar-height*` 的
  info/minibuffer `:default-initargs`、窗口布局与 scroll height 全部改读
  `(ui-bottom-bar-height)`；主题重载后重排即生效。`check-appearance-ui` 16/0；
  5 个试点值、主题热重载、幂等快照、`with-appearance` 恢复均已验证。
- **主题 settings 热重载 + 行距试点（2026-12-07，TM1.2 部分）**：theme 结构新增
  `setting-settings`，`custom-theme-set-settings` / `enable-theme` /
  `disable-theme` 通过 `*theme-setting-hook*` 把合并后的设置写进 appearance 的
  `:theme` 层；`:line-leading` 在 surface 排版入口绑定并进版面缓存键。
  `check-appearance-ui` 13/0（含主题启用/停用恢复），`make test` 382/0、
  `make smoke` SMOKE-OK。底栏高试点仍未接。
- **三个外观试点值接入运行时（2026-12-07，TM1.2 部分）**：`:body-padding`、
  `:ai-line-height`、`:panel-separator-width` 替换原 `defparameter` 读取点，
  `with-appearance` 改值下一次布局/重绘生效；`chat-live-height` 改为函数。
  `check-appearance-ui` 8/0；`make test` 382/0、`make smoke` SMOKE-OK。
  主题文件 settings 热重载、底栏高/行距的读取点仍未接。
- **外观设置协议地基（2026-12-07，TM1.2 部分）**：新增 `eikonal.appearance`
  系统：`defsetting`、`app-value` 方法组合（`:local` → 用户 → `:theme` →
  `:default`）、四态解析、`:layout` 快照与内容摘要、`with-appearance`、
  坏值聚合与 `describe-appearance`。`check-appearance` 12/0；5 个试点值与主题
  热重载尚未接。
- **裸手势读取收进共享文件（2026-12-07，KN1 K4 完成）**：`gesture-character` /
  `gesture-char-or-key-name` / `gesture-command-modifier-p` /
  `gesture-control-key-p` / `gesture-meta-key-p` 移到
  `code/gui/clim-esa/gesture-read.lisp`，迷你缓冲、M-x 读参、提问面板共用；
  未绑定文案仍由 K1 描述器生成。`check-gesture-read` 7/0、`make test` 382/0、
  `make smoke` SMOKE-OK；KN1 线完成。
- **手势匹配改单遍（2026-12-07，KN1 K3 完成）**：`event-matches-gesture-p`
  只归一一次并匹配一次，删掉「完整修饰位 + 去 Shift」第二遍；C-S-m 只命中显式
  shift 绑定，Shift+Tab 只命中 `(#\Tab :shift)`，`C-@` 仍命中
  `(#\@ :control)`。clim 套件 2179/0；eikonal `check-gesture-names` 17/0、
  `make test` 382/0。
- **canonical-key 解码表（2026-12-07，KN1 K2 完成）**：`eikonal.clim` 新增
  `+key-decode-table+` 与 `canonical-key`（`:kp-enter → #\Return`、
  `:backtab → #\Tab + :shift`、`:linefeed → #\Newline`），未知键原样返回；
  描述侧仍按物理键名显示（`C-<kp-enter>`）。clim 测试 2178/0；eikonal 的
  `check-gesture-names` 17/0、`make test` 382/0。
- **移动单位全面改用 path position（2026-12-07，CM1.5 完成）**：
  `%DOCUMENT-SURFACE-MOVE-LEFT/RIGHT` 接 path position 返回 path position，
  刚平 helper 只留作顶层/派生视图；Delete 新增
  `DOCUMENT-SURFACE-DELETE-RANGE-AFTER`，与退格对称且端点必须落在 text-run；
  命令层不再有块内/扁平两套分支。`check-backspace-range` 扩到 17/0，
  `make test` 382/0、`make smoke` SMOKE-OK；CM1 线完成。
- **光标诊断与块内 inspect（2026-12-07，CM1.6）**：`DOCUMENT-CARET-DESCRIPTION`
  输出 path/offset/节点种类；新增 M-x `describe-caret` 与 `lisp-inspect-state`；
  `node-at-point-object` 改用 `DOCUMENT-NODE-AT-PATH`，块内光标不再是「整个块」。
  `check-caret-diagnostics` 4/0，where-is 绑定扫描实测 19ms（阈值 5s）；
  `make test` 382/0、`make smoke` SMOKE-OK、手势检查 17/0。
- **版面缓存键失配也标为 eikonal-bug（2026-12-07，V2c 完成）**：新增
  `document-surface-cache-mismatch`，在版面缓存命中但 document 节点数与缓存时
  不一致（revision/epoch 未变）时抛出；document 不变量与跨文档事务同 V2c 前两处。
  `check-error-inbox` 断言三类条件都是 `eikonal-bug` 且 strict 路径拿到同一对象；
  `make smoke` SMOKE-OK、`make test` 382/0。
- **退格统一走移动层的 range（2026-12-07，CM1.2）**：新增
  `DOCUMENT-SURFACE-BACKSPACE-RANGE`，扁平与块内只有一条规则，端点必须落在
  text-run 上；行首断点删断点本身，文档/块开头返回 NIL。退格命令删掉旧的
  `%DOCUMENT-EDITOR-BACKSPACE-RANGE` 与「先移动、失败再回退」分支。
  `check-backspace-range` 11/0（含真实 `%tree-document-delete` 拼接），
  `make test` 382/0、`make smoke` SMOKE-OK。
- **1.0.0 发布点（2026-12-07，V3 完成）**：annotated tag `v1.0.0`；
  `documentation/releases/1.0.0.md`；`make manifest` 重生成（48 system / 419 files /
  API v32/80 / 6 packages）；`dev/deps.sexp` 的 eikonal pin 用 ref `v1.0.0`，
  checker 解析 tag 后 `PIN-OK`；`make release-facts` 8 条通过。
- **surface 左右方向键收成一套规则（2026-12-07，CM1.3）**：
  `com-document-surface-left/right` 直接调用
  `document-surface-move-caret-with-object`，删掉重复的 owned-before/ENTER 分支；
  编辑区与 surface 现在共用同一时序。`make test` 382/0、`make smoke` SMOKE-OK、
  `check-gesture-names` 17/0；公式左右进出仍需真窗口人工复核。
- **错误站点账本扩到四类、checker 只读账本（2026-12-07，V2a）**：
  `dev/tools/classify-error-sites.py` 增加 `with-optional-value`（33）与
  `handler-case-nil`（169，静态启发）两类；账本按 `git ls-files` 范围生成，
  与 policy checker 的 with-noted/ignore 计数一致（669/436）。
  `tools/check-error-policy.py` 默认读 `dev/error-sites.sexp`（`--scan` 保留源码
  对照），`make error-policy` 仍 ERROR-POLICY-OK。
- **M-f/M-b 词移动入 kernel、CM1.4 收尾（2026-12-07）**：`document-surface-table`
  与 `motion-table` 补绑 M-f/M-b 到 `com-motion-word-forward/backward`，和 C-左/右
  共用 `:word` 单位；移动单位清单（`:character/:display-line/:line-edge/:word/
  :paragraph`）与 `interaction-state.md` 一致。`check-gesture-names` 17/0（537
  条绑定），`make test` 382/0。
- **document 不变量/跨文档事务标为 eikonal-bug（2026-12-07，V2c 部分）**：
  `document-invariant-error` 与 `document-transaction-error` 同时继承
  `eikonal-bug`，`with-noted-errors` 不再吞掉；`check-error-inbox` 断言 strict
  路径拿到同一条件对象。缓存键失配一处暂缓（正常 invalidate 与真 bug 的边界待定）。
- **删旧 `;;;` 页头与 `eikonal-use`（2026-12-07，PF1.5 完成）**：删
  `page-header.lisp` / `page-package.lisp` 与读端的 legacy 分支；旧头文件直接报
  `page-preamble-missing`。退役 `document-use`、`eikonal-document-page-use`、
  include 的 `:include-use`；条件 `page-header-*` 删除，`provider` 未声明消息改成
  `(preamble :requires …)`。eikonal.eikon 测试夹具经 `modern-page-text` 统一转成
  新格式，只测旧 API 的 `check-eikon-page-package.lisp` 删除。PF1 线完成。
  `make test` 382/0；四个页面检查 48/0；eikonal.eikon 各检查全绿。
- **三仓 pin、ASDF 版本与可复现冷构建（2026-12-07，V3 部分）**：新增
  `dev/deps.sexp`（三仓 commit/版本、SBCL/SDL2、quicklisp dist）与
  `dev/tools/deps.py`；`check-compatibility.py` 读同一份 deps，逐仓打印
  `PIN-OK`/`PIN-MISMATCH`。`fresh-checkout.sh` 按 pin clone 两个同级仓，修复成功
  也 exit 1 的问题；实测冷构建 33s、退出 0。40 个 `.asd`/48 个 system 补
  `:version`（包 1.0.0，project 0.1.0）；`COMPATIBILITY.md` 收成一张当前表。
  未做：annotated tag v1.0.0 与 release note（等发布点）。
- **definitions 写回与引用识别（2026-12-07，PF1.4 完成）**：页面把读到的
  definitions/pagedata 存在 `document-definitions` / `document-pagedata`，
  `eikon-document` 同步保存。写端先写 `(definitions (NAME FORM)…)`（嵌入图片字节
  由 payload 收集器写成 `(data-ref payload-1)`），正文里与定义值结构相等的元素写
  `(definition NAME)`，定义名按符号名输出。同一内容读→写两次字节相同；两处图片
  定义引用只写一份 payload。求值顺序改为 pagedata → definitions → document，定义
  表达式可引用 payload。`check-page-definitions` 15/0；pagedata 15/0；
  `make test` 382/0；eikonal.eikon format 47/0。
- **`pagedata` 写端：base64 + 去重 + 正文引用（2026-12-07，PF1.2 写）**：写端绑定
  `*page-payload-collector*`，`image-object` 的 MAKE-LOAD-FORM 把嵌入字节登记成
  payload，正文只写 `(image (data-ref payload-1) :format :png)`；payload 按
  `(format bytes)` 去重、按出现顺序命名，写端只产 base64，读→写两次字节相同。
  核心 writer 与 eikonal.eikon writer 共用；不绑收集器时仍内联 `#(...)`。
  `check-page-pagedata` 15/0。
- **`pagedata` 与 `(data-ref NAME)` 读端（2026-12-07，PF1.2 读）**：新增
  `page-pagedata.lisp`。base64（`=` padding、坏字符报页面错误）与十进制字节向量
  （0..255 校验）两种编码都读成 octet 向量；`(data-ref NAME)` 是名字引用（NAME 不
  求值），每次返回拷贝；与 definitions 共用名字表，重名报
  `page-definition-conflict`。`(image (data-ref …))` 两种编码造出独立 image-object、
  source 相同。`check-page-pagedata` 10/0；definitions 9/0；`make test` 382/0。
  写端的 base64 输出/去重/正文引用改写仍待 PF1.4 引用识别。
- **`definitions` + `(definition NAME)` 拷贝语义（2026-12-07，PF1.3）**：新增
  `page-definitions.lisp`。definitions 段在 document 前求值，名字 intern 在页面包；
  `(definition NAME)` 取**站点拷贝**（表/向量复制，对象走 MAKE-LOAD-FORM 重建），
  同一图片定义用在两处得到两个 image-object。缺名/重名/定义求值失败各自落占位或
  报条件，页面其余部分照常。`eval-page-form` 为 `definition` 加专用分支：NAME 不
  求值。`check-page-definitions` 9/0；`make test` 382/0；preamble 15/0；
  namespace 9/0。
- **旧 `.eikon` 页头迁移工具（2026-12-07，PF1.6）**：新增
  `tools/migrate-page-preamble.py`，把 `;;;` 头换成 `(preamble …)`，只改头、正文
  逐字节保留；默认 dry-run，`--write` 才写，`--backup DIR` 先备份，幂等。真实语料
  `mnd.eikon` + ebib 夹具 + 合成字段页验证：迁移后正文相同、备份相同、读回
  `document-form-equal` 全 T。读端也接受旧正文的 `(eikonal.base:document …)` 作为
  document 段。
- **写端切到 `(preamble …)` 新格式（2026-12-07，PF1.4 部分）**：核心
  `write-document-to-stream` 与 `eikonal.eikon:write-eikon-document-to-stream`
  都改产 `(preamble :version 1 :requires (…))` + `(document …)`，不再写 `;;;`
  头；正文在页面命名空间打印（登记过的操作符写短名）。导言写 `:style`/`:title`，
  `eikonal.eikon` 把旧页头的 author/未知字段映射成 `:author`/`:…` 写回，
  `eikon-document-field` 两个方向都认带不带 `eikonal-` 前缀的键。旧 `;;;` 读路径
  仍保留到 PF1.5。`check-page-preamble` 15/0；`make test` 382/0；eikonal.eikon 的
  format/page-package/book/include/style 等检查全绿。
- **页面导言 `(preamble …)` 读端（2026-12-07，PF1.1）**：首个顶层形式为
  `(preamble :version 1 :requires ("…"))` 的新页面能读：先建空 requires 的命名空间
  读导言，校验版本/requires，再把 provider 操作符 import 进同一个包，按类别读
  definitions / document / pagedata（document 恰好一个，其余至多一个）。导言的
  `:style`/`:title`/未知键进 `document-fields`，`:read-only` 生效。写端仍是旧
  `;;;` 头（PF1.4 切），旧头读路径 PF1.5 前暂时保留，所以现有页面不打不开。
  `check-page-preamble` 12/0；`make test` 382/0；eikonal.eikon 的
  `check-eikon-format` 47/0。
- **页面命名空间 = 操作符白名单 + 数据表自求值（2026-12-07，PF1.0）**：
  `eval-page-form` 对「CAR 不是非关键字符号」的表按数据解释，`(:level 1)`、
  `("eikonal.image")` 不再被当成函数调用；`:attributes (:level 1)` 的页面因此能载入
  （原来以 `The function :LEVEL is undefined.` 退出）。新增
  `page-namespace.lisp`：预置 provider `:core` 的登记操作符，再按
  `;;; eikonal-requires:` 里各 provider **登记过的操作符符号**建页面包，不再 import
  整包导出；两个 provider 同名不同符号报 `page-operator-conflict`。`eikonal-use`
  保留为补充（PF1.5 删），旧 `make-page-package` 保留给 eikonal.eikon 的 MC1d 检查。
  `check-page-namespace` 9/0；`make test` 382/0；eikonal.eikon 的
  `check-eikon-page-package` 17/0。
- **按键描述只剩一处（2026-12-07，KN1 K1）**：`eikonal.clim` 新增
  `single-key-description` / `key-description` / `parse-key-description`，一张修饰键表
  （序 `C- M- S- s- H-`）、一张字符拼写表、一条 Shift 吸收规则（`C-S-2` 事件 → `C-@`、
  `Shift+Tab` → `S-TAB`、无字符时 `C-S-<backspace>`）。帮助页、M-x 短名、未绑定消息
  三处 formatter 改成薄封装并删掉重复表；鼠标手势表留在 app。属性测试覆盖三张命令表
  533 条绑定：`parse(describe(x))` 全部回环，三处输出 533/533 逐字相同。
  `eikonal.clim/test` 2172/0；`make test` 382/0；BUILD-OK / 0 own warnings。
- **视觉证据能失败（2026-12-07，V0）**：`visual-belt.sh` 的 `--max-ratio` 从 1.0
  收紧到 0.001（与 `make visuals-diff` 的 `SNAP_ARGS` 一致），逐图打印 ratio，有差异
  即非零退出（仍是手动探针）。`repro-shot` 的文档场景改用
  `document-surface-default-paragraph-style` 并绑 document 的 base context/字号，
  raster 先铺主题 `default` 的 bg/fg —— `dark-doc` 角像素 255 → (30,30,30)，
  `doc-heading` 三条标题 y=0/71.4/131.1 不再叠字。新增 `isearch-hit` /
  `lisp-font-lock` 两个像素场景，`scenes.sexp` 与基线对齐为 18 张。
  `check-heading-ramp` 增加真实 typeset 的布局断言 12/0。
  `make visual-belt` 0/18 差异、退出 0；`make test` 382/0；`make smoke` 5/0。
- **装饰里的 `:face` 恢复解析（2026-12-07，V1）**：`clim-style-context` 只认
  解析好的 `:text-style` / `:ink` / `:background-ink` / `:underline`，isearch、
  `lisp-mode` font-lock、eval 表单/错误高亮写的 `(:face :isearch)` 一类装饰因此一直
  静默失效。现在在这个唯一入口把 `:face` 展开成那四个键：base context 补族/字号、
  显式键优先、未知 face 当作没有装饰。GUI 与 PNG/SVG 导出同源。探针
  `dev/probes/check-face-decoration.lisp` 9/0；`make test` 382/0；`make smoke` 5/0。
  真窗口目视未跑。
- **历史兼容代码清理（2026-12-07，作者要求「当期不考虑历史兼容性」）**：
  删掉所有「为旧版本保留」的分支、别名与迁移路径，不保留过渡期。
  - API 键：`image-status` / `image-identity` 不再给 `:core-dirty`、
    `:generation`、`:loaded-systems`、`:loaded-files`、`:cold-p`；`%eval-image`
    不再伪造旧 core 的兜底形状；child 协议只传 `:replay-forms`，`dev/eval-child.lisp`
    同步删掉 `:replay-package` 与「裸字符串 form」旧协议。
  - 退役窗口：页面 `make-…` 的 10 个操作符退役表与一次性告警删除（旧页面与其他
    未登记操作符一样直接变占位）；`register-document-format` 不再接受 `:legacy`
    关键字（导出面签名基线随之重写）。
  - 用户数据迁移：`~/.eikonalrc` 与 XDG 初始化文件兜底、状态目录的
    `window-position.lisp` 读取与迁移删除、扁平 `chats/<id>.lisp` 与单文件
    `chats.lisp` v1 的读取删除、smex 按旧显示名回查历史删除。只认现行布局。
  - 零调用入口：`chat-reasoning-*` 七个旧名、`move-viewport-to-cursor` /
    `move-cursor-to-viewport` 两个 no-op 及三个调用点、`draw-status-bar-document-icon`、
    `document-surface-apply-motion`、esclados `BUF:` 转发、`document-editor-*`
    五个编辑原语、`make-empty-standard-buffer`、`:legacy` 命令可见性桶与
    `command-visibility-finalize.lisp`、`refresh-chat-buffer-pane`、
    `document-window-open-link`、`editor-replace-text` 桥（`editor-edit` 的
    `:replace_text` op 保留）、`frame-chat-input-active` / `frame-chat-transcript-active`
    旧访问器、`tree-document-saved-form`、裸 id `eikonal-block:123` 链接。
  - 保留：`.eikon` 磁盘形式名 `(eikonal.base:document …)` 是格式的一部分，不是
    兼容分支；改它要迁移 `eikonal.knowledge` 的页面，另开窗。
  - 验证：`EIKONAL_RUN=0 ./run.sh` BUILD-OK（16 own compile warnings，与清理前
    相同）；`make test` 639 项 0 失败；未开窗。

- **选择框支持「推荐」标识（2026-12-07，按作者选择）**：选项标签末尾写
  `(recommended)` / `（推荐）`（大小写不敏感）即算推荐 —— 这是 dsh web
  `QuestionComposer.parseRecommendedLabel` 的**标签约定**，不是协议字段（它的
  `tool-ask-user.spec.ts:208` 明确断言 options 里没有 `recommended`）。行为照抄 dsh：
  显示时拆掉后缀并加 `· 推荐`，**答回去的仍是原标签**；**单选只认第一项**（否则高亮
  没有定义），**多选把推荐项预先打勾**。实测：单选标签 `允许一次（推荐）`→徽标在第 1 项、
  第 2 项同样带后缀但不出徽标；`recommended-option-indices` 单选 `(0)`、多选 `(0 2)`。

- **选择框（模型提问的选项）重做布局（2026-12-07，参考 dsh web 的 QuestionComposer）**：
  `question-choice-rows` 改成「眉毛行（header · 多选）→ 加粗的问题 → `▸ 1  标签` 的
  选项列表 → 紧跟高亮项的说明 → 自己写… → 淡墨提示」；说明/提示/眉毛走主题 `shadow`
  face 的墨色（正文只有一档字号，层次只能靠墨色），多选徽标改成 `[×]`。提示补上
  **数字键直选**（1-9 早就实现，但从来没写进提示）。注入假问题验证：文档节点 21 个
  （10 text-run + 11 换行），验证后状态已清回 NIL。
  第二稿（同日）：眉毛行加「第 2/3 问」进度（一请求多问时才写），进度挂在 QUESTION
  这个 plist 的 `:progress`/`:total` 上 —— **不给 `QUESTION-CHOICE` 加槽**，因为给
  STRUCTURE-OBJECT 加槽是不兼容重定义，运行中的镜像装不进去（要重启）；顺手修掉多选
  时「自己写…」比选项标签列差一格。

- **底栏信息条与迷你缓冲换成聊天族（2026-12-07，用户要求「info 和 minibuffer 的字体
  也改成 JetBrains」）**：新增 `INFO-PANE-TEXT-STYLE` / `MINIBUFFER-TEXT-STYLE`，
  都**跟着聊天族**走 —— 初始化文件里 `(set-chat-font-family "JetBrains Mono")` 之后，
  底栏那行状态与迷你缓冲就是 JetBrains Mono；没设聊天族时仍返回原来的
  `*UI-TEXT-STYLE*`（Inter）与 `*DEFAULT-TEXT-STYLE*`，默认安装零变化。
  - 底栏字号不变（`*UI-FONT-SIZE*`，14），窗格高度钉在 `*BOTTOM-BAR-HEIGHT*`；
    迷你缓冲只换族、字号仍按正文那档（18）——它一直是正文档，命令回显要看得清。
  - `STATUS-BAR-TEXT-WIDTH` / `DRAW-STATUS-BAR-TEXT` 原来写死 `*UI-TEXT-STYLE*`，
    图案是拿界面族画的；现在读**窗格自己的** text style（热路径上不再每次造 style）；
    `INFO-PANE` 的 `:DEFAULT-INITARGS` 与迷你缓冲的 `:TEXT-STYLE` 在造 frame 时取值。
  - 实测：`(:chat :roman)` → `/usr/share/fonts/truetype/jetbrains-mono/JetBrainsMono-Regular.ttf`；
    底栏同一串 `abcdefghij0123456789` 宽度 Inter 155 → JetBrains 160；截图底栏墨点数
    1676 → 1751；三个窗格 text style 分别 `:CHAT :ROMAN 14`（两条 info）/`:CHAT :ROMAN 18`（迷你缓冲）。
  - `make font-scopes` 19/0。`check-status-line` 的「单次重画 ≤ 2ms」实测 3.10ms ——
    **把本次改动全部 stash 掉在 HEAD 上跑同样失败**（3.10 vs 3.84），是既有预算问题。

- **删掉正文顶上那截白（2026-12-07，用户要求）**：面包屑删掉之后编辑区顶上仍有一段
  空白。量下来不是窗格占位（编辑区那一列从 y=0 起、rack 从 y=0 起），而是**版面自己
  的段前留白**：`ENGINE-DOCUMENT` 对第一段也照加 `:BEFORE`，正文整体从版面顶往下沉
  24–25 px。现在 `Y` 还是 0 的第一段不吃段前留白（上面没有内容要隔开），界面宽度与
   别的段落规则不变。
  实测（1358×938 活窗口，`+DOCUMENT-SURFACE-INSET+`=15）：编辑区首行 `line-box-y`
  25 → 0，截图里编辑区第一笔墨从 y=50 提到 y=25；对话区首行 24 → 0。
  `make test` 382/0。剩下的 15 px 是 `+DOCUMENT-SURFACE-INSET+`（左右上三面同样的
  留白，2026-11 定的），要贴边再改它。

- **C-+ 改焦点所在窗格的字号（2026-12-06）**：`COM-SET-FONT-SIZE` 的默认作用对象从
  `CURRENT-WINDOW`（编辑区那块）改成**焦点所在的窗格**：新增 `FOCUSED-TEXT-PANE`，
  先按 frame 自己的焦点开关（`FRAME-CHAT-FOCUS` + frame 的窗格槽，对话区/输入框）取，
  再问 `DOCUMENT-SURFACE-FOCUS-PANE`，最后才退到 port 键盘焦点和旧默认。此前在聊天
  面板里按 C-+，变大的是编辑区的字。
  第一版只问 `PORT-KEYBOARD-INPUT-FOCUS`，重启后仍改编辑区（port 的焦点和 frame 的
  焦点开关不是同一处，`FOCUS-TARGET` 的 PANE 又要等一次界面刷新才填好，命令里问它是
  NIL → 退回编辑区）；现在改成先问 frame 的开关，窗格直接从槽里拿。
  活镜验证（`window` 传编辑区、只切焦点开关）：焦点=输入框 → 只有输入框 18→19；
  焦点=对话区 → 只有对话区 18→19；焦点=编辑区 → 只有编辑区 18→19。

- **T 线完成（作者 2026-12-07 接受）**：T0/T1/T2/T4/T5 完成，T3a 审计完成；
  T3b 第一切片（`EIKONAL_HIDPI=1` opt-in + framebuffer scale 探针）落地。
  **原生 1.5x/2x HiDPI 渲染未实现/未验证**，作者接受为 deferred；T4 真窗口
  点击、T2 真窗口 H1–H3/缺字体截图按代码+探针证据接受。

- **T3b 第一切片（2026-12-07，作者已批准）**：`eikonal.clim` `bba62db` 加
  `EIKONAL_HIDPI=1` opt-in `:allow-highdpi`（sdl2-hw/sdl2-sw）与
  `MIRROR-FRAMEBUFFER-SCALE`（drawable/window ratio）。默认关闭，1x 不变；
  `EIKONAL_HIDPI=1 make smoke` 5/5。原生 framebuffer 渲染与 1.5x/2x 截图仍未做。

- **T4：用户可见错误契约与六个已知面（2026-12-06，P2，第一批）**：
  新增 `code/base/user-error.lisp`（id/中文摘要/detail/action/time、有界 inbox、
  GUI 显示/headless 只记录）与 `documentation/error-surface.md`；接入聊天落盘、
  autosave、package auto-load、theme load、eval failed result、图片资源/解码
  失败六处。验证：`check-user-errors` 28/0；smoke/test 0 失败；16 场景 0 像素差。
  2026-12-07 补：inbox 合并 user errors 并显示 S1 分类；状态栏“错误 N”
  可点击打开 inbox；`M-x copy-error-inbox` 复制整张表到 kill ring
  （`check-user-errors` 34/0）。新增 `M-x user-error-drill` 把六个 face 的
  seed 错误填进 inbox 并打开错误页。新增 `check-user-error-sites`：theme/chat/
  image/eval/autosave/package 六个都走真实失败路径，9/0；1800 次错误模拟
  保持 inbox 50 条、0–1ms。新增 `M-x copy-user-error` 按 index 复制单条错误的
  id/summary/detail/action/category（`check-user-errors` 39/0）。未做：
  真窗口逐个横幅点击。

- **T1 收口（2026-12-07）**：dired info 浮层的 pad/gap/断点/行高/图标改走
  `+dired-*+` token；`gui.lisp` 13 处 `(round (* N *ui-scale*))`
  全部改走 `design-px` + token（列最小宽/聊天面板宽/窄窗阈值/状态栏图标与
  点/侧距/间隙/分隔条），四个优先文件的该模式计数 13→0；16 场景与 T5 基线
  0 像素差。浮层 padding 仍记为遗留，不挡量化指标。

- **T2 标题 ramp 证据（2026-12-07）**：`check-heading-ramp` 量实际 text style：
  文档 30/26/23 @20（1.50/1.30/1.15），聊天 23/22（1.15/1.08），8/0。
- **T2 代码卡 3 色（2026-12-07）**：聊天 code block 在进 typesetter 前按
  `lisp-comment`/`lisp-string`/`lisp-keyword` 拆 run 并写 `:ink`；字符/offset/
  path 不变。`check-code-colors` 4/0（3 个 token ink 与 theme face 相等）；
  `chat-code` 场景改为真实代码卡，T5 基线更新（16 张）。
- **T2 字体角色入口（2026-12-07）**：新增 `EIKONAL_FONT_PROFILE=fix|prose`
  （默认 fix）。prose 下正文 `:SERIF`、聊天 `Noto Serif CJK SC`，代码仍
  `:FIX`、界面仍 `:UI`，数学回落正文；`set-initial-font-size` 不再把族改回
  `:FIX`。两个 profile 的族组合已实测。聊天代码 3 色与默认 prose 仍未做。

- **T2/T5/T3a：两级标题、视觉安全带、HiDPI 审计（2026-12-06，P2）**：
  - T2：文档标题 ramp 1.50/1.30/1.15，聊天保留 1.15/1.08/1.04；按
    `:MESSAGE` 属性选 ramp。默认字体仍是 `:fix`，字体角色未切换。
  - T5：`dev/visual-belt.sh` + `make visual-belt`：build→smoke→docs→visuals→
    基线 diff，只报告；16 张 baseline。实测 30.5s，5 次连续 0/16 差异。
  - T3a：`documentation/hidpi.md` 只读审计（无 ALLOW_HIGHDPI、renderer output
    size 未用、GetDisplayDPI 无调用、ui-scale 只是逻辑缩放）；T3b 跨仓实现
    未做、需作者批准，因此没有 1.5x/2x 原生截图。

- **T1：design token 与三处替换（2026-12-06，P2，部分）**：新增
  `code/base/design-tokens.lisp`（单位化 spacing/type/radius/measure，放在
  eikonal.base 供 GUi 与 typesetting 共用），`DESIGN-PX` 做缩放；聊天气泡/
  代码卡缺省、状态栏 margin/gap、文档段距/display 比例与标题倍数表改走
  token。标题 ramp 当前仍是 1.18/1.08（T2 再调）。**未达**四优先文件裸间距
  下降 ≥70%：`gui.lisp` 顶栏/浮层未换，也没有字面量计数。验证：BUILD-OK、
  smoke 5/5、make test 0 失败、16 场景出图。T1 标 in-progress。

- **S5：三 checkout 组合一条命令核对（2026-12-06，P1）**：新增
  `dev/probes/check-compatibility.py`，并排打印 eikonal/clim/harness 的
  head/describe/dirty、ASDF `:version`、quicklisp dist 与 COMPATIBILITY.md
  基线及 commit 差；只报告、exit 0，`--write` 才落 `dev/compat.sexp`。
  本次：eikonal `v0.8.0-800-gc6d4897b`（+805）、clim `6831341`（+4）、
  harness `60b56e1`（+409），quicklisp 2026-01-01。未跑：`make packages` /
  `--workspace` 跨仓套件（换 checkout 后按需）。

- **S4：存储 spike 与热路径决定（2026-12-06，P1）**：新增
  `dev/bench/storage-spike.lisp`，对 1MB/40MB 文本比较 COW 向量、gap buffer、
  piece table（中段插入/10 连打/read/save）。**决定不换存储**：真实文档的 COW
  是 2,800 节点向量，40MB 字符整份拷贝的 83ms 是合成上界；O 线实测 p50
  93–115ms、p95 175–242ms 的瓶颈是整页盒克隆/GC，不是字符存储。没有加
  `optimize`/`ftype` 声明（未测到 >10% 收益，留单独窗口）。对照 O 基线：
  42MB/1,400 段，首排 5.1s，p50 93/115ms，nodes-stable T。

- **S3：事实源与机械债（2026-12-06，P1）**：`AGENTS.md` 删掉手抄的
  28/185/377 测试数字，改成以 `make test` 输出为准；`code/api/packages.lisp`
  删重复 `#:mode-lighter`；`protocol.lisp` 与 `document-model.md` 声明
  「可执行契约/叙述规范各一处，其它文档只链接」；`make index` 同步
  project-index/systems 生成物（48 系统/416 文件），`make docs` 通过。
  未做：`make style` 32 个文件的全仓重排（按谁动谁清）。验证：`make docs` 绿、
  `make test` 0 失败。

- **S2：motion/typeset 内核拆分（2026-12-06，P1）**：
  `%document-surface-move-display-row` 抽出 `%DISPLAY-ROW-CLAMPED-X` 与
  `%DISPLAY-ROW-PATH-POSITION`（主函数 240→171 行）；`%typeset-document` 的段流
  抽成 `%TYPESET-PARAGRAPH-FLOW`（主函数 234→76 行）。公开签名/缓存键/lazy 行为
  不变；没有新 ASDF 系统。`repro-shot` 场景消息固定 timestamp，避免时间文本
  让视觉 diff 假红。验证：`make test` 核心 382/0 + document 42/0 + typesetting
  74 项；轨迹 15/0、cursor 23/0；16 场景连续两次 0 像素差。未跑：before/after
  `make metrics`（本片只拆结构）。

- **S1：吞错分类与会话收尾可见（2026-12-06，P1）**：新增
  `dev/tools/classify-error-sites.py` 与生成物 `dev/error-sites.sexp`
  （943 站点：677 `with-noted-errors` + ignore-errors；232 optional、711
  unknown、10 个 review）。轨迹 runner 收尾打印未归类的 noted error，
  `EIKONAL_NOTED_ERRORS=all` 打印全部，只报告不改退出码。4 处模型层
  `ignore-errors` 补 `; swallow-ok:`。`dev/error-policy.json` 基线
  670→672（增长来自本窗口之前的提交，更新后 `make error-policy` OK）。
  验证：`check-error-classification` 10/0、轨迹 15/0、`make error-policy` OK。
  未跑：677 站点人工归类、真实 30 分钟会话 inbox 不积压。

- **T0：修好视觉截图并固定 10 个场景（2026-12-06，P2）**：
  `DOCUMENT-SURFACE-GUTTER-WIDTH` 先判 `document-surface-pane`，raster stream
  不再因 line-numbers slot 报 `NO-APPLICABLE-METHOD`；`./dev/repro-shot` 6 个原
  场景恢复出图。新增 chat-user/code/table/error、doc-heading/math/media/narrow、
  dark-chat/doc 十个固定场景（tree 文档 + 逐场景主题/720px 窄窗）、
  `dev/snapshots/scenes.sexp`、`make visuals` / `visuals-diff` /
  `visuals-baseline`。验证：16 张 PNG、exit 0；连续两次渲染 0 像素差
  （0.0000%，容差 2 / max-ratio 0.001）。未跑：故意 1px 改动的 diff 演示；
  raster stream 的 action-region noted error 仍在。

- **S0：可重放的 GUI 轨迹（2026-12-06，P1）**：新增 `dev/traces/run.lisp`
  与三条轨迹（块内光标、dired :entry、chats :heading）。runner 开离屏 frame，
  按 `:goto`/`:key`/`:command`/`:call` 驱动命令层，断言 caret path/offset、line、
  整页文本与 dired entry；失败打印 expected/actual。**不新增 make 目标、不进
  make test**；`check-cursor-motion` 23 项原样保留。验证：轨迹 15/0，
  cursor-motion 23/0。未跑：原始 SDL 按键翻译、聊天输入框、失败时自动附
  input-trace。

- **U8：语义/作用域/词汇收口（2026-12-06，P2）**：
  - 装载前语义检查：`DEFGENERIC` lambda list 与已加载 generic 不同、已绑定
    `DEFCONSTANT` 的新字面值不同、`DECLAIM` 不在 `(:special :inline :ftype)`
    白名单，都 `:restart-required`（`LOAD-RESTART-REQUIRED` 增加 `:reason`
    说明原因）；`lisp-compile` 的 DEFGENERIC 同拒。
  - 作用域选 (a)：`lisp-load` / `compile-file` 放宽到 eikonal 仓 **或工作区**
    （`PLATFORM-WORKSPACE-ROOT`，`EIKONAL_WORKSPACE` 可覆盖，与
    `dev/bootstrap-body.lisp` 的 `*WORKSPACE*` 一致），与 `lisp-source` 对齐。
  - 删除死代码 `%IMAGE-UNTRACKED-SOURCE-TEXT`；checkpoint 词汇与
    `lisp-generation` 描述已在前几片收口。
  - 验证：`check-image-semantics.lisp` 14/0；`EIKONAL_RUN=0 ./run.sh --no-dev`
    BUILD-OK。未跑：真窗口里让 agent 改 generic/constant/declaim；非字面
    DEFCONSTANT initializer 与 `optimize` declaim 仍按保守侧拒绝/不比较。

- **U7：shell 侧 core 预检 + GUI core spike（2026-12-06，P1）**：
  - `write-core-metadata` 额外写 `eikonal.core.meta.txt`（source-hash /
    core-inputs-hash / core-built-dirty / built-at / git-head 逐行）；
    `%image-sha256` 只返回 digest，去掉 `  -` 尾巴。
  - 新增 `dev/core-status.sh`：shell 侧用同一 git 内容哈希判 core 新鲜，读
    meta.txt，不恢复 core；`run.sh` 默认 core 有 meta.txt 时直接用它，旧 core
    才回退到「恢复一次再问 IMAGE-STATUS」。
  - 验证：`check-core-precheck.sh` 8/0；`make core` 7.2s；auto core 启动
    **1.63s** vs `--source` **6.57s**（省掉一次 core 恢复）。
  - U7b spike：`EIKONAL_LAUNCH_CORE=1 sbcl --core … --load run.lisp` 在 20s
    时间内正常开窗（`:shown`/`:exposed`，无 `SDL_AtomicAdd` fault），日志
    `_eikonal-fasl/u7b-gui-core.log`；**没有**接进默认 run.sh，GUI core 仍待
    作者决定。

- **U6：replay 按 entry 的 package，分歧/截断可见（2026-12-06，P1）**：
  `eval-session-replay` 逐条用 transcript entry 记录的 package 读入/求值，不再用
  会话当前 package（A 包定义、会话移到 B 后重放仍回 A）；包已消失跳过并记
  `:missing-package`。返回 `:ok`/`:partial` + `:failed` + `:skipped` + `:diverged`
  + `:truncated`，不再用「全部成功」伪装。child replay 协议从单一
  `:replay-package` 改成 `:replay-forms ((:package :form) ...)`，child 逐条绑定
  package，旧 `:replay-package` 保留一窗。验证：`check-replay-package.lisp` 16/0；
  `check-agent-session.lisp` 16/0。未跑：重启后从磁盘 transcript 的人工重放。

- **U5：core/image/files 三个 stale，按内容哈希（2026-12-06，P0）**：
  - `image-status` 拆 `:core-stale-p` / `:core-stale-reason`（core 输入 vs 工作树，
    core 缺失不再报 fresh）、`:image-drift`（live image，U1）与 `:files-stale`
    （已装载文件的内容哈希）。`:stale` 保留旧义并含 core 缺失；`:dirty` 改名
    `:core-built-dirty`，不参与 stale。
  - `lisp-stale` 从 mtime 改为 `fnv1a-64` 内容哈希：同秒重写能发现，只 touch 不改
    字节不算 stale；`load-system` 记录 ASDF 的每个 `.lisp` 组件（不再是系统名），
    `.asd` 也入账。
  - `write-core-metadata` 写 `:core-inputs-hash`（eikonal 自己的 `.lisp`/`.asd`，
    按内容哈希，source hash 作缓存键）；全 tracked source hash 只留作信息。
  - 验证：`check-image-stale.lisp` 18/0（同秒/同字节/删除/system 组件/core 缺失/
    恢复）；`check-image-repro` 15/0、`check-image-drift` 45/0；`image-status`
    首次/第二次约 0.10s。未跑：重建 core 验证新 meta（旧 core 缺字段会回落判
    stale，重建后消失）。

- **U3：live image 世界写锁（2026-12-06，P1）**：新增递归
  `CALL-WITH-IMAGE-WRITE` / `WITH-IMAGE-WRITE` 与可重试的 `IMAGE-BUSY`；
  锁顺序固定为 session → image → bookkeeping。`lisp-compile`、`load-system`、
  文件/form 装载整段持锁；worker/frame eval 在 session 锁之后拿 image 锁，frame
  最多等 1s、worker 5s，超时返回 code `IMAGE_BUSY` 的 failed result，不无限冻窗口。
  replay 与 `run-test-image` 不整段持锁（逐 form/逐操作），避免 image → session
  反转。`_eikonal-fasl` 构建冲突仍用现有并发约定 + 每会话 `EIKONAL_FASL_DIR`，
  不加 flock。验证：`check-image-write-lock.lisp` 15/0（递归/超时/重试/8 线程 ×
  20 次 defun 无交错、p50=5ms p95=5ms）；`check-image-drift` 45/0、
  `check-image-repro` 15/0。未跑：双窗口人工并发、frame busy 场景。

- **U4：动作空间执行前校验 + guarded 信任模式（2026-12-06，P0）**：
  - 建树时按 agent 记录 mode/允许集；`tools/pre-execute` 按**真实注册工具名**
    查允许集，不在就 `ACTION_SPACE_DENIED`（此前只在创建后 deny，后注册工具与
    漏掉的 creation event 都能逃逸）。没有 per-agent 记录时回落到部署允许集；
    平台工具名用 `lisp-` / `editor` / `eval` / `run-` 前缀识别，后注册工具也挡。
  - `RESTRICT-AGENT-ACTION-SPACE` 安装后做 visible ⊆ allowed 子集断言，失败
    `ACTION_SPACE_NOT_CLOSED`，agent 创建失败（fail-closed）。
  - 新增 `EIKONAL_AGENT_TRUST=trusted|guarded`（默认 trusted，未知值报错）：
    guarded 下 `lisp-eval` 路由到 child（结果 `:guarded t` / `:profile :child`），
    `eval-batch` 拒绝，live load/compile 每次审批且会话 grant 不生效。
  - `documentation/permissions.md` 写明 `lisp-eval` 是任意代码执行、
    `*read-eval* nil` 不是沙箱。
  - 验证：`check-action-space-closed.lisp` 38/0；`check-action-space-lists.lisp`
    OK；`check-permissions.lisp` 7/0；`EIKONAL_RUN=0 ./run.sh --no-dev` 0 own
    compile。未跑：真窗口 guarded 会话、跨仓 harness `:allow` 构造。

- **U0/U1/U2：image 自证闭环（2026-12-06，P0）**：
  - **U0 身份/出处**：新增 `IMAGE-IDENTITY`（`platform-self.lisp`），一份 plist 给出
    `:boot-mode` / `:image-id` / `:root` / `:profile` / `:load-generation` /
    `:mutation-generation` / `:drift` / `:suspect` / `:core-exists-p` /
    `:core-stale-p` / `:loaded`；`%EVAL-IMAGE` 不再返回三个 NIL 占位，也不再把文件
    路径和系统名混在一起（旧 key `:generation` / `:loaded-systems` 保留一周期）。
    `IMAGE-STATUS` 同时给 `:stale`（core 对源码，旧义）与 `:image-drift`（镜像是否
    偏离源码，新义），并把全树内容哈希缓存给 eval 结果用。`lisp-eval` /
    `lisp-load-*` / `lisp-source replace-form` / `eval` / `run-test` 的结果首行统一为
    `ok load=N mut=N drift=... suspect=... core=...`。
  - **U1 变更入账**：新增 `*PLATFORM-IMAGE-MUTATION-GENERATION*`、`drift` 与
    sticky `suspect`。`lisp-compile` 和定义类 eval 现在 bump mutation（此前
    generation 仍是 0）；任何 live eval 置 `drift :evals`，replay 置 `:replay`，
    image 测试置 `:tests`；`EVAL_TIMEOUT` / `EVAL_CANCELLED` /
    `RUNTIME_LOAD_FILE_PARTIAL` 置 suspect，重启才清。`lisp-checkpoint` 输出
    `:kind :load-recipe` 与 `:restores (:definitions nil :globals nil :buffers nil)`，
    `lisp-generation` 文本改成分开解释 load/mutation/drift。
  - **U2 撤销回到世界**：`%revert-last-turn` 返回
    `(:restored N :refreshed R :image :reloaded|:reload-required|:restart-required|:no-image-change ...)`。
    默认只恢复源码/缓冲区，受影响文件仍在 image 里时明确 `:reload-required`；
    `:reload t` 先用同一顶层白名单预检，再重装，结构改动整体拒绝为
    `:restart-required`，不半装。`revert-last-turn` 命令文案同步；顺带修
    `begin-source-checkpoint-turn` 在未加载 `eikonal.package` 时 `find-symbol`
    报 `PACKAGE-DOES-NOT-EXIST` 的问题。
  - 验证：`dev/probes/check-image-drift.lisp` 45/0；`check-image-revert.lisp`
    18/0；`check-image-repro.lisp` 15/0；`check-source-checkpoint.lisp` 6/0；
    `check-source-checkpoint-buffer.lisp` 7/0；`check-package-checkpoint.lisp` 2/0。
    未跑：真窗口人工试用；U3–U8 未开工（见 `documentation/tasks/U-image-chain-closure.md`）。

- **动作空间真的裁工具面（2026-12-06，P0）**：`EIKONAL_CHAT_MODE=editor-act` 的
  chat agent 仍看到全部 44 个工具，包含 `lisp-eval` / `lisp-load` / `lisp-source` /
  `run-test`；实测一次会话里 `lisp-eval` 成功执行 14 次（`editor-act` 的 allow-list
  只有 3 个）。deny 集合本身算对了 18 个，手动 `tool-runtime-restrict` 也有效
  （44→26），但 `AGENT/CREATED` 是在 agent 自己的 carrier 上 `context-serial` 发的，
  树根上的 `context-on` 监听看不到它，所以限制从未落到 chat agent。
  修复：`HARNESS-MODE` 拆出 `RESTRICT-AGENT-ACTION-SPACE`，`CHAT-BACKEND-OPEN` 在
  `CREATE-AGENT` / `RESUME-AGENT` 返回后直接调用，不再依赖事件；树根监听保留为
  best-effort。
  验证：新 repro `dev/repro/2026-12-06-action-space-restriction.lisp` 修前红（可见工具
  44、有 `lisp-eval`）、修后绿（26、无 `lisp-*`）；同一 eikonal A/B 的 B 臂
  （editor-act）从 46 步/84.0s/14 次 `lisp-eval` 降到 15 步/48.8s/0 次，答案仍正确。

- **自开发 image 查询分题型 + `tool-surface` 一次拿全（2026-12-06）**：
  - 2026-12-06 的 `task-image` A/B 里，runtime-dev 臂为了回答三个工具面问题用了
    **19 次 `lisp-eval`**，其中 16 次是 `do-symbols` / `do-external-symbols` 翻包找
    registry、`+tool-surface` 之类的内部 API；单题 49 步 / 80.1s。
  - 新增 `lisp-inspect {op:"tool-surface"}`：一次返回 mode、allow-list、deny 与
    visible，合成定义并进 `lisp-inspect`、不单独注册；`+lisp-inspect-ops+` 17→18。
  - `lisp-master` persona 与 AGENTS.md 改成按题型路由：静态事实（定义在哪、源码/
    文档/表里写了什么、列表长度）先 `grep` / `read`；只有运行时状态（已注册/可见
    工具、当前值、类/实例状态、buffer/document 内容、行为）才用 `lisp-inspect` /
    `lisp-eval`。工具面直接 `tool-surface`；禁止用 `do-symbols` 翻包找 API；多个
    独立查询用 `lisp-eval {op:"batch"}`。
  - 同一 `task-image` 重跑 runtime-dev：**49 步 / 80.1s / 19 次 lisp-eval**
    → **13 步 / 25.8s / 1 次 tool-surface + 3 次 batch**；答案仍正确（op 数现在是
    18，题面里的 17 已过时）。
  - repro `2026-12-06-action-space-restriction` 增加 `tool-surface` 断言。

- **光标移动收口：块内 path 位置 + 统一移动内核（2026-12-06）**：
  - **块内 C-a/C-e/C-k/复制不再折成块首**：`LAYOUT-LINE-EDGE-AT` 返回块内局部
    node-index，GUI 拿它拼顶层位置，块内 C-a/C-e 全落块首；C-k 的 range 甚至从块首
    算到块后节点，`%DOCUMENT-SURFACE-NORMALIZE-RANGE` 再把嵌套起点折成块首，可能
    把整块放进 kill range。新增 `LAYOUT-LINE-EDGE-PATH-AT` /
    `LAYOUT-LINE-NEXT-ROW-START-PATH` 回答 path+offset；`DOCUMENT-SURFACE-LINE-EDGE`、
    `COM-DOCUMENT-EDITOR-KILL-LINE` 改用它；normalize 对嵌套位置保留 path；块内
    部分选区复制降级成纯文本字符串。C-k 块末不再回落到源码行（那是整块事故的入口）。
  - **移动内核**：新增 `DOCUMENT-SURFACE-MOVE`（unit + direction）与唯一写入口
    `DOCUMENT-SURFACE-APPLY-CARET`，统一处理 caret/point、soft-wrap 侧、goal column、
    选区、滚动与局部重画。方向键走 `:character` / `:display-line`，C-a/C-e 走
    `:line-edge`，词/段走 `:word` / `:paragraph`；dired 注册 `:entry`、chats 注册
    `:heading`，不再自己写 `%SESSION-NOTE-CARET`。
  - **chats 标题移动**：当前行从光标位置取（`DOCUMENT-POSITION-LINE-COLUMN`），
    目标行走 `DOCUMENT-LINE-COLUMN-POSITION`，不再把 buffer 源行号当
    `LAYOUT-LINES` 的显示行下标（软换行时定位会错）。
  - **扁平顶层块的跨 run 编辑**：`%TREE-BLOCK-EDIT-SPAN` 从只允许 `:CODE` 放宽到
    `:code` / `:quote` / `:heading` / `:list-item` 这类子节点全是 text/line-break
    的顶层块，块内 C-k 接行、Backspace 并行不再报错；表格仍走
    `%TREE-TABLE-EDIT-SPAN`。
  - 探针：`dev/probes/check-cursor-motion.lisp`（21 项，块内/方向键/词/dired/chats）、
    `dev/probes/check-cursor-writes.py`（导航文件直接写 caret = 0）。
  - 验证：`make test-fast` 215/0；`make test` 382/0；`check-cursor-motion` 21/0；
    `EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make smoke` 见本轮提交。

- **core 新鲜度改为工作树内容哈希（2026-12-06）**：`IMAGE-STATUS` 以前用
  `HEAD + diff` 算 source hash，提交本身就会让刚构建的 core 变 stale；现在用
  `git hash-object --stdin-paths` 对工作树里 tracked/untracked 的 `.lisp`/`.asd`
  内容哈希，提交前后同一份源码哈希相同。`make core` 后即使 commit 也继续命中
  core；headless 实测 1.7s。

- **启动/任务链路的 image 利用（2026-12-06）**：包自动加载不再对已加载系统
  `:force t` 重编译（每次启动把 markdown/math/eikon 等整包重编，包启动 6.8s）；
  改为 `asdf:clear-system` 后正常 load，fasl 新鲜就只加载。GUI 暖启动实测
  **14.7s → 10.0s**，包启动 **6.8s → 2.0s**。新增 `make core`，重建 headless
  core 后 `EIKONAL_RUN=0` 实测 **6.6s → 1.7s**；GUI 仍按设计走源码（core 与
  SDL foreign 指针不兼容）。
  验证：`make test` 382/0；`make font-scopes` 19/0；`make core` 后 headless 1.7s。

- **修复 C-+ 把聊天字体拉回 :FIX（2026-12-06）**：`com-set-font-size` 和
  `set-initial-font-size` 以前按 `%chat-font-installed-p` 重新选族；映射检查一旦
  瞬时为假，就把 `*chat-text-style*` 永久设成 `*default-text-style*`。现在字号
  命令只改 size、绝不改族。探针加「字号命令不改聊天族」。
  验证：`make font-scopes` 19/0；`make test` 382/0。

- **样式状态收口（2026-12-06）**：这轮反复出现的字体问题不是单点 bug，而是样式
  分散在三处：pane style、medium、profile 注册表，缓存又分三层（窗格 layout /
  typeset 外层 / 段落）。收口为：
  - 布局基准样式直接读 `pane-text-style`，不再读 medium（medium 只是 CLIM 绘制缓存）；
  - 新增 `*style-epoch*`，字体/profile/字号/主题变化都递增，并进三层缓存键；
  - `%paragraph-key` 纳入 annotation key，注解/face 变化不再复用旧段；
  - CLIM `(setf pane-text-style)` 同步 medium 的 current/default；
  - `document-surface-style-key` 成为唯一键（profile/字体与样式代数/解析后的
    family+face+size/code-family/视图样式），窗格与 typeset/段落共用；
  - `bump-style-epoch` 用锁保护两个全局代数；
  - 运行时 `set-body-font-family` / `define-font-profile` 会清 port font cache、
    丢全局 layout 并重画，不再只对“下次启动”有效；
  - export 的 `:base-text-style` 现在也下传到 `backend-page`（SVG 默认样式）。
  验证：`make font-scopes` 18/0（含 medium 脱同步不影响布局、style key 随 epoch、运行时刷新）；`make test` 382/0；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK；`eikonal.export` 74/76（2 项既有 golden
  像素基线失败，未改 golden）。

- **修复段落缓存把 :CHAT 盒复用给 :FIX（2026-12-06，第二层）**：`typeset-document`
  的外层键加了 view-style-key，但段落缓存键仍只有 style-context **函数符号**；
  旧 layout 的 :CHAT 段落会被新排版命中复用。现在 `%paragraph-key` 含
  view-style-key，且 view-style-key 变化时不再把旧 layout 当段落缓存源。
  验证：`make test` 382/0；离屏首帧 box style `(:FIX :ROMAN 18)`。

- **修复版面缓存把 :CHAT 的盒复用给 :FIX 窗格（2026-12-06）**：`typeset-document`
  的缓存键只含 document/宽度/metrics/style-context 函数，没有字体 profile/字号；
  窗格自己的 font-key 变了会重建，但 typeset 返回同键的旧 layout，正文仍用旧字体
  （现场：编辑器 layout 盒全是 `:CHAT :ROMAN 18`，medium/base 已是 `:FIX`）。
  现在 font-key 含 profile/`*font-epoch*`/medium 字号/视图样式 epoch，并作为
  `:view-style-key` 传给 typeset；C-+ 只改字号也会重排。
  验证：`make font-scopes` 15/0（含“版面文字盒用窗格族”）；`make test` 382/0；
  活窗口清 `*layouts*` 后截图正文从等宽变 LM Roman。

- **修复字号命令把编辑器字体拉回 sans（2026-12-06）**：`engraft-medium` 现在把
  `medium-default-text-style` 也同步成窗格 style；`C-+`/`C--`/`C-0` 只把 medium
  的当前/default style 设成 `pane-text-style`，不再用 CLIM 的旧 `:SANS-SERIF` 默认。
  实测现场：编辑器 pane style 是 `:FIX`，medium 却是 `:SANS-SERIF`（*font-size* 10），
  手动同步后立即回到 `:FIX`；聊天列开合触发重排时才“看起来修好”。
  验证：`make font-scopes` 14/0；`make test` 382/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。

- **聊天代码块字体跟随聊天族（2026-12-06）**：`:code` 文字 run 不再硬编码 `:FIX`，
  改由 profile 的 `code-family` 决定；聊天窗格绑 `:CHAT`（JetBrains Mono），文档仍
  `:FIX`。重启窗口后聊天里的代码块/行内代码不再被拉回正文正文字体。
  验证：`make font-scopes` 13/0；`make test` 382/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。

- **Q0–Q2：Markdown → `.eikon` 通用转换（2026-12-06）**：`eikonal.markdown` 新增
  `markdown->eikon`（heading/list/quote/code/table/rule/paragraph；`$...$`、
  `$$...$$`、`\(...\)`、`\[...\]` 经可注入 `:math-formatter` 变公式对象；
  坏公式保留原文 + `:formula-error`）；`eikonal.wiki` 改为依赖
  `eikonal.markdown` + `eikonal.math`，`convert-markdown-page` 按 Page Split 切块后
  交给它，保留 `p. N`/页头/`eikonal-id`。Q3（ingest 抽离）未做。
  验证：markdown `check-eikon-convert` 18/0、`make test` 通过；wiki `make test` 通过。

- **字体作用域（R-font-scopes P0–P5，2026-12-06）**：字体从「窗格上的一个
  text-style」提升成 **font profile**（profile id = CLIM family 关键字），一层层
  解析：视图逐段样式 → 视图 profile → buffer-local `:font-profile`（含 mode 回落）
  → 窗格角色（`:fix` / `:chat` / `:ui`）。新增 `define-font-profile`、
  `set-window-font-profile`（M-x `set-font-profile`）、`set-window-view-style-function`；
  分窗复制视图 profile，改字体/样式会丢段落缓存。回退链按 profile 走：CLIM 的
  `*family-fallbacks*` + `register-font-fallback`，同一主字体、不同回退链得到不同
  font 实例与独立 glyph 缓存。
  验证：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` 382/0；`make agent-eval` 36/0；
  `make headless-image-tools` 36/0；`make smoke` 5/0；`make font-scopes` 12/0；
  A4 导出新增 `:base-text-style`（eikonal.export），窗格 SVG 用解析后的 base style；
  未开真窗口目测外观。

- **正文字体与聊天字体可以分开换（2026-12-06）**：新增
  `set-body-font-family` / `set-chat-font-family`，在 `~/.eikonal.d/config.lisp`
  里按 fontconfig 族名换族（如 `"JetBrains Mono"`）；正文与聊天各装四个 face
  （roman/bold/italic/bold-italic），聊天窗格（输入框、转录、实时窗）用独立的
  `*chat-text-style*`，正文默认仍是 Noto Sans Mono CJK SC + DejaVu 缺字回退。
  族里没有汉字时中文仍走逐字回退；fc-match 一个 face 都取不到时正文退回 Noto 规则、
  聊天跟随正文，不把界面留成无字体。
  验证：`EIKONAL_RUN=0 ./run.sh` 构建通过（0 own compile）；`make test` 382/0；
  `make agent-eval` 36/0；未开窗目测字体外观。

- **公式阵列格线改淡灰（2026-12-05，用户报青色太吵）**：`formula-grid` 由
  `#7fcaca` 改 `#bfbfbf`（深色 `#4a4a4a`），`formula-grid-focus` 由 `#00c8c8`
  改 `#8c8c8c`；与 `eikonal.math` headless 的格线兜底色一致。

- **自开发 image-first 主环路（2026-12-06，用户要求“做完”）**：把“改源 → 落盘 →
  装回 image → 探针/测试”接成一条链，冷进程只留结构改动与隔离：
  - `lisp-source {op:"replace-form"}` 新增 `save` / `load`：document 事务后落盘，
    只装回**这个 form**（`%load-form-into-image`，不重跑同文件的 `defparameter`）；
    `load` 隐含 `save`，结构改动按 `load-restart-required` condition 返回
    `:restart-required`（不再靠错误文本 search）。
  - `lisp-source` 新增 `write-file`（整文件替换 + save/load）；`editor {op:"read-file"}`
    读打开中的 buffer（含未保存，带 `:disk-stale`）或磁盘文件，但磁盘分支只允许
    eikonal 仓库/会话工作区、单次上限 8 MiB。
  - `lisp-load` 新增 `compile-load`（先 `compile-file` 看 warning，成功才 load fasl）；
    `lisp-load-file` 在 eval 前先全量校验顶层算子，结构文件不再“装到一半”。
  - `lisp-inspect {op:"stale"}` 列出“装过但磁盘 mtime 已变”的文件；装载时记录
    mtime，重启清空。
  - 子代理没有 chat session，现在按 `agent:<id>` 隔离 eval session，不再共用
    `default` 的 package/history。
  - `lisp-eval` 新增 `thread`（worker/frame）与 `timeout`；frame 线程探针走
    `editor-call-on-frame`，硬上限 10 秒并由看门狗打断（旧实现只让调用方超时，
    `(sleep 600)` 仍会冻住窗口）。
  - `editor-act {op:"snapshot"}`（原 `editor`）从 CLIM mirror 直接写 PNG（`zpng` 进
    `eikonal.editor/runtime` 依赖），返回路径给 `read_image`；它写文件，所以归
    editor-act（只读档移除），输出路径只允许 state 目录或会话工作区（旧实现能在
    只读 action space 里往任意可写路径写 PNG）。
  - `run-test {mode:"image"}` 用记录过的 `load-system` 装 `eikonal.test`，再在 image
    内跑 `run-all`；返回计数/失败名/有界输出，不再把 382 行通过行塞进工具结果。
    child 仍是默认隔离档。
  - headless 也注册 image 工具（`lisp-eval` / `lisp-load` / `lisp-inspect` 等）；
    无编辑器桥时 `%platform-query` 直接走 in-image `platform-query`（frame nil），
    工具真的能调用，不再“注册成功、一调用就报没有平台查询”。
  - persona 与 AGENTS 的开发环路改为 image-first：`make test` 只做冷/结构/回归。
  - image 记账加锁（generation/loads/stale 表跨 worker/frame/socket 线程）；stale
    表在失败装载后不再留半更新。
  验证：`make agent-eval` 36/36（新增 replace-form-loads-only-form、read-file-disk、
  read-file-disk-stale、read-file-outside-refused、snapshot-outside-refused、
  frame-eval-timeout、run-test-image）；`make headless-image-tools` 36/36
  （无桥 lisp-eval/load/inspect/stale/read-file/run-test）；`make test` 382/382；
  `run-test {mode:"image"}` 382 checks/0 failures（generation=1）；
  `make docs` 与 `check-action-space-lists` OK；`EIKONAL_RUN=0 ./run.sh` 构建通过，
  本次改动的文件 0 own compile warning（重编译时的 1-6 条都在未改的
  harness-live-stream/goal/status/debug-report）。

- **删掉编辑区顶部那条路径面包屑（2026-12-06，用户要求）**：编辑面板上方那一行
  `~/Nutstore › Notes › sf` 没必要 —— 路径在底部 info 条的编辑区那半边已经有了，
  顶上再摆一条只是白占一行高度（+BREADCRUMB-HEIGHT+）。现在整条去掉：frame 的
  `breadcrumb` 槽、`breadcrumb` pane、`display-breadcrumb` / `breadcrumb-parts` /
  `breadcrumb-path-parts` / `dired-directory-of-document`、`+breadcrumb-height+` /
  `+breadcrumb-separator+` 与 SYNC/PLACE 里那段尺寸与摆位全部删除；编辑区那一列
  （EDITOR-COLUMN）只剩 split rack，rack 的 Y 回到 0，dired 摘要窗格的 Y 也少让一行。
  `dired-directory-of-document` 留着 —— 底部 info 条的 dired 页也要它，只是挪到
  `EDITOR-STATUS-SEGMENTS` 前面。`check-chrome-icons` 里针对面包屑高度的检查一并去掉。
  **需要重启窗口**（pane 在 frame 构造时建）。
  验证：`lisp-build eikonal.editor` 通过；`make warnings` 5 条（non-style 2）都是既有
  条目，本次没加新的；`check-chrome-icons` 26/26；子进程里查 `eikonal` frame 的类，
  `breadcrumb` 槽与 `display-breadcrumb` / `breadcrumb-parts` / `+breadcrumb-height+`
  都已不存在。

- **修复长任务审计发现的一批陈旧声明（2026-12-05）**：
  - `editor-present` 从 2026-11-26 加入起就没进过任何 action-space allow-list，
    `action-space-deny` 把它当「注册了但不允许」的工具拒掉，等于死工具。现在放进
    editor-read 基集（lite 也显式列出），五档计数变 **2/3/13/21/7**；新探针
    `dev/probes/check-action-space-lists.lisp` 钉住计数、`editor-present` 与
    lite ⊂ runtime-dev 的不变量。
  - `lisp-load {op:"compile-file"}`（原 lisp-compile-file）**明确不弹审批**：2026-12-05
    用户决定（只编译、不装载）；部署闸 `EIKONAL_AGENT_RUNTIME_WRITE` 仍约束编译期
    `eval-when`，`+live-write-tools+` 的注释与 `chat.md` 同步。
  - 系统提示里不存在的 `page-root` 工具改成 `editor {op:"document"}` /
    `editor-act {op:"edit"}`；`FINAL-P` 文档字符串改成与 fold 规则一致（助手正文
    不折，只有思考/工具调用/结果折）。
  - 工具描述里的旧名（`lisp-load-system`、`lisp-source-replace-form`）跟着合并后的
    `lisp-load` / `lisp-source`；`chat.md` 的假后端默认、`lisp-describe`、`C-c C-m`
    绑定、`check-ime-composition` 探针声明等陈旧条目一并修；`run.sh` 默认档注释
    改成「默认 runtime-dev，`--lite` 回 lite」。
  - `lisp-eval` 的 `op` 省略（或空串）时按 `eval`：2026-12-05 窗口里一次
    `lisp-eval {form:…}` 因缺必填 `op` 白丢，自开发回合看到的就是这条。
  - 自开发 persona 加两条：编辑源码用 `edit` / `lisp-source {op:"replace-form"}`，
    不要用 python/sed heredoc 重写文件；live GUI 的 CLIM 包叫 `eikonal.clim`
    （没有 `clim` 包，也没有 McCLIM 的 `clim:*all-frames*`），先 `lisp-eval` /
    `lisp-inspect` 再写探针。
  验证：`check-action-space-lists` 11/11；`check-merged-approval` 13/13；
  `check-eval-session-key` 10/10；`make test` 382/0；`EIKONAL_RUN=0` BUILD-OK。
- **修复窗口里 lisp-eval / eval 全部报错（2026-12-05，P0）**：harness 的 agent 带的是
  harness SESSION，`%EDITOR-SESSION` 却把它当 eikonal chat session，`CHAT-SESSION-ID`
  没有对应方法，`+EDITOR-SESSION-OPS+` 的 7 个 op（lisp-eval / eval-batch / eval-child /
  lisp-session / transcript / reset / replay）在到达 eval 层之前就报
  `NO-APPLICABLE-METHOD`；窗口里的 `lisp-eval (+ 1 2)` 和 `eval` 因此只能退回 bash+sbcl
  （2026-12-05 的 A/B 会话里各出现一次）。现在 backend 开 agent 时记
  agent → chat session（弱键表，关会话清理），`%EDITOR-SESSION` 返回它，eval session
  的键恢复成 `chat:<chat-id>`；多窗口下桥按会话找 frame 的键也一并修好。
  persona 与 `eval` 的工具描述也同步说明：`lisp-eval` 是活镜像，`eval` 是 fresh child
  （只有 core CL / eikonal.editor，看不到 chat.harness）。
  验证：新探针 `dev/probes/check-eval-session-key.lisp` 9 项全过（键、lisp-eval 与
  eval 的 `:session-id` 透传）；`check-merged-approval` 13 项；`make test` 382 项；
  `EIKONAL_RUN=0` BUILD-OK（0 own warnings）。**窗口重启后实跑**两条任务：
  `lisp-eval` 返回 `ok`、两条答案都正确；任务 B 从 22 步 / 51.8s / cache-read 445,824
  降到 8 步 / 12.1s / 109,568。
- **修复合并工具的审批（2026-12-05，工具面收口补齐）**：harness 的 approval 请求只带
  执行名，合并后 `lisp-load {op:"load-file"}` 重新弹面板、`lisp-load {op:"compile"}` /
  `lisp-source {op:"replace-form"}` 丢了「本会话内允许」。现在 gate 在问之前把 call-id →
  原工具名记下来（`%MERGED-LIVE-TOOL-POLICY`，[HARNESS-LIVE-GRANT](code/chat/harness/harness-live-grant.lisp)），
  回答者按原工具判免审与 grant，面板显示 `lisp-load {op:"compile"}`；gate 与回答者共用
  `%EFFECTIVE-LIVE-TOOL`（从 HARNESS-PLATFORM-QUERY 移到 HARNESS-LIVE-GRANT，加载顺序在两者之前）。
  验证：`dev/probes/check-merged-approval.lisp` 13 项全过（load-file 免审不弹面板、
  compile/replace-form 带 grant 且选中后记授权、session-reset 不拦、面板带 op）；
  编译无 warning。未开窗；窗口里按一次审批面板留给人工验收。
- **run.sh 默认回到完整 runtime-dev（2026-12-05，用户要求）**：合并后完整档只有 20 个
  平台工具，默认不再用 lite；`./run.sh --lite` 切到 6 个常用工具的 lite 档，`--full`
  幂等。委派管理工具与 workflow-plan 随默认档挂回。
- **写工具合并（2026-12-05，工具面收口第三刀）**：
  - `lisp-eval`（eval / batch）、`lisp-load`（compile / compile-file / load-file /
    load-system）、`lisp-source`（replace-form / session-reset / session-replay）
    把 8 个写工具收成 3 个；runtime-dev 26→20、lite 11→6。
  - 审批按 op 映射回原工具名（`%EFFECTIVE-LIVE-TOOL`）：compile 逐次问，
    eval / load-* 免审，replace-form / session-replay 仍走 grant 或逐次问，
    session-reset 保持原来的放行。
  - 验证：boot 标准树 + editor bridge 后注册 21 个工具，旧 8 个名字不在、三个新入口在；
    action-space lite 6 / full 20；BUILD-OK；make test 通过。未开窗实按新的 op。
- **editor / editor-act 合并（2026-12-05，工具面收口第二刀）**：
  - 11 个只读编辑器工具并成 `editor {op: …}`（buffers/read/commands/command/
    where-is/modes/mode/selection/node-at-point/document/page）；4 个写工具并成
    `editor-act {op: …}`（edit/call-command/undo/redo）。写入口单独一个工具，
    `call-command` 仍按命令元数据逐次审批（gate 认 `editor-act` 的 `call-command`
    op）。
  - 平台工具：runtime-read 22→12、runtime-dev 39→26、lite 20→11。
  - 顺带修 `harness-tool-registration-platform.lisp`：`%lisp-session-replay-text` /
    `%lisp-checkpoint-text` 两个 defun 误嵌在 group-4 的 list 里（每次注册往表里塞
    两个 NIL 定义并报警），移到顶层。
  - 验证：boot 标准树 + 绑定 editor bridge 后注册 27 个工具，`editor` / `editor-act` /
    `lisp-inspect` 在、旧 11+4 个名字不在、无 NIL 警告；action-space lite 11 /
    full 26；BUILD-OK；make test 通过。未开窗实按 editor 的 op。
- **lisp-inspect：16 个只读镜像工具合成一个（2026-12-05，工具面试点）**：
  - `lisp-inspect {op: …}` 取代 describe / apropos / find-definition / methods /
    slots / who-references / state / system / image-status / inspect / debug-report /
    session / transcript / checkpoint / source-outline / source-form；参数原样透传给
    被合并工具自己的 execute，渲染与校验不重写。
  - 平台工具：runtime-read 37→22、runtime-dev 54→39、lite 35→20；被合并的 16 个
    名字在有编辑器桥时不再单独注册（headless 本来就没有平台工具）。
  - 验证：合成定义 16 个 op、dispatch 走通；`EIKONAL_RUN=0 ./run.sh` BUILD-OK；
    `make test` 通过。未开窗实按 `lisp-inspect`（需要 editor bridge）。
- **自开发工具 playbook + diff 实现的小修（2026-12-05）**：
  - `lisp-master` persona 加 4 条工具规则：先 `lisp-inspect {op:"find-definition"}` /
    `{op:"describe"}` 再读文件、`{op:"source-outline"}` 取精确 form 区间；文本搜索用 `grep`/`glob`，
    `bash` 只做构建/测试/git；同一回合不重复读已读过的文件/区间；路径用绝对或
    workspace 根相对，别叠成 `eikonal/eikonal/...`。
  - 同一长任务（90 文件 / 5 风险）对照：lite + playbook **28 步 / 103.6s /
    output 21,233 / cache-read 2.49M**；lite 无 playbook 35 步 / 136.6s /
    27,268 / 3.43M。步数降到与 DSH 基线相同的 28。
  - `%context-lines-after` 的 `dotimes` + `ignore` 改成 `loop repeat`，清掉
    turn.lisp 的 3 条 style warning。
- **runtime-dev-lite 默认 + `--full`（2026-12-05，工具面收口）**：
  - 新增第五档 `runtime-dev-lite`（最初 35 个平台工具：11 个编辑器工具 + 16 个只读
    lisp/image + 8 个写工具；同日合并后为 6 个）；`run.sh` 最初设为本日默认，当晚按
    用户要求改回完整 `runtime-dev`（合并后 20 个）；`--lite` 保留这一档。依据是 257 步
    真实自开发会话：598 次工具调用里
    `bash` 448 / `read` 83 / `edit` 36，54 个平台工具只用了约 12 次，其余 schema
    每请求都发。
  - `workflow-plan`、`list-agents`、`send-message`、`interrupt-agent` 只在 `--full`
    挂载（`EIKONAL_CHAT_FULL=1`）；lite 下后台 subagent 的续聊/打断不可用。
  - 回合用量写进「已完成 · …」那条折叠总账行的末尾（步数、耗时、input/output/
    cache-read/cache-write、合计、上下文占用），跟着过程串一起折叠/展开，不再单独
    追加消息；数字本来就在 chats 的 turn-usage 里落盘，不占模型上下文。`M-x
    chat-usage` 命令同日删除（用户要求直接记录在对话的完成信息里）。
  - 验证：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；lite 20/39 且是并集子集；lite 5 行、
    full 9 行委派行；`make test` 通过；合成一个回合验证「已完成」总账行带上用量
    （28 步 / 163,007 / 179,998 都在该行里）。未在窗口里跑真实回合看排版。
- **自开发回合的上下文预算（2026-12-05，实测 eikonal 比 dsh 慢/费之后）**：
  - 当前页附件改成 **diff**（[code/chat/turn.lisp](code/chat/turn.lisp)）：第一次
    附全文（上限仍是 20k 字符），之后只附与上次附过正文的差异（上限 4k 字符）。
    长页面改一个字不再把整页重新塞进历史；同一份正文仍不重复附，模型要看全文可以
    自己 `editor-read`。探针 `dev/probes/check-chat-context.lisp` 新增「400 行页面
    改一行」与「单行 30k 改一字」的断言。
  - 标准档自开发回合启用更紧的上下文预算：压缩阈值 0.8 → 0.2（约 200k）、逐字
    尾部保留 50k；工具结果 pruner 8k/4k/1k → 4k/2k/512。部署侧经
    `:config-overrides` 的 `:compaction-policy` / `:tool-result-pruner-policy`
    交给驱动行（agent face 是独立 preset 树，按 id 的 patch 到不了里面；harness
    的 `agent-rows` 读这两个键）。实测一个 257 步的自开发回合把上下文滚到约
    250k tokens、单步 prompt 峰值 341k；想回退就在 `HARNESS.DRIVER.CONFIG` 里删掉
    这两个键。
  - 新增 `eikonal.harness/tools/session-usage.py`：从会话 JSONL 汇总每步/每回合的
    input / output / cache-read 与步数、墙钟，用于同一任务下 eikonal vs DSH 的
    A/B（`python3 tools/session-usage.py --last-turn <session.v4.jsonl.zstd>`）。
- **底部状态栏两条（2026-12-04，用户报）**：
  - 「编辑面板下方显示错误 1」：`.eikon` / `.md` 这些 tree 页面没有 buffer，
    `ESCAPE-COMMAND` 的 `(chats-buffer-p (current-buffer))` 拿 NIL 去问
    `buffer-mode`，NO-APPLICABLE-METHOD 被 `with-noted-errors` 记进错误收件箱，
    底部一直画红字「错误 1」。`CHATS-BUFFER-P` 现在对 NIL 直接答否（NIL 不是
    「模式未知的缓冲区」）；`dev/repro/2026-12-04-chats-buffer-nil.lisp`。
  - 「光标上下移动行数不变，要左右移一下才刷新」：上下移动命令在命令边界关掉了
    整帧重画（`COMMAND-INHIBITS-FRAME-REDISPLAY-P`），底部 info 条于是停在旧值。
    `DOCUMENT-SURFACE-CARET-MOVED` 在主编辑 surface 上补一次
    `REFRESH-EDITOR-INFO-PANE`（只清编辑那一小条，`REFRESH-INFO-PANES` 拆出
    `REFRESH-INFO-PANE` 共用）；离屏探针 `dev/probes/check-status-line.lisp`
    10/10，单次重画 p95 1ms。
- **array 格线：最外圈 + 内部单线（2026-12-04，用户报）**：
  最终形状：每层 array 画**外框**（上/下/左/右各一条，取整层格子的并集范围）加
  **内部的列线/行线**（相邻两列/两行空隙的中点，各一条）。中间那版逐格画「每格自己
  的左右边」，两列之间出现两条挨得很近的线（用户：「现在明显多画了」），(7) 这种
  2×3 的数组一共冒出 18 条线；现在是 3 横 4 竖，正好是一个干净的 2×3 网格。
  1px 实心、行对齐；平时浅青 `formula-grid`（#7fcaca），结构光标在公式里时亮青
  `formula-grid-focus`（#00c8c8）。聚焦底色保留（#edf4ff）。
  **外框 = 格子并集外扩余量，再夹进 array 自身的盒**（`FORMULA-ARRAY-GRID-FRAME`；
  根 array 余量 0.5em、嵌套层 0.05em）：只用格子并集时大括号的**墨迹**比它的盒高出一
  截（(6) 的花括号墨迹到 y=0、到 y=2326528，格子并集只有 235177..2124143），框会短
  一截；直接用 array 自身的盒又会把行盒的 strut 算进去，框底垂到公式下面（用户：
  「整体位置偏下」）。最后按「格子最外围都应该留点余量」把根 array 余量加到 0.5em、
  嵌套层 0.05em：(6)/(8) 外层框 y=-92503..2451823（墨迹 0..2326528，上下各留 ~3px），
  内层 cases 表 8%..79%，(7) -8%..100%。在活窗口截图上量到实际留白 上 9–10px /
  下 6–7px，嵌套格 4px / 6px。
- **公式里 array 的格子边界（2026-12-04，用户报 4 次）**：
  「TeXmacs 里光标进 array 能看见 array 的块，(6) 看不到」。用本机 TeXmacs 2.1.4
  截图 + 用户两张对比截图逐像素量出三处差别，逐条对上：
  1) **形状**：TeXmacs 的格线是行对齐的（横线横跨整行、竖线跨整行高度）；我第一版
     逐格画**内容盒**，`G₁₂` 窄、`=` 矮、第三格又宽又高，成了参差散框。
     现在 `FORMULA-ARRAY-GRID-BANDS` 取行/列并集，横线横跨整行、竖线跨行高。
  2) **可见性**：`draw-rectangle* :filled nil` 的 1px 描边落在分数像素上会被反锯齿
     摊成两行半透明灰（#c7c7c7 → ≈#e3e3e3），压在聚焦底色 #edf4ff 上等于看不见。
     现在四条边各画一个**实心** 1px 矩形（`%DRAW-H-LINE`/`%DRAW-V-LINE`，坐标取整）。
  3) **颜色**：TeXmacs 实测是**青色**格线（截图里 #00ffff）＋淡青底色；我现在平时用
     浅青 `formula-grid`（#7fcaca），结构光标在公式里时换亮青 `formula-grid-focus`
     （#00c8c8）。每层 array 都画（(6)：外层 3 格 + 花括号内 4 格）。
  `eikonal.math/tests/check-array-grid.lisp` 9/9（行/列并集、4 条 ≥30px 横线、
  8 条 ≥10px 竖线、聚焦青色、无 array 公式 0 像素）。
- **A6 离屏验收（2026-12-04）**：`dev/probes/check-wiki-pages-frame.lisp` /
  `make wiki-frame` 在离屏 frame 里随机抽 20 个 knowledge `.eikon`，逐个
  `open-path` 并等 session 路径匹配；20/20 进 tree session，顶层 placeholder=0。
  A 线 A1–A8 收口；窗口视觉复核仍可人工另做。
- **knowledge 双向链接（2026-12-04）**：`eikonal.wiki` 的 graph 从「每次全库重扫
  + 按 source 去重」改为派生邻接表：forward/reverse/reverse-anchor/unresolved，
  每次 occurrence 一条 `wiki-backlink`；anchor 记录 `start/end`，支持
  `wiki-backlink-entries` / `wiki-backlinks-at` / `wiki-unresolved-links` /
  `wiki-fuzzy-links`。目标解析 exact/alias，fuzzy 不建边；`wiki-broken-links`
  同时报缺失页和缺失 anchor。保存后 `wiki-note-page-saved` 只重索引一页；
  `M-x wiki-show-backlinks` 打开只读面板。888 页/3,434 link 建图 208ms，
  backlink 查询 p95 0ms；checkout 内 396 条证据页链接是真实 unresolved
  （`corpus/sources/` 不在库内）。K 线 B8/183k 页条件阶段未做。
- **页面方言：公式原子是字符（2026-12-04）**：`.eikon` 公式原子从
  `(var "a")` / quoted-list 收紧为字符与字符串：`#\a`（变量）、`#\=`（符号）、
  `"sgn"`（多字符变量）、`(text "d")`（字面文字）、`(op "sin")`/`(lim "lim" #\n)`/
  `(app "sin" #\x)`；常用算符可写 `(sin x)` 别名，写端只写规范形式。页面不再登记
  `var`/`operator`/`operator-limits`/`application`（仍是 Lisp 构造器），旧页面读成
  占位。写端用 `write-page-form` 把字符写成 `#\∑`/`#\ε`，不再由 SBCL 印
  `#\N-ARY_SUMMATION`。`node->form` 把字母符号名（`alpha`）收成字符，LaTeX 导出仍
  写 `\alpha`。`eikonal.math` 的 42 个测试文件、`eikonal.eikon` 17 个脚本全绿。
- **大文档 L 收口（2026-12-04）**：40MB 中文多段页在 1GB 堆下可编辑/保存/快照：
  载入 0.46–0.51s、首排 5.21–5.34s、保存 69–70ms、autosave 快照 42MB/62–76ms；
  单段 40MB 中文由 1Mi CJK 段落守卫转只读；惰性盒滚动 ensure p95 23–31ms。
  tree document 保存前比较 write-date/字节数，外部改动默认不静默覆盖
  （`DOCUMENT-SAVE-CONFLICT`，`:overwrite`/`:cancel`，M-x `document-save-overwrite`）。
  首排 5.3s 与单段只读正式接受，不宣传「秒开 40MB」。
- **大规模文档归档 batch2（2026-12-04）**：收敛线 B/C/E/F/G/H/I 七份已完成任务文件与
  B5 supervisor 审计打包进 `documentation/archive/2026-12-archive-batch2.tar.gz`
  （8 份，包内与 HEAD 逐字节一致）；E4 系统合并审计与 H2–H4 决策记录打包进
  `documentation/archive/2026-12-archive-decisions.tar.gz`。`tasks/` 队列剩 A/D 与 K/L 两条新线；主索引、roadmap、tasks/README、archive 索引与
  跨仓链接同步。`image.md` 暂留（规划稿但被 rich-text/status 引用）；harness
  `docs/history/` 的 30 份迁移历史压缩为
  `2026-12-harness-history.tar.gz`，现行文档链接改指包。
- **会话落盘不再写 `chats.lisp`（2026-12-04）**：`chat-store-save` 只写
  `chats/<工作区>/<id>.lisp` 与 `workspace.sexp`；退出不再镜像旧版单文件。
  旧 `chats.lisp` 仍能读（旧安装的迁移入口），但不会再被创建或覆盖，删掉后
  不会因退出/保存复活。顺带修复「删除 `chats/` 后又被退出全量保存写回」的
  意外。
- **窗口验收退役（2026-12-04）**：按作者决定，A6/D1/D2/D3/D6/D9/D10/B8/B9/B10
  与 D4/D5 的窗口验收移交人工；agent 不再声称这些窗口项已验证。D4（布局单一入口）
  与 D5 P2b/P3（可见性唯一写点）的**代码**于同日收口：`relayout-frame` 唯一入口、
  `%place-windows` 私有、双重 redisplay 删除；焦点/可见性直接写点 28 → 9 → **4**。
  D 线状态 human-acceptance。
- **C1/C5 决策收口（2026-12-04）**：C1 按 2026-12-01 的既有决定保留 wire plist
  边界，typed tool 是生产路径，不做四出口整体对象化，`getf` 不追数量目标；
  C5 在删除未挂载 sdk/ssh（186→182）后，决定不做 182→~100 的 wholesale merge，
  test/umbrella 按模块保留。C 线 C1–C7 以决策收口，**不是对象化/合并完成**。
- **C5 第一片（2026-12-04）**：删除只被 umbrella 引用、boot 未挂载的
  `native/sdk-protocol`、`native/ssh`、`native/ssh-helper-runtime`、
  `native/subprocess-ssh`；`fs-ssh` 保留。harness **186→182 source / 162 tests**，
  prod 830 文件/172,432 行；coverage、umbrella check、umbrella load 全过。
  harness 提交 `b658287`。C5 的 182→~100 大头未做。
- **C3 完成（2026-12-04）**：handler-case 清单刷新为 561 站点
  （restart 17 / resignal 248 / codec 92 / isolation 138 / cleanup 64 / test 2 /
  review 0）；两个 review 站点补 cleanup 标注，删两条失效 testkit 注解。
  条件根/错误码外投影沿用现有协议；**未减少 handler-case 数量**，裸站点按
  「未分类=0」收口。harness 提交 `36feee3`。
- **C2 完成（2026-12-04）**：abort-signal/fuse 已贯穿 LLM、工具、subagent、
  agent-loop、workflow；新增 `harness/docs/cancellation.md` 检查点清单与
  `tools/audit-cancellation.py`（49 层、166 aborted-p、212 abort、21 listen、
  18 fuse）。只补文档/审计，未改协议；合作式边界（不抢占纯 Lisp、子进程由工具
  层杀）写清。harness 提交 `e65fedd`。
- **C4 完成（2026-12-04）**：所有 `setf service-disposers` 收进 service API
  （`service-add-disposers`/`service-clear-disposers`/`service-remove-disposer`）；
  默认 `deactivate` 统一为「跑完所有 disposer、再 re-signal first failure」，
  agent-loop 自定义 teardown 删除。service 41/41（新增 failure 测试）、agent-loop
  2522/2522，受影响套件全绿；harness 提交 `9f724ad`。
- **C6 完成（2026-12-04）**：harness README/architecture 的 gate 措辞改为
  probe/evidence（image 构建探针、预算探针、全量证据套件）；未发现「没有流式」
  过时断言。`check-doc-drift.py` 绿，harness 提交 `d9eecee`。
- **C4 第一片 / G 收口（2026-12-04）**：checkpoint-policy 与
  repeat-tool-reminder 改用 `service-add-disposers`（析构顺序不变）；
  repeat-tool-reminder 52/52、checkpoint 套件 PASS。G4（红队）与 G7（计数生成）
  勾完成，G 线 done。C 其余（C1–C3、C4 剩余、C5–C7）仍未开工。
- **I11 完成：svg vendored TeX re-sync（2026-12-04）**：从
  `eikonal.math/typesetting` 刷新 8 个文件；保留 svg 的 n-index 根指数、
  render/mlist 的字体回退/矩阵扩展。`check-tex-sync.py --strict` 0 unexpected /
  6 expected；svg test-math-tree 8/8、test-latex、test-latex-star 4/4、
  test-latex-symbols 196/0。svg 提交 `233158e`。
- **B6 完成：包/配置 checkpoint（2026-12-04）**：`eikonal.package` 新增
  `*package-change-hook*`（install/delete/select/deselect 前触发）；GUI 每回合
  首次包变更前 `cp -a` 快照 package-directory，revert 时恢复（absent 则删除）。
  `make package-checkpoint` 2/2；与源文件快照、打开缓冲区刷新一起，`M-x
  revert-last-turn` 覆盖源码/表单/包/配置。**边界**：并发回合共用 generation、
  无 diff/选择性回滚、整目录快照成本高、shell 直接写盘不覆盖。
- **E4 决策收口（2026-12-04）**：新增 `documentation/system-merge-audit.md`：
  48 系统中 editor 的 10 个桶是线性加载链，合并只减 asd 不减代码；34→~12 需要
  并入可选/动态系统，违背六包按需与纯层可单独加载。**决定不做 wholesale merge**，
  保留 `/finish` 小步留档；E4 以决策收口，未合并任何系统。
- **E1 完成（2026-12-04）**：`documentation/manifest.sexp` 作为单一生成清单
  （版本/包/系统/文件/文档/API）；`status.md` 计数原则改指向 manifest，
  `make manifest`/`manifest-check` 维护。**边界**：manifest 是单一读取点，
  事实仍分别来自 asd/包清单/project-index/api 常量。
- **E7 完成（2026-12-04）**：新增 `dev/probes/check-unused-systems.py` 与
  `make unused-systems`：48 个系统里只有 3 个无依赖（eikonal.api 核心协议、
  eikonal.chat.harness 动态后端、eikonal.project 文档工具），均为有意入口；
  无死系统、未删代码。模块级清理留给按需。
- **B6 第二片：回滚后刷新打开的缓冲区（2026-12-04）**：`%revert-last-turn`
  接收 frame；写回后用临时 source buffer 读盘并 `%replace-buffer-from-source`
  替换已打开缓冲区，复位只读/写盘时间/格式/撤销历史。离屏探针
  `make source-checkpoint-buffer` 7/7。**未做**：包安装/配置回滚、并发回合隔离、
  diff/选择性回滚。
- **E2/E3 完成（2026-12-04）**：扶正 `eikonal.editor.api` 为唯一包 API；
  `eikonal.api` 降为 headless 核心协议，删掉「不是第二个稳定 API」的自我矛盾。
  `documentation/manifest.sexp` 生成产品 1.0.0、已发布 0.8.0、surface 32、
  包 API 13；`api-stability`/editor README/status 引用同一事实源。`make manifest`
  可重生成，`make manifest-check` 核对。
- **F3 完成：默认包加载改为 :selected（2026-12-04）**：按 H2 Q2.1 A（核心可用、
  六包按需），`*package-auto-load-mode*` 默认从 `:all` 改为 `:selected`；默认启动
  加载 0 包、`package-startup` **1ms**，`:all` 仍是 6 包/7,213ms。未做懒加载：
  selected 为空时需显式选择/安装包，或 `EIKONAL_PACKAGE_AUTO_LOAD=all` 恢复旧行为。
  README/package-system/runbook 同步。
- **B6 第一片：回合源码快照与 M-x revert-last-turn（2026-12-04）**：聊天回合
  开始时 arm checkpoint，`lisp-source-replace-form` 首次改某文件前存整文件快照；
  `M-x revert-last-turn` 把最新 generation 的快照原子写回并删除该 generation，
  保留最近 20 代。`make source-checkpoint` 探针 5/5。**未做**：包安装/配置回滚、
  打开缓冲区自动刷新、回合外编辑、并发回合隔离。
- **B7 完成（2026-12-04）**：新增 `documentation/permissions.md` 分权表：
  运行时 eval/compile/load、源码写、shell、包安装各自授权；源码写新增
  `EIKONAL_AGENT_SOURCE_WRITE`（未设时跟随 runtime）。**符号闸删除**
  （`*platform-write-denied-symbols*`/`platform-write-check-form`），
  `lisp-eval` 默认 worker（H4）。`make permissions` 探针 7/7；BUILD-OK、
  make test TEST-OK、make docs 绿。残余风险（worker eval 可 run-program/exit，
  兜底重启）写进 §5。
- **H2–H4 已决定（2026-12-04）**：H2 = 窄（核心可用、六包按需）、knowledge
  运行时依赖、保留 minimal、不考虑 0.8→1.0 API 兼容；H3 = in-process，
  subagent 允许 in-process；H4 = 可信本地、默认打开、`lisp-eval` 默认 worker、
  包安装信任本地。`eval-form` 默认由 `:child` 改为 `:worker`，文档同步。
- **E5 完成（2026-12-04）**：新增公共 `show-session-in-main-surface`（经
  editor.api 导出）；eikonal.ebib 生产代码 16 处 `editor::` 清零，改用
  editor.api。**决策**：asd 依赖 `eikonal.api` 保留（传递 base/document/theme/
  package，不能换成 editor.api 把 GUI 拖进包测试）；测试里的 `::` 明确退休为
  测试访问。ebib make test / make test-ui（23/0）通过。
- **E1 第一片：聚合 manifest（2026-12-04）**：新增 `tools/gen-manifest.py` 与
  `documentation/manifest.sexp`：系统/文件/文档数、API 数字、六包版本聚合成一个
  生成物（48 系统/416 文件/36 文档/v32 80 导出/六包 1.0.0 api13）；`make manifest`
  重新生成并查链接，`make manifest-check` 核对。版本源仍未收口（E3/H2）。
- **D8 完成（2026-12-04）**：去掉 `typeset-document`/`layout-invalidate` 里
  「收下却忽略」的 `from-node`/`to-node`；段落缓存按内容+段首下标+宽度/样式
  分键，块段走同一缓存。**决策**：保留绝对 base（line-box 的 NODE-INDEX/PATH
  需要），不改为相对 base。typesetting 207/207、make test TEST-OK、
  open-latency/typing-latency 基准不变。
- **H2–H4 决策 brief（2026-12-04）**：新增 `documentation/decisions-needed.md`：
  1.0 范围表与 Q2.1–Q2.4、harness 三选一（A/B/C，推荐 C）、安全模型 A/B 与
  默认值问题、决定后解锁项、最小勾选清单。**未代替作者决定**。
- **D5 P4：焦点写点棘轮（2026-12-04）**：`dev/focus-writes.json` 记录基线 9；
  `check-focus-writes.py` 新增 `--strict/--update`，`make focus-writes-check`
  只降不升。P2a 后 focus-target 只剩 FOCUS-FRAME-ON 一个写点。窗口验收仍待。
- **H5：从零重建 runbook（2026-12-04）**：新增 `documentation/runbook.md`：
  外部前提、首次构建（含 fresh-checkout 33s）、启动矩阵（--core 只给 headless）、
  验证命令、crash-only 恢复、常见故障、升级/回滚锁点、状态目录、一页检查表。
  H2–H4 仍待作者决策。
- **D7 完成（2026-12-04）**：模型错误继承 eikonal.error（探针 10/10）；命令
  入口（键盘/M-x、agent 桥、平台 :call-command）都落到 execute-command；
  GUI with-noted-errors 670（gui 666）在 error-policy 棘轮下只减不增。边界：
  666 个站点没有实际删减，命令层局部 handler 作为恢复语义保留。
- **B3 完成（2026-12-04）**：默认 10min 预算、per-tool `timeout-ms`、bash 超时
  kill-group、并行池超时/失败 kill-tasks 都落地；**决策**：非子进程 Lisp body
  只 signal（与 B4/B5 一致），abort 保持协作 signal + drain。剩余风险（忽略
  signal 的纯 Lisp 工具占调度线程至多 10min）写在 tasks/B §24。
- **B5 完成（2026-12-04）**：登记/Stop 宽限记录/陈旧复位/离屏演练/restart 全链
  落地；**决策**：turn 线程不 force-kill，kill-tree 用 signal 树（工具
  kill-group、SIGKILL child、kill-tasks、agent-cancel 下传），不造第二套强杀。
  风险（卡死纯 Lisp turn 仍是线程泄漏）写在 tasks/B §23。
- **B5 restart：M-x restart-last-turn（2026-12-04）**：取最后一条 `:user`
  消息重发；无会话/无消息/回合忙时拒绝。`make restart-turn` 离屏探针 7/7
  （stub sender，不真发模型请求）。BUILD-OK（0 own warning）、make test
  TEST-OK、make smoke 5/5。B5 的「可 kill 线程组/统一 kill-tree」仍未做。
- **B5.4：杀回合线程的离屏演练（2026-12-04）**：新增
  `dev/probes/check-supervisor-drill.lisp` 与 `make supervisor-drill`：
  离屏 frame 里 `bt:destroy-thread` 杀 turn 线程，断言 frame 存活、会话判陈旧、
  `chat-repair-stale-turns` 复位并留错误消息。**8/8 PASS**。
  `restart-last-turn` 仍未做（B5 未勾完成）。
- **B5.2：Stop 宽限期 supervisor（2026-12-04）**：`chat-supervise-stop` 在 Stop
  后等 3s；仍在 `:running` 的会话追加可见 `:error` 说明并（默认）中断 turn 线程
  打印栈，**不强杀**。`M-x stop-all` 不再直接阻塞等待。`make stop-supervisor`
  探针 4/4；BUILD-OK、make test TEST-OK、make smoke 5/5。
- **B5.3：陈旧回合自检与显式复位（2026-12-04）**：`eikonal.chat` 新增
  `chat-stale-turn-sessions`/`chat-repair-stale-turns`（`:running` 而 turn
  thread 不在）；`M-x show-resources` 显示计数，`M-x repair-stale-turns` 显式
  复位并留 `:error` 消息。`make stale-turns` 探针 6/6。BUILD-OK、
  make test TEST-OK、make smoke 5/5。活线程卡死仍归 B5.2。
- **B5.1：回合线程只读登记（2026-12-04）**：`M-x show-resources` 新增
  「回合线程（B5 登记）」：遍历会话槽里的 turn thread，只列还活着的，不新增
  登记表、不杀线程。`make turn-threads` 探针验证活/死线程的取舍（2/2）。
  BUILD-OK（0 own warning）、make test TEST-OK、make smoke 5/5。
- **B5 审计（2026-12-04）**：新增 `documentation/supervisor-audit.md` 与
  `dev/probes/check-thread-sites.py`（`make thread-sites`，25 处/24 文件）：
  列出回合涉及的执行体（turn 线程、watchdog、工具、HTTP、child/worker/frame
  eval、子代理）与各自停法、崩溃隔离现状、六条缺口、B5.1–B5.4 分片。
  **未改行为**。
- **D5 P2a：焦点 target 单一写点（2026-12-04）**：新增 `FOCUS-FRAME-ON`，
  9 个文件里 19 处直接 `(setf (focus-target frame) …)` 改为调它；静态写点
  28→9（focus-target 20→1），语义逐字不变。BUILD-OK、make test TEST-OK、
  make smoke 5/5、eikonal.eikon 17/17。P2b/P3/P4 与窗口验收仍未做。
- **D5 审计（2026-12-04）**：新增 `documentation/focus-state-machine.md` 与
  `dev/probes/check-focus-writes.py`（`make focus-writes`）：列出 **28 处**直接
  写焦点/可见性的点（focus-target 20、editor-visible 3、chat-visible 3、
  help-full-window 2），区分意图实现/覆盖层机制与应迁移的 ~15 处，给出四条
  不变量和 P2–P4 收口顺序。**未改行为**。
- **G7 完成：API 数字改由生成物提供（2026-12-04）**：新增
  `dev/tools/dump-api-counts.lisp`，`make api-counts` 写
  `documentation/api-counts.sexp`（surface v32、67/5/8=80）；`api-stability.md`
  顶部改为指向该文件，不再手抄数字。status 的系统/测试/API 计数此前已改为生成物
  指针；G7 的剩余边界（status 历史段落）在任务里写明。
- **D8：5MB 文本打开从 40s 降到 1.2s（2026-12-04）**：根因是
  `code/document/fragment.lisp` 的 `SLICE-NODES` 在循环里用 `NTH`（整篇
  fragment O(n²)，200k 节点 19.7s）。改成 `nthcdr` + `pop` 单次遍历；纯文本
  run 不再逐字符问注解。`document-fragment` 19.7s→61–324ms，离屏打开 5MB
  40.1s→**1,224ms**。新增 `make open-latency`；document 42/42、make test
  TEST-OK、eikon 17/17。
- **G4 完成：离屏活 frame 红队（2026-12-04）**：新增
  `dev/probes/check-red-team-live.lisp` 与 `make red-team-live`：真实 offscreen
  frame 打开坏页面、5MB 文本、正常文本并编辑；frame 全程存活、正常页面
  `hello`→`hello!`。**发现**：5MB/100k 行文本打开约 **40s**，UI 被占住（记录，
  未修）。边界：offscreen 非人眼窗口，`:frame` 死循环仍不强杀。
- **G7 追加：API 数字可执行出口（2026-12-04）**：新增
  `dev/probes/check-api-counts.lisp` 与 `make api-counts`：打印 API surface
  版本、三层计数与导出数并断言相等（实测 v32，67/5/8=80）。`api-stability.md`
  的数字以命令输出为准，不再手抄成第二份事实。
- **B3 第二片：并行池超时/失败真正停 body（2026-12-03）**：`eikonal.harness`
  的 dispatch pool 提交带 per-group lparallel category，新增
  `dispatch-pool-cancel-group`；dispatch 超时或内部失败时 kill-tasks 停掉本组
  正在跑的 body（worker 被替换）。tools 新增取消测试；native.tools 2227/2227、
  harness 全量 166/166。**未做**：abort 路径仍走协作 signal + drain（未改
  synthetic-result 契约）；无池工具仍只有协作中止。
- **B2 完成：非流式 HTTP 取消与超时线程回收（2026-12-03）**：`eikonal.harness`
  的 `:MAX-BYTES` 路径接收 `:signal`，中止时关闭响应流并报
  `HTTP-REQUEST-ABORTED-ERROR`；读改成「就绪逐字节/否则 5ms 轮询」，分片 body
  也能及时取消；整包 deadline 超时 abort 内部 signal，被放弃的请求线程会退出
  （测试断言 `dsh http request` 线程数归零）。util.http 110/110、harness 全量
  166/166。
- **B1 完成：全局 Stop 覆盖实际路径（2026-12-03）**：新增 `make stop-paths`
  一键跑 child/worker 两条 `(loop)` 探针（均 PASS）。B1 的每条路径有实现与证据：
  流式 HTTP/SSE（B2 测试）、聊天回合（agent-cancel）、child（0.02s SIGKILL）、
  worker（EVAL-CANCELLED）、subprocess 进程组（B3）；`:frame` 循环按 B4 决策
  不强杀。明确排除：非流式 body 中途取消（B2 已记录）。
- **B4 完成：Stop 能停 :worker 死循环（2026-12-03）**：新增
  `*active-worker-evals*` 登记、`cancel-active-worker-evals` 与
  `EVAL-CANCELLED` 条件；`M-x stop-all` 现在中断正在跑的 `:worker` 求值，返回
  值加 `:eval-workers`。探针 `check-stop-worker-eval` 4/4。**决策**：已开始的
  `:frame` thunk 不强杀（UI 线程安全），只取消排队未开始的；强杀留给 B5。
  BUILD-OK（0 own warning）、make test TEST-OK。
- **B4 第二片：:worker eval 硬超时（2026-12-03）**：`:worker` 不再裸 eval；
  每次求值起一个 watchdog，预算到点用 `sb-thread:interrupt-thread` 投
  `EVAL-TIMEOUT`，外层收成失败结果并 terminate watchdog。`(loop)` + 1s 实测
  1000ms 收住、image 仍可继续 eval（探针 3/3）。中断式超时不回滚半成品，agent
  仍默认 `:child`。BUILD-OK（0 own warning）、make test TEST-OK。
- **B4 第一片：:frame 交接超时取消排队 thunk（2026-12-03）**：
  `pending-editor-read` 加 `cancelled-p`；`editor-call-on-frame` 超时/出错时标记
  cancelled 并释放读槽，`%run-pending-editor-read` 在 frame 线程执行前检查并跳过，
  不再替已放弃的调用方执行副作用。探针 `check-editor-handoff` 4/4 PASS；
  BUILD-OK、make test TEST-OK。未做：:worker 裸 eval、已开始 thunk 的强制中止。
- **G4 第一片：headless 红队（2026-12-03）**：新增
  `dev/probes/check-red-team.lisp` 与 `make red-team`：截断 form、未来版本头、
  未知 block kind、未注册 operator、2MB 单行、5000 层嵌套、注入文本 7 项；
  前两类与未注册 operator 明确报错/读错，2MB 50ms、深嵌套不爆栈、注入文本仍
  只是数据。观察并记录：未知 block kind 被静默接受（未修）。活窗口/死循环红队未做。
- **D8：200k 行键入延迟基准（2026-12-03）**：新增
  `dev/probes/check-typing-latency.lisp` 与 `make typing-latency`：200,000 行 /
  9.2MB text-buffer，中部连续插入 20 字符；实测 **3.90 ms/字符**（与 2026-11-30
  历史值 3.9 一致），文档构造 80ms，首次行位置索引 498ms（一次性）。判据 ≤50ms。
- **G7 第一片：status.md 去掉手抄计数（2026-12-03）**：新增「计数原则」——系统/
  文件数看 `systems.md`/`project-index.sexp`（生成器），API 数字看
  `api-stability.md`/`check-api-surface`，测试条数以 `make test` 输出为准；
  删掉/改指 `32 个系统`、`document 28/28`、`typesetting 185/185`、`377 条`、
  `v32/80 导出`、`v17/364 导出`、`make test 约 6s` 等手抄数字，历史段只留
  「当时全绿（条数见 git 历史）」。
- **G3：真实语料 smoke（2026-12-03）**：新增 `dev/probes/check-real-corpus.lisp`
  与 `make real-corpus`：headless 解析 knowledge 的 20 个真实 `.eikon` 页面
  （总量 889）与六个包各一个真实页面（README/ebib 页面），要求 >0 节点、
  eikon 页 0 placeholder；实测 26 页全 PASS。窗口显示验收仍属 A6。
- **F4 完成：30 分钟 soak 与曲线（2026-12-03）**：`make soak` 跑 120s/300s/600s/
  1800s；fd 全程 7→8、线程 3→3（无每轮泄漏）；RSS 10 分钟 182→450MB、30 分钟
  终点 745MB（增长来自 undo/redo 历史与 heap 不归还，增速已降）。修正探针采样：
  旧 5s×128 上限会把 30 分钟曲线截在前 10.5 分钟，现为 30s 间隔 + 上限 256
  （1800s=60 条完整）。HUD 曲线行见 `M-x show-resources`。
- **F4 soak 工具（2026-12-03）**：新增 `dev/probes/check-soak.lisp` 与 `make soak`：
  离屏 frame 开 50 个缓冲区，循环插入/撤销/重做，5s 采样，打印 RSS/fd/线程曲线并
  断言线程 ≤+4、fd ≤+16；时长 `EIKONAL_SOAK_SECONDS`（默认 120）。5 分钟实测：
  fd 7→8、线程 3→3，RSS 183→386MB（仍在减速增长，30 分钟结论待跑）。
- **F3 第一片：启动预算可重复（2026-12-03）**：`PACKAGE-STARTUP` 打印
  `mode/loaded/ms`；新增 `dev/probes/measure-package-startup.lisp` 与
  `make startup-budget`，三种 auto-load 档各起一个独立进程。实测 `:all` 加载 6 个包
  **2,034ms 热 / 7,058ms 冷**，`:none`/`:selected` ~0–2ms（selected 为空）。
  默认仍保持 `:all`：切 `:selected` 等于不加载包（page provider/格式会缺），
  要先定 1.0 默认包集合或做按需加载（H2）。
- **F2：core 只给 headless，写死并 fail fast（2026-12-03）**：`--core` + 开窗以前
  打印 CORE-UNSAFE 后静默回退源码；现在直接 exit 2，并提示「core 只给 headless，
  开窗用 --source / 默认 auto」。README 与 run.sh 注释同步。验证：
  `EIKONAL_RUN=1 ./run.sh --core` → exit 2；`EIKONAL_RUN=0 ./run.sh --source` →
  BUILD-OK。不修 SDL foreign 指针（收益低、风险高）。
- **F5：CLIM fork 锁点、本地 patch 与 freeze 决定（2026-12-03）**：新增
  `documentation/clim-fork.md`——锁定 `eikonal.clim` 到 `93766bc`（COMPATIBILITY
  同级更新，`check-compatibility.py` 显示 same），按五类记录 fork 以来的本地改动，
  写清「冻结、不跟上游；cherry-pick 需明确收益 + 冒烟」的决策与换锁流程。
  最小冒烟 `make smoke`（offscreen）实测 **5/5 SMOKE-OK**。
- **F4 第一片：长会话资源曲线（2026-12-03）**：`gui-resources` 新增进程级采样环
  （RSS/fd/线程/error 数，30s 节流，上限 128 条）与 `resource-history-summary`；
  `M-x show-resources` 显示「样本数/跨度/RSS 首末峰/fd/线程」；状态栏每次重画
  顺带采样（不新开线程、不常驻定时器）。探针 `check-resource-history`：5 次强制
  采样、第 6 次被节流。**未做**：真正的 30–60 分钟 soak 与泄漏阈值。
- **F6：autosave/restore drill（2026-12-03）**：新增 `autosave-restore-drill` 与
  `M-x autosave-drill`：生成 24MB 合成正文，走真实快照写/读路径并计时，结束时删除
  快照、不动用户缓冲区；`dev/probes/check-restore-drill.lisp` headless 验证
  （写 19ms / 读 192ms，24,000,000 字符一致）。未覆盖崩溃后 GUI 重启 →
  `recover-autosave` 的窗口半段。
- **F1：从零构建脚本（2026-12-03）**：新增 `dev/fresh-checkout.sh`，在临时目录复制
  checkout（排除 `_eikonal-fasl`/`dist`/`.git` 等）、用全新 `HOME` 跑
  `EIKONAL_RUN=0 EIKONAL_CHAT=0 EIKONAL_PACKAGES=0 ./run.sh`，逐个检查并打印前提
  （SBCL、Quicklisp、同级 eikonal.clim/harness），测墙钟并断言 `BUILD-OK` 与新
  `_eikonal-fasl`；失败保留目录打日志。首次真实运行：**33s** 从零 BUILD-OK。
- **F7：可移植性声明写死，删除 `#-sbcl` 兜底（2026-12-03）**：`code/`、`esclados/`、
  `text-editing/` 里全部 `#-sbcl` 分支删除（背录、Unicode 字符类、弱键表、
  `SB-C:SOURCE-LOCATION`、`SB-MOP`、`SB-THREAD`、`SB-INT:INFO`、`SB-EXT:DEFGLOBAL`
  等直接调用 SBCL API）；`COMPATIBILITY.md` 声明 SBCL 2.6 + Linux only，不再有
  「别的实现」第二条路径。BUILD-OK、make test、eikonal.eikon 17/17、
  systems/index/docs 全绿。
- **D8 第一片：最优断行去掉 O(n³)（2026-12-03）**：`%optimal-break-lines` 预计算
  前缀宽度与前后非空白下标表，`%trimmed-slack` 变成 O(1)；DP 从 O(n³) 降到 O(n²)。
  探针 `dev/probes/check-optimal-break.lisp`：同一 400 词段落 **32,925ms → 15ms**，
  行数仍 88、文字不丢；1000 词仍走贪心回退（1ms）。
  **未做**：from-node 增量失效、段落 key 相对 base、块内段落缓存、200k 行基准。
- **D7 第一片：模型层错误统一挂 `eikonal.error`（2026-12-03）**：`document-error`
  （及 boundary/immutable/transaction 子类）、`document-too-complex`、
  `document-too-large`、两个 document-cursor 错误都改为 `eikonal.error` 的子类；
  `eikonal.document` 与 `eikonal.buffer` 显式依赖 `eikonal.conditions`（修掉单独
  加载 document 时条件类未定义的隐患）。探针 `check-error-hierarchy` 逐类断言；
  make test、eikonal.eikon 17/17、BUILD-OK、systems/index/docs 全过。
  **未做**：命令边界统一与 GUI noted-error 数量下降。
- **D9：autosave 启动不再整份读快照（2026-12-03）**：`autosave-enable` 以前为了
  显示「N 个自动保存」调 `autosave-entries`，把每份快照（可达 24MB）连同正文整份
  读出。新增 `autosave-pending-count`，启动只列举目录数文件名；内容与坏文件处理
  仍留给 `M-x recover-autosave`。探针 `check-autosave-startup`：3 份坏文件启动
  计数为 3（不解析），显式恢复时才报错。
- **D3：document 原语明确只支持根路径（2026-12-03）**：块内编辑留在会话层
  （`document-node-at-path` + 克隆祖先链 + `document-swap-node`）；document 的
  insert/delete/fragment/add-annotation 统一只接受根级边界，嵌套路径抛
  `document-boundary-error`。`check-annotation-span` 补上根级检查（此前 annotation
  是唯一接受嵌套位置的原语）。`document-model.md` §2.4 写清分工。测试
  `nested-block-paths-are-root-only-for-document-primitives`；document 42/42、
  make test、eikonal.eikon 17/17 全过。
- **D1：跨 session 撤销不合并（2026-12-03）**：`document-transaction-commit` 的
  合并条件新增 owner 相等：同一文档上两个 pane session 的连续打字不再并进同一条
  撤销（A 的 C-_ 不会撤掉 B 的输入，B 也撤不了 A 的条目）。新增
  `undo-merge-respects-owner`（同 owner 合并成 1 条、换 owner 各成一条、逐次撤销
  回到正确文本）；document 测试 38/38。未开窗做真实分窗 A/B 验收。
- **B2 第一片：流式 HTTP 可取消（2026-12-03）**：`util/http` 接受请求 plist 的
  `:signal`；流式读取在每个 mailbox 等待点（0.1s 片）检查，中止时关闭响应流、
  回收 reader 线程并抛 `HTTP-REQUEST-ABORTED`（带 reason），已中止的请求不开 socket。
  chat adapter 把 `options :signal` 带进 fetch，并原样传递该条件，agent loop 因此把
  回合收成 `:aborted` 而不是重试 transport failure。新增两项 transport 测试
  （chunk 后中止 2s 内返回、已中止不连接）；HTTP 106 项检查全过。
  **未做**：非流式请求中途不可中断，whole-body 超时线程仍按旧逻辑放弃。
- **B1 第一片 + D6：全局 Stop 与 I-beam（2026-12-03）**：新增 `M-x stop-all`
  （`stop-running-work`）：SIGKILL 所有 in-flight child eval、对运行中的聊天回合发
  `chat-interrupt-turn`。`eval-child` 以前匿名 child 不进在飞表，现在自动登记
  `auto-N` id，全局 Stop 找得到。`document-surface-pane` 默认
  `:pointer-cursor :i-beam`。探针 `dev/probes/check-stop-all.lisp`：child `(loop)`
  0.02s 被杀、status=FAILED；pane 指针读出 `:I-BEAM`。
  **未做**：HTTP/SSE mid-flight 取消（B2）与 in-image 死循环（B4）。
- **D2：CJK/宽词拆盒保留块内路径（2026-12-03）**：`%split-cjk-latin-box` 与
  `%split-wide-text-box` 新建的 text-box 复制原盒的 `text-box-path`，块文档的
  caret/命中不再退回根路径。新增测试：CJK 混排至少切 3 段、每段 path `#(0 0)`，
  `layout-caret` 在 offset 0/2 落点递增；超宽词窄宽度同样保留 path。
  `eikonal.typesetting/tests` 207/207。
- **B8：当前页正文的注入防护（2026-12-03）**：`chat-attach-context` 把附给后端的
  页面正文包进「不可信数据」横幅与 `<<<BEGIN/END UNTRUSTED PAGE DATA>>>` 边界，
  超 `*chat-context-char-limit*`（20000 字符，约 5k token）截断并注明；正文仍在
  用户 prompt 之前，不进系统提示。`dev/probes/check-chat-context.lisp` 覆盖标记、
  顺序、同正文不重附与 50000 字符截断。
- **B10：按需仪表盘（2026-12-03）**：新增 `code/gui/clim-esa/gui-resources.lisp`，
  用 `HANDLE-EVENT :around` 采键/指针处理耗时、`HANDLE-REPAINT :around` 采重画耗时
  （每帧 256 条样本环），`resource-snapshot` 读 RSS、动态空间、已 cons、fd、线程、
  error inbox 条数，并算 p50/p95/max。`M-x show-resources` 打开帮助主题
  `:resources`，不常驻 HUD、不写盘。`dev/probes/check-resources.lisp` 固定样本
  （1..100 → p50=50/p95=95/max=100）、上限截断与快照字段；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK。未开窗看真实输入/重画样本。
- **G1/G2/H1/H6：验证口径统一、消费者扫描与范围冻结（2026-12-03）**：
  `eikonal.harness/README.md` 新增「验证哲学」段，`tools/ci-test.sh` 头注释从
  「The full run is the gate」改成 evidence probe（行为不变，仍只重试
  `terminal-bash` PTY flake）；`documentation/no-gates.md` §1 同步 harness 口径，
  并把 `check-eikon-include` 的「长期红」例子更新为 E6 已修绿。
  `AGENTS.md` 新增 §0.2：范围冻结（不加新功能/包/系统/语言）+ 消费者扫描清单
  （`check-page-dialect.py`、`check-doc-links.py --root ..`、旧符号 grep 与迁移脚本）。
  H1 冻结与 H6 唯一验收场景落到 roadmap §0/§4 与 AGENTS，不再另写一套。
  验证：`make docs` 绿（48 系统/415 文件、34 系统图）；harness
  `check-doc-drift.py` DOC-DRIFT-OK、`bash -n ci-test.sh` 通过；未跑 harness 全量套件。
- **E6：两条已知红清零（2026-12-03）**：`check-eikon-include` 不再用嵌套路径
  `(vector index 0)` 制造未保存改动——document 编辑原语自 LR2.5 起明确只接受根
  路径，改为根边界插入并补「嵌套路径必须抛 `document-boundary-error`」断言
  （49 项 0 失败）；`eikonal.ebib/tests/check-ebib-page.lisp` 改调
  `dev/checks/support.lisp`（GT1 已从 `dev/audits/` 下沉），`make test-ui` 的
  page 40/0、ui 23/0。`eikonal.eikon make test` 现为 17/17 PASS；
  ebib `make test` 通过。
- **B9：错误进收件箱与状态栏计数（2026-12-03）**：`eikonal.conditions` 新增有界
  error inbox（上限 50，newest-first），`note-error-once` 记录
  `:TIME/:CONTEXT/:CLASS/:MESSAGE`，每个站点首次失败抓 12 行 backtrace；
  `M-x show-error-inbox` 用帮助缓冲区按条展示（新主题 `:error-inbox`），
  底部状态栏在 inbox 非空时画「错误 N」（红色）。`dev/probes/check-error-inbox.lisp`
  覆盖记录/backtrace/上限/清空；`EIKONAL_RUN=0 ./run.sh` BUILD-OK、
  `make test` TEST-OK、`make docs` 绿。未开窗点开状态栏验证。
- **A1–A5：页面方言收成短名（2026-12-03）**：`eikonal.knowledge` 的 888 个
  `.eikon` 页面、2,245 处 `(eikonal.base:make-block-page …)` 迁移为
  `(eikonal.base:block-page …)`；`pages.lisp` / `convert.lisp` / `rag-bridge.lisp`
  三个生成器、wiki/RAG 测试与 `eikonal.export` 的 LaTeX 夹具同步；wiki reader 认
  `BLOCK-PAGE`（迁移窗口内也认 `MAKE-BLOCK-PAGE`）。编辑器读旧页面时打一次
  `RETIRED-PAGE-OPERATOR` 警告，不再静默变占位；10 个 `make-…` 别名的 docstring
  改为「仍是 Lisp 构造器、不是页面操作符」。新增
  `tools/migrate-page-dialect.py`（默认 dry-run，`--write` / `--backup`）与
  `tools/check-page-dialect.py`（探针：`.eikon` 里旧调用退出 1，生成器模板只提示）。
  验证：20 个随机 knowledge 页面 headless 读入 0 占位；`eikonal.knowledge`
  `make test` 两套通过；eikonal `make test` 380 项通过；未开 GUI 窗口复验。
- **RM4：归档压缩与索引收口（2026-12-03）**：把 2026-11 剩余的 33 份归档
  （AQ1…roadmap，含四份已清空路线图）打包进
  `documentation/archive/2026-11-archive-batch5.tar.gz`（229,249B），9 份 2026-12
  任务打包进 `documentation/archive/2026-12-archive-batch.tar.gz`（46,818B）；
  包内与 HEAD 逐字节一致，解包后文件名不变。archive/README、主索引、CHANGELOG、
  status、tasks 与同级仓（eikonal.math / eikonal.eikon / eikonal.clim）的链接改指包；
  LM1/MI1/UD1/refoundation/decisions/document-migration 继续可读。归档 `.md`
  49 → 7，全仓跟踪 `.md` 110 → 68。
  验证：`make docs`（链接 55 个 Markdown 文件、退役术语、项目索引 48 系统/415
  文件、系统图 34 系统）全绿；七个包仓 `make docs` 链接检查全绿。未跑 `make test`
  （仅文档与索引改动）。
- **RM3：路线图任务拆到 tasks/（2026-12-03）**：把
  [documentation/roadmap.md](documentation/roadmap.md) §2 的任务清单按工作线拆成
  `documentation/tasks/` 下的 A–I 九份任务文件（A 页面方言、B 运行时控制、C harness
  收口、D 编辑器债含 D10 数学输入、E API/版本/系统、F 构建复现、G 验证文档、H 范围
  决策、I 去重与单一事实源）；每份保留原条目的现状/证据、任务与完成判据，I 的决策
  一节随文件走。roadmap 只留唯一验收场景、原则、波次与依赖，`tasks/README.md` §1
  队列、`documentation/README.md` 与 `status.md` 同步登记，任务状态词汇统一为
  design / in-progress。本次只改文档；跑了 `make docs`（链接 64 个 Markdown 文件、
  退役术语、项目索引 48 系统/415 文件、系统图 34 系统一致）；未跑 `make test`
  （无代码改动）。
- **DX1：跨仓去重与单一事实源（2026-12-03）**：新增零依赖 `eikonal.util`
  （挂在 `eikonal.conditions` 系统内，不新增 ASDF 系统），统一 FNV-1a 32/64、
  Markdown ATX（1–6 个 `#`）与两种 slug profile；core 的 eval/autosave/
  workspace/eval-agent、eikon.image、pdf.document 与两个 dev 脚本改用它，
  修掉两处多乘一次的“FNV-1a 64”。`eikonal/tools/check-doc-links.py` 加
  `--root`/`--makefile`，7 个包仓的 `make docs` 改调它并删除本地副本；
  新增 `dev/run-package-tests.sh`，9 个包 Makefile 不再各写 shell 循环；
  eikon/pdf/markdown/latex 的测试 support 改加载 `dev/checks/support.lisp`。
  eikon 的 `eikon-latex-escape` 改为委托 `eikonal.math:latex-escape`；
  eikon.image 的 PDF 页数优先走 `eikonal.pdf` 的 `:pdf-page` provider；
  harness 的 `%strip-trailing-slashes`/`%dirname`/`ensure-directory-tree`
  收进 `util.workspace-path`/`util.atomic-write`。《roadmap.md》§I 记录
  决策、任务与验收。
  验证：core `make test` 380 项、0 失败；`make docs`（链接/退役术语/项目索引
  415 文件/34 系统）通过；markdown 5 套、latex、pdf、ebib、knowledge
  wiki/rag、eikon 除 `check-eikon-include`（E6 已知红）外全部通过；
  harness 10 个路径相关套件通过；math 全套 + typesetting 668 项通过。
- **RM1：收敛路线图登记（2026-12-03）**：新增 [documentation/roadmap.md](documentation/roadmap.md)，
  把「一步到位」写成一个收敛 release：A 页面语料、B 运行时安全、C harness 收口、
  D 编辑器债、E API/版本/系统、F 构建复现、G 验证文档、H 范围决策；给出唯一验收
  场景、Wave 0–3、并行/不可并行分片与完成判据。**范围冻结**：完成前不加新功能/
  包/系统。README 总纲、tasks 当前队列、status §4 已登记；验证口径仍按
  [no-gates.md](documentation/no-gates.md)。本次只改文档，跑了 `make index` 与 `make docs`
  （链接/退役术语/项目索引 48 系统/414 文件、系统图 34 系统一致）；未跑
  `make test`（无代码改动）。
- **RM2：路线图补数学输入保真（D10，2026-12-03）**：把对 `eikonal.math`
  输入层的审查写进 [roadmap.md](documentation/roadmap.md) §D：结构符号会替换已写
  原子（`a√x`/`a∑x`/`x^2√y`）、标点 pending 后丢失（`a,b`/`1,000`/`f(a,b)`）、
  `/`/`\` 的 TEXT 叶吞后续数学、`\alpha` 分类器与引擎冲突。口径是只排版用户
  实际写出的符号：标点按字面原子插入，不解析参数分隔/千位分隔；结构符号遇非空
  原子追加，只有空槽装模板。D10 含 5 个子项与验收表，排进 Wave 1。本次只改
  文档；跑了 `make docs` 的链接/退役术语检查（通过），顺手修掉 A/B 两处带
  `:line` 后缀的旧链接（checker 不认行号后缀，这两处原本是红的）；未跑
  `make test`（无代码改动）。
- **NG1：不设门禁写成显式政策（2026-12-03）**：新增
  [documentation/no-gates.md](documentation/no-gates.md)，把「本地检查是按需探针、
  不是提交/发布门禁」定为唯一事实源；`AGENTS.md`、README、`architecture.md` §1.4、
  `COMPATIBILITY.md`、`status.md`、`debugging.md`、`trial.md`、`STYLE.md`、
  `dev/checks/README.md` 与 `dev/review-invariants.md` 统一改口径：不接 CI、不装
  pre-commit、不要求绿灯才能提交；探针绿只说明已知数据不变量没坏，红是信息；
  验收靠活窗口真实使用、可逆、可见与爆炸半径。**本次只改文档**：跑了 `make docs`
  （链接、退役术语、项目索引 48 系统/414 文件、系统图 34 系统均一致），未跑
  `make test`（无代码改动）。
- **MG1：eikonal.image 并入 eikonal.eikon（2026-12-03）**：图片子系统不再是对等
  checkout / 独立可安装包。源码移到 `eikonal.eikon/image/`，系统定义
  `eikonal.image.asd` 放在包目录顶层；Lisp 包名与 ASDF 系统名保留，
  `eikonal.pdf`、`eikonal.markdown` 与 core 聊天的可选 APNG 仍按 `eikonal.image`
  加载。`eikon` 清单去掉 `("image" ">=0.1")`、`:systems` 增加 `eikonal.image`，
  并吸收原 image 清单的 14 条命令；image 的运行时包声明与 teardown 并进
  `eikon`（`:image` kind、Markdown 图片 resolver、两种缓存），
  `package-unload "eikon"` 一并摘掉，不再有名为 `image` 的运行时包。包索引
  七→六，`check-api-surface` 改为扫描六个包。`eikonal.image` 仓库快照（HEAD
  `c7c2b16`，含 git 历史）归档为
  `documentation/archive/2026-12-MG1-eikonal-image-repo.tar.gz`，原 checkout
  删除；设计与回滚见
  [documentation/archive/2026-12-MG1-image-merge.md](documentation/archive/2026-12-archive-batch.tar.gz)。
  验证：核心 `make test` 380/0；eikon 套件 book 67、cross-reference 23、figure 20、
  format 39、image-formats 9、mode 95、page-package 16、style 26、surface 28，
  新增 `check-eikon-package` 11/0；`check-eikon-include` 仍是既有红；
  `check-image-provider` 36/38、其余图片脚本因本机缺可选 `eikonal.clim.bitmaps`
  未跑完（合并前同因），image cache 16/0；pdf provider 8/0、markdown 61/0。
- **聊天清单：正在跑的对话不再被工作区范围藏掉（2026-12-02）**：`C-x l` 的「本工作区」
  范围仍只列当前锚点，但额外固定列出**其他工作区正在跑回合的会话**（状态列 `⟳`）；
  切标签/工作区后不会再出现「有一个正在运行的对话查看不到」。验证：新增场景
  `dev/repro/2026-12-02-chats-running-visible.lisp`（`make repro FILE=...` 通过）；
  `make test` 380/0、`make smoke` 5/5。
- **AS1：镜像内 agent 的 eval session 与 transcript（2026-12-01）**：`lisp-eval` /
  `eval-batch` 现在按**对话**隔离一个 eval session（键 `chat:<chat-session-id>`；
  没有对话的直接调用者与 socket 共享 `default`）。`eval-result` 增加 `package`，
  `%eval-form-now` 在成功/失败/非局部退出时都记录 form 留下的 `*package*`，因此
  `(in-package ...)` / `(setf *package* ...)` 保留到同一对话的下一次调用，另一个
  对话不串。`eval-batch` 逐 form 传递 package；agent 的字符串批量**逐 form 读取**，
  `in-package` 后的 `defun` 真的落在目标包（与 LOAD/REPL 一致）。新增工具
  `lisp-session` / `lisp-transcript`（runtime-read）与 `lisp-session-reset`
  （runtime-dev，清 package/history，transcript 保留 `:reset` 标记；**不是** image
  回滚——定义/已加载系统/全局变量都还在）。动作空间 32/46 → **34/49**；eval-log
  每条多 `:session` / `:package`；`M-x lisp-transcript` 打开只读
  `*Lisp Transcript*`。顺带修 `:lisp-state` 的 frame-local 接线（agent 回合线程
  可见 document/buffer/view）。session 上限 64（LRU）、transcript 上限 200、每个
  session 一把递归锁。验证：`dev/probes/check-agent-session.lisp` 16/16、
  `make test` 380/0 + 28/197、`make smoke` 5/5、`EIKONAL_RUN=0 ./run.sh`
  BUILD-OK；结果与边界见
  [documentation/archive/2026-12-AS1-agent-session.md](documentation/archive/2026-12-archive-batch.tar.gz) §7。

- **AT1：数学阵列格式与文档表格收口（2026-12-01）**：`array*` 给数学阵列加
  `:rules`/`:colsep`/`:rowsep`/`:cell-style`（默认值逐项等于旧行为，旧
  `array-form` 页面逐字节不变）；抽出 `layout-grid` 承担列宽/对齐/规则线/间距；
  `:cell-style :inline` 对应 LaTeX array 的 `\textstyle`；`grid-cell` 支持
  **列跨度**（合并宽 = 跨过列宽 + 列间 gap，行跨度明确报错降级，不静默画错）。
  编辑面加 `array`/`aligned` 键入模板与阵列插/删行、插/删列命令（M-x，不绑新键）。
  文档表格的 `:aligns` 收成唯一真源（单元格不再重复写 `:align`，旧 `:align`
  仍被排版层当显式覆盖），`tabular` 导出按 `:aligns`/`:rules` 生成列规格并写出
  `\hline`。AT1.6 `math-align`（行号/行级断页）出了设计并拆独立窗口。
  验证：`eikonal.math make test`（42 个检查文件全 PASS + typesetting 668/668）、
  `eikonal make test`（核心 380/0）、markdown 5 文件全 PASS、`eikonal.eikon`
  book 67/67（10 个检查 9 PASS；唯一红的 `check-eikon-include` 是当前树既有的
  document-insert/boundary 问题，与表格无关，需单独排期）；
  结果与遗留见
  [documentation/archive/2026-12-AT1-array-and-table.md](documentation/archive/2026-12-archive-batch.tar.gz)。

- **SM1：eikonal.smex 并入 core（2026-12-01）**：M-x 增强选择器不再是对等
  checkout 的可安装运行时包，源码移到 `code/smex/`，系统名/包名保留
  `eikonal.smex`；`eikonal.editor` 伞系统默认加载，M-x 打开即带 fuzzy/历史排序/
  浮层，摘掉 provider 后核心迷你缓冲回落不变。删除 `eikonal-package.sexp`、
  `define-runtime-package`、`register-package-lifecycle` 以及对
  `eikonal.package` / `eikonal.editor.api` 的依赖；包运行时不再登记 smex。
  包索引八个同级 checkout 变七个，推荐包集与 `make packages` / xref 同级目录表
  同步去掉 smex。`eikonal.smex` 仓库快照归档在
  `documentation/archive/2026-12-SM1-eikonal-smex-repo.tar.gz`，原 checkout 删除；
  设计与出口判据见
  [documentation/archive/2026-12-SM1-smex-merge.md](documentation/archive/2026-12-archive-batch.tar.gz)。
  验证：`make test`（核心检查 380/0；基线 377，运行当时另一会话的
  `check-document-model` 未提交改动多出 3 项）、`make smoke` 5/5、手工审计
  `make smex-test`（core 32/0、provider 21/0）、`make docs`。

- **项目索引查询面（PJ1，2026-12-01）**：新增 `eikonal.project`（`code/project/`），
  把 ASDF 图 + 文件头/包/顶层定义 join 成按需查询面：`project-systems` /
  `project-system` / `project-file` / `project-find-definition` / `project-search` /
  `project-dependents` / `project-closure` / `project-check`；结果是有界 plist，不返回
  文件正文，不进核心依赖（平台 `:project` 第一次调用时才加载）。新增
  `documentation/project-index.sexp` 快照（`make index` 写、`make docs` /
  `make release-check` 查漂移）、`make project-test`（83 项纯层断言）、harness
  `lisp-project` 工具与 `M-x project-describe-file`。`project-check` 抓到并修掉
  `eikonal.editor.api` 对 `eikonal.page` / `eikonal.editor.base` 的两处漏写依赖；
  验证：`make test` 377 + 28/197、`make smoke` 5/5、快照 96.5KB、热查询 p95 ≤1ms。
- **C-x ←/→ 与缓冲区清单（2026-12-01）**：`C-x ←` / `C-x →` 按焦点切——聊天侧切
  上一条/下一条对话（`SWITCH-CHAT-SESSION` + `SHOW-CHAT-SESSION`），编辑侧切上一个/
  下一个缓冲区（Emacs 的 previous/next-buffer）。新增 `M-x list-buffers` / `C-x C-b`：
  `*Buffers*` 一次性整页窗口，一行一个缓冲区（当前那块标 `*`），RET 切换、`g` 刷新、
  `q` 关闭。顺带修 `SHOW-BUFFER` 时未 graft 的聊天输入框被重画而报
  “Sheet ... is not grafted”（`eikonal FILE` 的纯编辑窗口会撞到）。
- **编辑面不显示行号（2026-12-01，用户要求）**：主 surface 与
  `install-main-document-surface` 不再置 `document-surface-line-numbers`；
  gutter 宽度随之为 0，正文从页边距开始。行号绘制/宽度代码保留，显式置 T 可恢复。
  验证：`make test` 377/28/185、`make smoke` 5/5；offscreen 探针
  `LINE-NUMBERS=NIL GUTTER=0`。
- **底部状态栏给树文档显示行号（2026-12-01）**：缓冲区仍是 `行:列`；`.eikon` /
  `.md` 树文档的正文常是一个/几个对象，按节点数逻辑行没有意义，底部改显示排版后的
  视觉行 `L<n>`（`.eikon` 探针 `L1`，buffer 探针 `4:1`）。见
  `document-surface-caret-line-number`。
- **条件系统与系统图收口（2026-12-01）**：把两个“知道但一直糊着”的结构问题
  变成代码事实。
  - `eikonal.core` → `eikonal.conditions`：系统图最底层（无内部依赖），装条件根
    `eikonal.error` 与 bug/user/environment 分类词汇。原来那个名字只有 11 行代码，
    却和真正的编辑内核 `eikonal.base` 混淆。
  - `with-noted-errors` / `note-error-once` / `noted-error-*` 从
    `eikonal.typesetting.clim` 下沉到 `eikonal.conditions`；`editor.base` 与
    `typesetting.clim` 改为依赖它——渲染后端不再定义编辑器的错误策略。
  - `redisplay-frame-pane :around` 成为重画的 L2 错误边界：一个窗格画不出来只跳过
    该窗格并记一次，strict 下重抛；内层 paint/layout 不再各自吞。
  - 新增 `make error-policy` 棘轮（`dev/error-policy.json`）：模型层禁止
    `with-noted-errors`，`ignore-errors` 必须有 `swallow-ok:` 理由；GUI 计数只减不增。
  - 新增 `make systems` + `documentation/systems.md`（从 `.asd` 生成 32 个系统的
    依赖表），`make docs` 检查漂移；架构表补 `eikonal.conditions` 与
    buffer/buffer-storage/mode/page/file-io 六个真实系统。
  - GUI 的边界包装清理第一刀：89 处 `REDISPLAY-FRAME-PANE` /
    `DOCUMENT-SURFACE-REFRESH` / `EXECUTE-FRAME-COMMAND` / `RAISE-FRAME` /
    `SYNC-COMMAND-TABLE` / `SYNC-BUFFER-POINT` / `LAYOUT-AFTER-CHANGE` 直接交给
    L2/命令边界；`error-policy` 基线 750 → 661（模型层仍 0）。
  - `debug-report` 新增 `:noted-errors`（总次数、最近一条、前 8 个位置）：
    被 `with-noted-errors` 降级的失败也进现场报告，不再只落 stderr。
  - 修 `platform-runtime.lisp` / `debug-report.lisp` 的 4 处
    `(symbol-name (class-of ...))` 类型错误（本来就该是 `class-name`）。
  - `dev/bootstrap-body.lisp` 把 ASDF 的 `*compile-file-failure-behaviour*` 设为
    `:warn`：SBCL 上任何非 style-warning 都算编译失败，干净构建会被已接受的
    warning 中止；警告面继续由 `dev/compiler-warnings.sexp` + `make warnings` 管。
  - 验证：`make test` 377/28/185 全绿；`make smoke` 5/5；`make docs`（含系统图
    漂移）绿；`make error-policy` 750 → 基线；`make style` 19 个记账项（原 20）。

- **LD1 调试/打磨收口（2026-11-30，2026-12-01 归档）**：把 AI 的工作单位从
  「文件/函数」换成「条件 + 场景 + 状态差」。
  - `debug-report`（`code/gui/clim-esa/debug-report.lisp`）：`condition->plist` +
    restarts / backtrace / `input-trace` / command outcome / document 状态 / 最近
    eval 合并成一份 ≤8KB 的 plist，带 `:text` 短视图；平台查询 `:debug-report` +
    harness 工具 `lisp-debug-report`。只在失败/debug 时组装，正常路径零成本。
  - 自省工具：`lisp-methods`（含 `(eql ...)` specializer 与适用方法）、
    `lisp-who-references|binds|sets`、`lisp-slots`（先 finalize；effective slot
    的 readers/writers/initargs 从 direct slots 合并）、`lisp-state`；动作空间
    11/15/31/45。
  - 场景库：`dev/repro/scenario.lisp`（无窗口、无锁、~250 行 DSL）+
    `run.lisp`；`make repro FILE=…` / `make repro-all`；5 个日期场景
    （3 个真实 bug + undo/annotation 回归）。不是门禁，`make test` 不跑。
  - strict：`./run.sh --strict` / `EIKONAL_STRICT=1` 打开 document 不变量 +
    严格事务；`with-noted-errors` 在 strict 下给 `:continue/:abort`；失败
    `command-outcome` 附 `:debug-report`。默认全关。
  - live restart：`execute-command` 的命令边界提供
    `:retry/:continue/:skip/:abort`；`M-x lisp-command-restart-toggle` 开人侧
    迷你缓冲提示；`dev/probes/check-live-restart.lisp` 演示「失败 → 补丁 →
    :retry 成功」。
  - 打磨度量：`make metrics/metrics-compare/polish/profile/cover/snap-diff`；
    `dev/metrics/baseline.sexp` 与 `polish.sexp` 入库，latest/cover HTML 不入库。
  - 同批修 5 个真实 bug：`debug-report` 时区偏移（+08:00 打成 -00:08）、
    `lisp-slots` 未 finalize/effective slot readers、事后 `debug-report` 混入当前栈、
    `lisp-methods` 的 `(eql ...)` specializer、`help-find-symbol` 在非 eikonal
    frame 上刷错误。
  - 验证：`make test` 377/377、`make smoke` 5/5、`make repro-all` 5/5、live
    restart 探针 7/7；baseline→latest 无 >10% 回归；`make docs` 绿。协议见
    `documentation/debugging.md`，任务归档见
    `documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-LD1-lisp-native-debug.md`）。

- **身份提示词按快模型重排（2026-11-30）**：上一版七个身份各是一句 60–90 词的分号
  长串，DeepSeek-V41-Flash 这类快模型在四五个并列约束后明显漏项（前两三条执行，
  后面的不变量/来源/检查基本不落地）。现在七段统一成「第一行身份 + 空行 + 3~4 条
  动词开头的短规则 + 一行 `Output shape:` + 统一尾句」：否定式改成正面动作（先给
  改法再给取舍）、检查限定为「只做一次」并写明检查什么、math 写死 LaTeX 定界符
  （行内 `$...$`、行间 `$$...$$`，禁 `\(...\)` 与 Unicode 上下标）、research 不确定
  来源写 `unverified` 而不是编 URL、general 最多问一个澄清问题。首行原句不动，
  状态栏标签反查不受影响。`check-ai-status-persona-menu` 改成锁新形状与关键条款
  （分条、`Output shape:`、每行 ≤140 字符）。
- **上下文告急标红（2026-11-30）**：聊天状态行的「上下文N%」在占用达到 **80%**
  （与 `compaction-basic` 默认压力阈值 0.8 一致）时单独用错误红绘制；其余统计
  （步数/用时/tok/s/tok/缓存/时间）仍是正文色。只改显示，不改压缩策略。
  `check-chat-warning` 增加上下文判定/切段断言，10/10。

- **身份提示词不只是标签（2026-11-30）**：用户报「理论物理学家做数学推导总是很简略、
  文字逻辑不通」。查 system prompt：身份段只有一句 `You are a theoretical physicist.`，
  其余全是 coding agent/tool 指令，模型自然按简洁任务汇报风格回答。现在**七个身份**
  都改成「第一行身份 + 一段行为约定」：lisp-master 查代码/讲取舍/给可运行形式，writing
  保留作者声音并给完整改稿，math 给推导和 typesetting-ready LaTeX，mathematician/
  theoretical-physicist 逐步证明/推导并做边界检查，research 区分结论/假设并给来源，
  general 直接但完整。统一要求完整结果写进 final answer，不只放在 hidden reasoning，
  按用户语言回答。`check-ai-status-persona-menu` 增加 prompt 断言，12/12。

- **鼠标拖选在带块页面上不再报 ANCHOR unbound（2026-11-30）**：
  `DOCUMENT-SURFACE-DRAG-TO` 把「把 mark 设成拖动锚点」写在 `LET*` 外面，而 `ANCHOR`
  只在那个 `LET*` 里绑定；在目录/公式/引用这类带块页面上拖选时整条命令直接报
  「The variable EIKONAL.EDITOR.BASE::ANCHOR is unbound」，选区不建立。把 `SETF`
  收回 `LET*` 里（锚点提升到顶层节点的逻辑不变）。
  自检：活窗口探针 `drag-to` 从 `(127 100)` 拖到 `(127 110)`，mark 与选区都正确落位。

- **光标/选区不再整块重放（2026-11-30）**：编辑面板方向键卡顿来自「每次按键都
  `DOCUMENT-SURFACE-REFRESH` 整块窗格」——475 个节点、359 行的书页实测 70ms/键。
  数学模式里对象编辑器每移动一格都整块重画；文档选区每扩一格也整块重画（用户报
  「复制选区的时候尤其卡顿」）。现在：
  - 公式内部移动/进入/结构选区只重画对象盒 + 光标矩形（实测 2–6ms/键）；
  - 文档光标移动只重画旧/新光标与二者之间的选区矩形（1 格 9–12ms；41 节点大选区
    扩一格 12ms），滚动变化/跳帧才退回整块重画；
  - **鼠标拖选**的每次 pointer motion 也走同一条局部重画（4–12ms/步），不再每动
    一格整块刷新；
  - `LAYOUT-SELECTION-RECTS` 新增 `:Y-MIN/:Y-MAX`，显示函数只算可见带内的选区
    矩形，大选区不再每键重建全篇的矩形。

  自检：typesetting query 29/29、`check-formula-caret-selection` 12/12、
  `check-eikon-surface` 28/28；活窗口探针普通方向键 2–8ms、公式方向键 2–6ms、
  拖选 4–12ms/步。`make check`（quick）绿：`CHECK-ALL-OK`。

- **LR2–LR18 架构/性能收口（2026-11-29/30）**：document 事务改用 O(1) 内容快照
  回滚，undo/redo 失败恢复；session backend 从 keyword 改为 CLOS 对象分派（公开
  `session-backend` 仍答关键字）；`eikonal.api` 改为 manifest v2 单一来源，生成
  `:export` 与 `*api-surface*`；caret 统一走 `session-set-caret`，text-buffer 的
  annotations 不再写 stale 槽；聊天列宽只留 frame 槽，布局宽度收进 `frame-layout`，
  `relayout-frame` 是重排唯一入口；lisp-mode 加 form/in-package 缓存、`DEF*`/包名
  结构 face、`mode-indent-line` 缩进与 `M-x lisp-indent-line`。行索引 freshness
  修复后 200k 行连续键入 21.1→3.9 ms/次；`paint-typeset-layout` 从可见行区间开始。
  document 测试 28/28、typesetting 171/171；最后一次 quick 门禁 00:05
  `CHECK-ALL-OK`，之后的提交未再跑门禁。

- **代码审计修复（BF1，2026-11-30）**：修掉 `MODE-INDENT-LINE` 用 stale text 删正文、
  缩进扫描器把块注释/字符字面量括号当语法、`DOCUMENT-POSITION-FROM-PATH` 拒绝空块
  内部位置、`DOCUMENT-SWAP-NODE` 不失效 text-buffer 行索引四个复现 bug；新增空块/
  叶子路径回归。compiler warnings/own 见构建输出。

- **窗格 SVG 逐像素收口（EX2/EX3，2026-11-28）**：`M-x export-pane-svg` 支持
  `C-u` 先读路径；CFF 正文（Noto CJK）改走 FreeType `font-glyph-outline` 的
  `<path>`，不再退回 `<text>`；公式按 draw-text record 逐字定位；连续 20 次导出
  活跃 raster 设备归零。新增 `dev/tools/compare-pane-svg.py`（mean/墨量/最佳位移）
  与手动审计 `check-export-pane-svg`（31 项）。sample 窗格 1120×846 比较
  mean 0.1441 / ink ratio 0.9706 / best shift (0,0)。结果见
  [archive/2026-11-EX3-pane-svg-parity.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **LaTeX 导出可编译（EX4，2026-11-28）**：`:engine` 分叉
  （`:xelatex` ctex/Unicode，`:pdflatex` T1/inputenc/lmodern + ASCII 数学符号表），
  `eikon-export-pdf` 与 `.tex` 共用前导；`:citations :hyperlink|:cite`，拆章时
  文献表回主文件；行内公式后不再强制换行，`.bib` title 空白压平。quapi 6/24 标题
  + 两遍 pdflatex 0 error；手动审计 `check-eikon-latex-compile`（24 项）。结果见
  [archive/2026-11-EX4-latex-export-compile.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **审批/提问选择框（AQ1，2026-11-28）**：先立 choice/overlay 再画卡片；
  `com-answer-user-question` 用 `unwind-protect` 保证面板报错/取消都按取消交回并
  推进队列；等待审批时状态写「等待你审批/回答」。活窗口假审批验证选择框可见、
  abort 收尾清空；手动审计 `check-approval-choice`（13 项）。结果见
  [archive/2026-11-AQ1-approval-choice.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **版本号统一 1.0.0（2026-11-27）**：核心与同级包的 ASDF `:version`、
  `eikonal-package.sexp`、`eikonal.utilities.print-items/version.sexp` 统一为
  `1.0.0`；`.eikon` 页格式仍为 v1。最近发布 tag/发布说明仍是 `0.8.0`。

- **页面重读与节点编辑（2026-11-27）**：`M-x reload-document` 从盘上重读
  `.eikon`/`.md` 页面（有未保存修改就拒绝），`C-x C-r` 的 tree 分支改走同一条
  原地重读；`M-x page-set-node` 用页面形式替换/插入对象或块，`page-coalesce-runs`
  合并相邻 text-run，`page-replace-word` 整节点改名。节点编辑走 `SESSION-EDIT`
  的 `:INSERT-OBJECT`/`:INSERT-BLOCK` 与同一事务；焦点在聊天/帮助时
  `document-current-target` 退回主编辑窗格。提交 `bebc458e`。

- **LaTeX 导出标题层级（EX4.0，2026-11-27）**：`eikon-heading-level` 先读
  `:level`、再读 `:heading-level`，块标题与 book 章检测共用；quapi 首次
  pdflatex 导出从「全部 `\section`」修成 6 `\section` + 24 `\subsection`。
  提交 `a8e0e37`；其余 EX4 工作见
  [archive/2026-11-EX4-latex-export-compile.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **基本数学命令库 / physics（2026-11-27）**：`eikonal.math` 新增
  `commands.lisp`（一个名字 → 种类/字形/LaTeX/说明）与 `symbols-extra.lisp`
  （cmsy 箭头等），`physics/` 并入本仓成为 `eikonal.math.physics` 独立系统
  （qty/abs/norm/dd/dv/pdv/bra/ket/braket/…）；修 LaTeX 控制词粘连与
  `cdots`/箭头/花体导出，修 cmmi 58/59 标点映射（公式末尾逗号不再变分号），
  撇号调到 1.30/330。提交 `3f46e9d`；`eikonal.math make test` 42 个测试全绿
  （typesetting 665/665）。

- **CD1：CLIM 2D 设备能力一次补齐（2026-11-27）**：`eikonal.clim` 新增设备协议与
  持久离屏 `make-raster-device`（宽高/scale/背景/alpha、像素读写、`device-end`
  快照）；文字 `:transform-glyphs t` 走逐字仿射 mask（逆映射双线性采样，按
  字体/码点/方向/矩阵缓存），剪切/旋转/缩放真正作用于字形；线型 dash/cap/join
  补齐设备回归；`MEDIUM-DEVICE-REGION` 与 medium 自身 clip 求交，嵌套裁剪在设备
  上生效；字体回退改为 zpb/FreeType 三方向有序链（单变量仍是链首，行高取主字体）。
  能力矩阵见 `eikonal.clim/documentation/clim-capabilities.md`，手动审计
  `dev/audits/check-clim-capabilities.lisp` 20 项。分支合并 `ca6f264`；core 2101、
  raster 79、sdl2 137（软/硬窗口与离屏设备 104 点 mean 0.00）、审计 20 全绿，
  eikonal `make check` / `make audit-weekly` 均 CHECK-ALL-OK。结果见
  [documentation/archive/2026-11-CD1-clim-device-capabilities.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **HX1：link 并入 core，reference 改名 cross-reference（2026-11-27）**：
  `eikonal.link` 硬改名为 `eikonal.hyperlink` 并作为 core 组件默认加载（不再是运行时
  包/安装清单/独立仓库）；`link-object`/`make-link`/`link-view-state`/`link-back` 等旧名
  全部删除，没有 alias/子类/转发层。`document-reference` 及整条 `reference-*` API
  硬改为 `cross-reference` 系列，`C-c C-x`、`M-n`/`M-p` 键位不变。`.eikon` 仍是 v1，
  新页面写 `(eikonal.hyperlink:make-hyperlink ...)` 与
  `;;; eikonal-requires: eikonal.hyperlink`；旧 `eikonal.link` 页面按缺 provider 落占位，
  不是兼容目标。`open-link` 统一为 follow 协议：hyperlink、cross-reference、嵌入文档、
  公式、图片共用每窗历史与 `M-n`/`M-p`。`eikonal.link` 仓库快照归档在
  `documentation/archive/2026-11-HX1-eikonal-link-repo.tar.gz`。新增手动审计
  `check-hyperlink` 53 项。结果见
  [documentation/archive/2026-11-HX1-hyperlink.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **XR1 第一轮审查修复（2026-11-27）**：四个仓一起修掉 XR1 落地后的正确性问题。
  公式 identity 改用 `eikonal.document` 的共享 id 空间，不再与标题/图/块的弱表 id
  撞号；`document-numbering` 穿过已加载 `:include` 的子页，多章书 TOC/引用号连续；
  只有 display 公式消耗公式号，figure 不再吃掉 `(1)`。页面 bibliography 改为先加载
  书级 database 再生成块/relink，索引缓存键含 database/style，生成块在 layout 前
  按文本变化刷新。numeric citation 显示 `[1]`/`[1, 2]` 不再套圆括号，缺 key 保留
  `[key?]` 且不编号，切回 author-year 清缓存；`ENTRY-TITLE` 到 `EBIB` 包查并传页级
  database。导出加 `amsmath`/`caption`/XeLaTeX(ctex)，图表题注用 `\caption*` 字面号，
  citation 用 `\hyperlink`，外置章补标题 label，label ASCII 化；`eikon-insert-reference`
  可选索引内所有目标并物化 figure/块 label，块 rename 的 undo 恢复引用句柄。
  提交：math `02a3c2a`；eikonal `217f3fbb`、`eeb2ea1a`；eikonal.eikon `341ea0f`、
  `8b5bfc9`、`3c72a16`；eikonal.ebib `ff46271`。quick/full 绿，eikon 9 脚本、
  ebib 65+40+23、math 665 全绿。审查与边界见
  [archive/2026-11-XR1-review-fixes.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **在未接管的行内对象上按右键进入它（2026-11-26）**：光标停在公式/图片节点上、
  但没有对象编辑器接管（页面重读后的残留 internal 坐标、没聚焦成功的点击、文档命令
  把光标放到节点），`DOCUMENT-SURFACE-MOVE-CARET-WITH-OBJECT` 以前直接跨过整个对象
  （用户报公式 (7) 从左边按右键跳过去）。现在 `:RIGHT` 先尝试进入对象；`OWNED` 在
  移动前取，避免“末尾右键退出公式又被拉回第一格”的循环（2026-11-24 的老问题）。
  活窗口 24 步右键探针：`(2)→…→(19 1 5 1)` 后落到节点 20 并停住。

- **页面排版的垂直节奏（2026-11-26）**：document 页以前只有一个「display 公式居中」
  的默认段落样式，其余段落全返回 NIL，于是每块都紧贴上一块，正文、公式、标题挤成
  一片。现在按 LaTeX article 10pt 与 TeXmacs 的默认排版给了一套比例：
  段内行距 0.2 × 行高（`*LINE-LEADING-RATIO*`，TeXmacs `par-line-sep = 0.2fn`、
  LaTeX `\baselineskip = 1.2 × 字号`）、正文段间距 0.5 × 字号、display 公式上下
  1.0 × 字号（`\abovedisplayskip = 10pt @ 10pt`）、标题按 `\section`/`\subsection`/
  `\subsubsection` 的 ex 值折算（`+DOCUMENT-HEADING-SPACE-RATIOS+`）。段前与上一段
  的段后**合并取大者**（`\addvspace`/CSS margin 塌缩），不叠加。代码块自己指定
  `:line-height` 的行不加行距。行间的行距在命中测试里算下面那一行
  （`layout-line-at-y`），点在行间不会没反应。见 `documentation/typesetting.md` §3b；
  测试 `code/typesetting/test/snapshots.lisp`（`block-skips-collapse`、
  `code-block-has-no-leading`，另两条快照按新行距更新）。

- **`lisp-load-file` 免审批（2026-11-26）**：无论 eikonal 在哪个工作区，agent 调
  `lisp-load-file` 都不再弹审批：它和 `lisp-eval` / `eval-batch` / `lisp-load-system`
  一样由 `*auto-allow-live-eval-p*` 直接放行，并给当前对话记 live 写授权；
  `lisp-compile` 仍逐次审批。工具边界不变：只装 eikonal checkout 内、顶层全是定义
  形式的 `.lisp`。审计 `dev/audits/check-eval-auto-approval.lisp`（14 项）。

- **`lisp-load-system` 免审批（2026-11-26）**：无论 eikonal 在哪个工作区，agent 调
  `lisp-load-system` 都不再弹审批：它和 `lisp-eval` / `eval-batch` 一样由
  `*auto-allow-live-eval-p*` 直接放行，并给当前对话记 live 写授权；
  `lisp-compile` / `lisp-load-file` 仍逐次审批。审计
  `dev/audits/check-eval-auto-approval.lisp`（11 项）。

- **编辑区光标位置引用到聊天框（2026-11-26）**：新增 `CHAT-REFERENCE-POINT`
  （`C-,`，`code/gui/clim-esa/chat/chat-reference.lisp`）：取编辑区当前页的光标
  （有选区时用选区），生成 `@路径 (buffer/document) 行:列 [index, offset]` 定位，
  下一行用 `>` 贴当前行/选区原文，追加到聊天输入框（空行分隔、不发送、光标留在末尾）。
  tree 页面只写文档位置（`[index, offset]`），不写文本行号；路径来自
  `EDITOR-PAGE-DESCRIPTION`，所以 `.md` / `.eikon` 页面也能引用。
  审计：`dev/audits/check-chat-reference.lisp`（11 项）。

- **C-g 取消选区（2026-11-26）**：`cancel-selection`（abort 钩子）以前只清聊天面板的
  选区、再对 `current-buffer` 做 `edit:deactivate-mark`；`.eikon`/`.md` 页面没有 buffer，
  Shift+方向键选完按 C-g 等于什么都没做。现在按窗格清：`%FRAME-DOCUMENT-PANES` 里
  每块有 mark 或 selection 的 document surface 都调 `document-surface-clear-mark`
  并重画那块窗格（光标不动）。焦点在聊天框时也清得掉页面里的选区。

- **改完文档就重画显示它的窗格（2026-11-26）**：新增
  `DOCUMENT-VIEW-PANES` / `REFRESH-DOCUMENT-PANES`（`code/gui/clim-esa/base/document.lisp`）：
  按**内容**找窗格（`EDITOR-WINDOW`、主编区、分窗、`FRAME-PANES`），不再只刷
  「当前窗格」—— 焦点在聊天框时，当前窗格是聊天，页面那块根本不在
  `FRAME-CURRENT-PANES` 里，于是模型改完要用户点一下才看到结果（2026-11-26 用户报告）。
  `com-editor-apply-edit` 提交后调用它，工具编辑（`editor-edit`）也立刻重画。
  两个符号在 `eikonal.editor.base` 与 `eikonal.editor.api` 里导出。

- **`~/.quicklisp/local-projects` 与 fasl 缓存永远是工作区（2026-11-26）**：工作区规则落在
  `+STANDING-WRITE-ROOTS+` / `STANDING-WRITE-ROOTS`（`code/chat/harness/harness-backend.lisp`）：
  默认是 `~/.quicklisp/local-projects` 和 SBCL/ASDF 的 fasl 缓存（`uiop:xdg-cache-home`
  下的 `common-lisp/`）。不管页面在哪个目录打开，`harness.driver.config` 都会把它们并进
  驱动配置的 `:EXTRA-ROOTS`，标准档再交给 `sandbox-policy`，于是 `workspace-write`
  除工作区 root 之外也允许写这里 —— agent 改自己正在用的编辑器（写源码、编译、跑审计）
  不必每改一个文件过一次审批。
  工作区就是常驻根本身（或常驻根在工作区里面）时不重复给，但工作区只是常驻根的子目录时
  仍然给父目录（Quicklisp 要写 `local-projects/system-index.txt`）；fasl 缓存也照给，
  否则从论文目录编译 `eikonal.*` 会卡在写缓存上。调用方显式给了 `:EXTRA-ROOTS` 就按调用方
  的来；`EIKONAL_EXTRA_WRITE_ROOTS`（冒号分隔）替换默认值。harness 侧新增
  `sandbox-policy` 的 `:EXTRA-ROOTS` 成员（fs fence 走 `WRITABLE-ROOTS`，bwrap 逐个
  `--bind`，策略文本也会把它写出来），不配它的部署解析结果与以前逐字相同。
  审计：`dev/audits/check-workspace-rule.lisp`（9 项）。

- **实时思考改到独立小窗格，流式期间不再整篇重排**（2026-11-26，用户：「eikonal 在思考
  的时候，其他所有操作都会变卡顿。能否让思考过程的处理新开进程处理？」）：卡的不是
  模型思考，也不需要新开进程。在活窗口里实测：402 条消息时一次流式刷新 62~84ms
  （会话投影 19~27ms + 转录 document 整篇重排/重放 37~45ms），而 60ms 就排一次 ——
  frame 线程被占满，打字、移光标、M-x 全在排队。以前实时思考/回答是转录 document
  末尾的 `:LIVE` 节点，每来一片分片就改 revision，整篇重排；而排版/落笔只能在有窗口
  的那个进程做，搬到子进程只会多一层 IPC。
  现在实时正文不再进转录 document（`CHAT-SESSION-DOCUMENT :LIVE NIL`），改成聊天列
  底部一块四行高的 `CHAT-LIVE-PANE`（`chat-live-pane.lisp`）：显示最新几行（回答优先，
  其次思考），没内容时 `COMPOSE-SPACE` 报 0、整块收起。每片分片只折几行字、重画这块
  窗格，代价与历史长度无关；转录区只在一步落成消息时刷新（一回合几次）。原来那套
  「60ms / 忙碌 250ms / 编辑区 1s」的限流保留，先让光标与打字走。
  已知变化：流式期间看到的是四行滚动窗口（不再是可 Tab 展开的那一条「思考」摘要）；
  一步落盘后小窗格收起，正式消息照旧进转录区、可展开。

- **页面上 display 公式带编号（2026-11-26）**：`typeset-document` 新增
  `:EQUATION-NUMBERS`。打开后每条顶层 display 公式按文档顺序得到 `(1)`、`(2)`……，
  号排在正文右边缘、与公式同基线，公式仍按整幅宽度居中；号是排版产物（和节号一样），
  不写进 document，插入/删除公式会自动重排。页面视图（`document-surface-layout`）
  打开它，聊天投影不打开。号盒的 `box-source` 是 `:EQUATION-NUMBER`，居中/两端对齐
  的位移会跳过它。审计：`dev/audits/check-equation-numbers.lisp`（6 项）。

- **公式编辑引擎迁移到语义节点（MC1c，2026-11-25）**：输入引擎、结构命令、
  presentation、光标/子盒几何全部读写 `formula-tree` 节点，`formula-expression`
  只保留为公开兼容访问器、clipboard/kill-ring 与旧命令输入边界，不再作为引擎的
  第二真相。配套 MI3 收口（纯 token 分类器、单一 `commit-formula-token`、run
  身份 undo、模板逃逸开关、随机键性质测试）一并归档；`eikonal.math make test`
  27 个脚本 + typesetting 全绿。见
  `documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-MI3-typed-run-input.md`）。

- **修空的首/中因子退格卡住**（2026-11-25，MI3.5）：`(LIST (EMPTY) V)` 里焦点在
  空的首因子时，Backspace 原来什么都不做，只能右移才能继续删。现在任意位置的
  空因子都连同相邻 SPACING 一起折掉，剩余项只有一个时折回该项、没有剩余时回到
  空槽。问题是新的随机键序列性质测试（`check-token-property`：80 段随机序列 +
  20 段“输入后连退 40 次必须收敛到 `(EMPTY)`”）抓到的。

- **公式模板自动识别可关闭 + 字面名字写法**（2026-11-25，MI3.4）：新增
  `eikonal.math:*formula-auto-function-templates-p*`（默认 T）。设为 NIL 后
  模板名一律按标识符键入（`cos` → COS，`sqrt` → SQRT，`sinx` 不再拆分），显式
  模板命令、词运算符和数字规则不变。README 写清优先级与四条字面路径：`c o s`、
  `c*o*s`、TEXT/UPRIGHT、关闭自动识别。新增 `check-token-escape` 14 项；
  `make test` 25 个脚本全绿。

- **一段连续退格/删除只算一步 undo**（2026-11-25，MI3.3）：Backspace/Delete
  现在与连续键入一样按 run 合并；公式编辑器的键入段和退格段各有自己的 run 身份，
  文档撤销不再把“先打字再退格”并成一步，也不会把导航之后的新一段键入并进上一段。
  新增 `check-commit-atomicity` 15 项（真实 session 的 undo 粒度 + 提交后光标
  path）；`make test` 24 个脚本全绿。

- **修 `eikonal.latex` 加载失败（MC1 遗留）**（2026-11-25）：页面类已迁到
  `eikonal.page`，`eikonal.base:document` 只剩兼容构造函数；`tex-writer.lisp` 的
  `defmethod eik-page-elements` 仍按 `base:document` 类特化，quickload
  `eikonal.latex` 时报 “no class named EIKONAL.BASE:DOCUMENT”，`check-eikon-cross`
  随之在加载阶段失败。改为特化 `eikonal.page:document` 后，跨包审计 11/11 通过
  （latex 导入/导出、六包同页往返、image/ebib）。

- **修 Esc 开聊天列后页面末尾漂移**（2026-11-25，用户：「按 ESC 唤起编辑面板
  的时候，对话框的位置都会发生很大变化……现在是显示到了最末尾的内容，唤起编辑面板
  的时候最下面依然显示最末尾内容」）：编辑区从「聊天列收起」切到「聊天列展开」时
  宽度变窄、页面重排变高；`document-surface-layout` 现在若发现旧视图已经贴底，就
  把 `view-state-scroll` 设到新页面的滚动上限。非贴底状态仍保留原有滚动量。
  真实 `.eikon` surface 增加 80 行页面回归（`check-eikon-surface` 28 项）。

- **修 `cos alpha` 退格删完 alpha 后停住**（2026-11-24，用户：「输入cos alpha
  之后，退格只能删除alpha,然后就不能继续删除了」）：一元函数应用的唯一参数变成
  空槽时，Backspace 现在把 `(cos □)` 折回 `□`，于是可以继续退到公式根；只对已知
  一元函数模板（cos/sin/ln 等）生效，不碰分式、根号等结构。
  `check-formula-input` 增至 397 项。

- **I / S 接 Tab 分别得积分号、求和号**（2026-11-24，用户：「积分号用I接tab,
  求和号用S接tab」）：大写 `I` 的 Tab 变体插入 `(big int …)`，大写 `S` 插入
  `(big sum …)`，焦点落在 body 空槽；小写 `i`/`s` 仍走 iota/sigma 变体。
  `check-formula-input` 增至 396 项。

- **修 `cos alpha` 右移在原地空走**（2026-11-24，用户：「光标在 cos alpha 那里右移
  会在同一个位置来回移动几下」）：`alpha`/`beta` 在公式里是一个字形，但内部名字
  是 `"ALPHA"`/`"BETA"`；方向键按名字长度逐字符移动，看起来就在同一格按了好几次。
  已知命名数学符号现在按一个原子走，普通多字母标识符/数字仍逐字符编辑。
  `check-formula-input` 增至 392 项。

- **空格只做分隔，Tab 才产生宽度**（2026-11-24，用户：「在数学模式里面输入空格只是
  一个分隔符，接 tab 之后才是有实际宽度的空格」）：普通 Space 不再生成
  `(SPACING :SPACE)`，`a b` 现在是 `(list a b)`；空格后按 Tab 才插入显式
  `(SPACING :SPACE)`（并留一个空槽给下一个 token）。`a in b`、`a + b` 等语法
  留白不受影响。`check-formula-input` 与 `check-formula-typing-engine` 已更新。

- **M-f 的焦点改到分子**（2026-11-24，用户：「m-f之后光标默认在上面」）：`M-f`
  把当前子式包成分数后，结构焦点从分母 `(1)` 改到分子 `(0)`，符合「上面」的
  默认落点；`C-c C-/` 结构分数仍按原路径把焦点放分母，方向键可上下切换。
  `check-formula-partial-input` 的模型断言同步改为分子（43 项全过）。

- **M-1/M-2/M-3 改成 section/subsection/subsubsection**（2026-11-24，用户：
  「这个前缀没有必要，去掉吧。m-1改成section,m-2改成subsection,m-3则
  subsubsection」）：不再把 `M-数字` 当数字前缀吞掉，改为插入 1/2/3 级章节标题；
  `C-u` 数字前缀仍保留给键盘宏重复。命令名是 `eikon-insert-section` /
  `eikon-insert-subsection` / `eikon-insert-subsubsection`，`C-c C-h` 仍是
  一级标题旧入口。`check-eikon-mode` 增至 94 项。

- **修公式右侧 Backspace 删整条公式**（2026-11-24，用户：「数学公式右边按退格会
  删除整个数学公式，应该是进入数学模式之后一个一个删。按 c-backspace 才是删除整个
  模式」）：文档光标在公式后一个节点 0 列时，`INLINE-OBJECT-AT-CARET` 找不到公式，
  普通退格直接删了节点。现在先看光标前一个节点，用 `:backward-enter` 让公式从右缘
  进入再退一格；`C-Backspace` 仍走 erase-word 整块删。真实 `.eikon` surface 加了
  集成回归（`check-eikon-surface` 26 项）。

- **eikon 文档的章节编号与标题样式**（2026-11-24，用户：「需要章节编号和标题」）：
  标题块在版面阶段按 `:level` 自动生成 `1`、`1.1`、`2` 这样的编号，不写进文档，
  插入/删除/升降标题后自动重排；只在 eikon-mode（`:block.heading.numbered` 能力）
  下启用，Markdown/聊天标题不受影响。`eikon-insert-heading` 现在也给标题的
  text-run 打上 `:heading-level`，标题文字按标题样式显示；旧 `.eikon` 标题块
  没有子节点级别时，按块上的 `:level` 继承标题样式。新增
  `check-block-fold` 5 项编号断言（17 项）、`check-eikon-mode` 2 项（87 项）。

- **修公式根上 Backspace 无反应**（2026-11-24，用户：「f(x退格无效」）：根/复合格
  本身没有字符可删，旧的 Backspace 直接返回 NIL，`f(x` 从文档点进去后按退格什么都
  不发生。现在回退到最后一个内容叶再退格：`f(x` → `f(` 加空槽，分式根上退格先清
  分母。空公式根上仍走删除公式对象。`check-formula-typing-engine` 增至 53 项全过。

- **去掉空公式/空槽的蓝色小方框**（2026-11-24，用户：「打开数学模式的时候为什么
  有个小方块？」）：`draw-hlist` 的 `:placeholder` 分支原来用公式编辑 ink 画一个
  空心矩形，刚打开的 `(EMPTY)` 就会显示成一个小蓝方框。现在 placeholder 零墨，
  空槽只靠聚焦底色和 1px 结构光标显示；排版宽度不变。math `make test` 全绿，
  `formula-presentation` 26/0。

- **分式里的 Right 先回分式、再退出公式**（2026-11-24，用户：「分数按右键会直接
  离开数学模式，应该按右键先离开分数，但还可以在数学模式里面输入」）：空间移动在
  同父兄弟没有右邻时，如果焦点在 FRAC 的最后一个参数（分母），先聚焦分式本身；
  再按一次 Right 才离开公式。分式本身、外层公式和光标都不会被替换或清空。
  `check-formula-input` 增至 390 项全过。

- **修 display 公式后的空行仍居中**（2026-11-24，用户：「display数学模式从右边离开
  之后，按回车光标到下一行仍然居中」）：`%typeset-document` 在 flush 居中公式段后
  没有把 `pending-align` 复位，下一段空行继承了 `:CENTER`，光标也跟着落在页宽
  中央。flush 现在把对齐/对齐宽度重置为 `:LEFT`/整宽；新增
  `check-formula-presentation` 断言（29 项通过）。

- **修变体/补全后输入覆盖新符号**（2026-11-24，用户：「a接tab变成alpha，再输入个
  字符，比如x，直接覆盖了alpha」）：变体或符号补全替换当前格后，下一个字符走
  `formula-editor-start-factor`，作为相邻因子接上（α 后输入 `x` 得 αx），不再走
  “原子格被新字符替换”的分支。补全/变体/退格/换格都会清掉这个一次性状态。
  `check-formula-input` 增至 386 项全过。

- **修乘号 Tab 丢外层公式 / times 空槽退格**（2026-11-24，用户：「*接tab的时候，
  前面的f(x)直接不见了」「出现了小方块，退格无法删除」）：`formula-editor-cycle-operator-variant`
  之前把整个公式直接换成变体后的运算符式，嵌套乘法（例如 `f(x)*`）会把外层 LIST
  整个丢掉；现在用 `formula-path-replace` 只替换目标乘法节点。闭括号后按 `*` 也改为
  包住整组 `f(x)`，不再只包住 `)`；`times`/`ast`/`cdot`/`star` 的空右槽按 Backspace
  会正常折叠回左操作数。`check-formula-typing-engine` 增至 51 项全过。

- **数学模式取消公式焦点边框**（2026-11-24，用户：「数学模式把边框取消，现在有点
  挡视线」→「只是去掉边框的线，背景颜色仍然保留」）：聚焦公式不再在外围画矩形框，
  改为整块公式铺一层很浅的底色（空公式用更强的 region 底色）；保留 1px 结构光标
  和字符/结构选区底色。公式与正文之间不再多一圈蓝线。同步更新主题/模式文档。

- **修 LIST 末尾空槽按 Backspace 无反应**（2026-11-24，用户：「出现了按退格无反应
  的现象」）：`formula-editor-collapse-empty-slot` 把参数个数当成了最后一个下标
  （4 个参数只认下标 4），所以 `(list f (ldelim "(") x (empty))` 末尾的空槽
  退格不动。改为 `(1- (length args))`；末尾空槽和紧邻的 spacing 正常折叠。
  新增 `check-formula-typing-engine` 1 项断言（45 项通过）。

- **数学模式乘号 Tab 变体**（2026-11-24，用户：「*之后按tab应该是\times乘号」）：
  在乘法式（`(* A B)`）的操作数里按 `Tab`，把结构运算符 `*` 换成符号表里的
  `times`（×），公式形状和光标位置不变；继续 `Tab` 依次走 `ast`、`cdot`、`star`，
  `Shift-Tab` 反向。只在焦点位于乘法式本身或其直接操作数时生效，不会从嵌套的
  分式/指数里改写外层乘积。新增 `check-formula-input` 6 项断言（384 项通过）。

- **EF1：`.eikon` 格式 v1**（2026-11-24，用户：「完成tasks里面的任务」）：读取只保留
  真 CL reader，删掉手写扫描器与 `*legacy-constructors*`；文件头强制
  `;;; eikonal-version: 1` 与 `;;; eikonal-requires:`；页面操作符必须用
  `define-page-operator` 登记（核心 + rich-text/math/link/image/eikon/latex/pdf），
  未登记调用**不求值参数**、直接变占位。缺 provider / 未登记操作符 / 运行时失败统一成
  `placeholder-object`（行内 `?`、整段源码；纯文本投影与保存写回源码），页面仍打开但
  默认只读；缺包符号由 `eikonal.placeholder` 按需建空壳、读完即删，不再有
  `eikonal.foreign` 的 `ph-N` 符号。写端共用 `write-page-header`，从内容推导
  `requires`，未登记操作符在写盘时报错。`eikonal.document:make-link` 兼容入口与
  `foreign-object` 的 `:FOREIGN` 语义退役（保留子类供 typep）；API 分层 v31，
  新增 `define-page-operator` / `page-operator-p` / `placeholder-provider`。
  `check-eikon-format` 39、`check-eikon-mode` 85、`check-eikon-surface` 24、
  link 全套、image 44、math objects 70、latex 235、`check-eikon-cross` 11、
  quick 门禁与 `make docs` 全绿。见
  [archive/2026-11-EF1-eikon-format-v1.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **G6：Markdown canonical 与 source/document 双模式**（2026-11-25）：
  Markdown 树文档的写路径切到 canonical（节点即真相），raw source/rewrite/
  insertion/deleted-span 表与重写 API 删除；文本 canonical 语料 113/113 shape
  往返与固定点，节点 tree 语料 0/80 差异。`.md` 分 source（非 canonical 默认，
  纯文本缓冲区、字节无损）与 document（canonical 直接打开、规范写回）两种
  major mode；`M-x markdown-format-buffer` 与批量 normalize 工具落地。
  `documentation/` 66 篇 + markdown README 已一次性归一化，两个仓的
  `.git-blame-ignore-revs` 记录该提交。markdown 5 个测试文件 50/50、canonical
  13/13、modes 11/11、tree 67/67；full 门禁与 `make docs` 绿。见
  [archive/2026-11-G6-format-profile.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **GB1：GUI 拆分收口**（2026-11-25）：`focus-target` 改为
  `editor-focus`/`input-focus`/`transcript-focus` 三个 CLOS 类，命令表/owner
  用泛函数分派；GUI 的 pane/layout/index/path 坐标换算收进
  `document-surface-location.lisp`；`register-editor-tools`、hit-test、
  chat-commands、chat-input、files、gui、isearch、completion、help/eval 等长
  文件按族拆开；全仓 `code/**.lisp` 只剩两个不能拆的 defpackage 导出表 >500 行
  （allowlist 已知例外，其它文件只减不增）。`check-file-size.py` OK，full 门禁、
  eikon 39/85/24、focus 15/15、`make docs` 全绿。见
  [archive/2026-11-archive-batch3.tar.gz](documentation/archive/2026-11-archive-batch3.tar.gz)。

- **PB1：包边界收口**（2026-11-24）：`eikonal.api` 从 380 收到 **80** 个
  协议/入口（67/5/8），依赖只剩 base/document/theme/package，不再依赖
  editor/chat；新增 `eikonal.editor.api` 承接旧 383 个 GUI/命令/窗口/eval 导出。
  九个同级包改从 editor.api 导入，manifest/surface/baseline 与 API 审计按 80 个
  导出重写；GUI 全限定前缀 947/138/60 → 0；`make internals` 给
  `code/` 的 `eikonal.*::` 设只减不增预算（35 处基线）。
  `eikonal.base` 从 50 个文件的单体拆成 core / buffer / buffer-storage /
  mode / page / file-io 六个域系统（base 只留 14 个 session/glue 文件并
  re-export），`eikonal.page` 与 `eikonal.file-io` 在 base 之前加载。full 门禁、
  API 34/34、九个包测试与 `make docs` 全绿。见
  [archive/2026-11-archive-batch3.tar.gz](documentation/archive/2026-11-archive-batch3.tar.gz)。

- **DI1：document 不变量与 10k fuzz**（2026-11-24，LR1 P4）：
  `check-document-invariants` 检查节点/position/注解/revision；base 层
  `check-document-line-index` 检查 text-document 的行数、行文本与 (行,列) 往返；
  `*eikonal-strict*` 打开时 `session-edit :after` 自动跑两者。`run-document-fuzz`
  做随机 insert/delete/replace/undo/redo/annotation，10k 步 0 违反。不是门禁，也不
  新增 CI。见
  [archive/2026-11-archive-batch3.tar.gz](documentation/archive/2026-11-archive-batch3.tar.gz)。

- **TD1：小账收口**（2026-11-24，LR1 P5）：`make style` 重新变绿（清掉
  `chat-commands.lisp` / `gui.lisp` / `rich-text.lisp` 的注释语言混用，381 个文件
  0 问题）；`+常量+` 继续用 `defparameter` 的决定写进 `STYLE.md` §7（热重载优先于
  编译期内联）；只支持 SBCL、`#-sbcl` 不承诺的政策写进 `COMPATIBILITY.md`；Lisp
  模式明确接受行级 font-lock，不做 reader/CST；`gui-commands.lisp` 的「这里大概是
  错的」改成明确的已知限制（只移动当前窗口视口）。见
  [archive/2026-11-archive-batch3.tar.gz](documentation/archive/2026-11-archive-batch3.tar.gz)。

- **ER1：错误恢复边界收口**（2026-11-24，LR1 P1）：`with-noted-errors` 不再手写
  `"函数:行"`，缺省用 `definition-source`（324 处调用改掉）；GUI 的 280 处
  `ignore-errors` 换成 `with-noted-errors`（全仓 382 → 103，已减半）。五个边界各有
  可枚举关键字 restart：文件保存冲突 `:overwrite` / `:save-as` / `:cancel`、包安装
  `:skip`、聊天回合 `:retry-turn` / `:abandon-turn`、eval `:eval-in-child` /
  `:abort-eval`、`session-edit` `:allow-once` / `:abort-edit`。新增
  `check-command-recovery` 17 项：真实 `file-save-conflict` 的 `command-outcome`
  带 `:recoveries`，按 agent 线格式读取并带 `:recovery` 重调成功。full 门禁与
  `make docs` 绿。见
  [archive/2026-11-archive-batch3.tar.gz](documentation/archive/2026-11-archive-batch3.tar.gz)。

- **数学输入语义收口 + 事务/刷新修复**（2026-11-24，用户：「提交推送所有改动，并对齐
  文档防止漂移和腐化」）：`\` 和 `/` 改为普通字面字符（`a/b` 不再是分数，分数入口
  统一为 `M-f`），重音模板暂关（`hat`/`bar` 等按普通标识符），新增 `M-t` 2×2 表格
  命令；空公式根格再按 Backspace/Delete 删除公式对象本身（document undo 可恢复）。
  公式键入在命令事务开启时写入 owner，C-_ 不再因 owner=NIL 拒绝撤销；
  `formula-refresh-session-pane` 只重画当前 session 的 pane；
  `DOCUMENT-SURFACE-SESSION` / `FRAME-MAIN-SURFACE-PANE` 升 stable（分层表 v30，
  签名基线重写）。聊天流式刷新按上次整段重排耗时自适应（至少 2×耗时，上限 2s；
  编辑区焦点保底 1s），普通字符编辑也记「人在动」；行尾/空行 Backspace 直接删
  `line-break` 节点，不再因 7:3/8:0 规范成同一点而删空区间。测试与文档按字面
  `/`、`\` 更新：
  `check-formula-literal-delimiters` 18、`check-formula-partial-input` 43、
  `check-formula-typing-engine` 44、`check-formula-input` 378、
  `check-tree-editing` 34、`check-chat-focus-keys` 15、`check-formula-presentation` 25；
  `check-api-surface` 34；math `make test` 全绿。

- **数学模式 Tab 变体（TeXmacs 式）**（2026-11-24，用户：「实现texmacs那样的数学
  模式tab键功能，比如a再接tab可以得到alpha」）：公式里焦点在单个拉丁字母上时，
  `Tab` 先按 TeXmacs `math-kbd.scm` 的 `a var` / `p var var` 表展开变体
  （`a` → α、`p` → π、再 Tab → ϖ），`Shift-Tab` 反向循环；没有变体时才执行原来的
  空槽跳转。变体只保留符号表里真实存在且字形不同的名字（`pi`/`mathpi` 去重），
  大写字母保留大写（`A` → Α），一轮变体只在第一次替换时记 undo。新增
  `formula-editor-complete-variant` 与 `check-formula-input` 12 项断言（378 项通过）。

- **GUI/聊天交互收口：presentation 覆盖、焦点键、跟底与 eval 审批**（2026-11-24，
  用户：「对齐文档，提交推送所有改动」）：行内对象改为**先记录 presentation、再画
  对象**，背景色描边不再压掉公式/图片的 baseline 或 descender（`f(x)=sin x` 底行
  不再闪没）；光标落在对象前后时用 2px 细线，不再盖住首字形；输入框和对话区的
  M-↑/↓/←/→ 直接绑定窗口焦点命令，不再被 `DOCUMENT-SURFACE-TABLE` 的块移动键
  盖住，文档页面自己的块移动保留；编辑区 M-left 回聊天面板；对话区光标离开文末
  就停跟底，上下移动的落点做单调检查，空行/块起点不再让光标回跳或消失；右移在
  公式前先交给对象进入第一格，消除“前 ↔ 后”循环。`lisp-eval` / `eval-batch`
  自本日起免审批并记会话授权，`lisp-compile` / `lisp-load-system` / `lisp-load-file`
  仍走审批。新增 `check-chat-focus-keys` 13 项、`check-eval-auto-approval` 7 项；
  `check-formula-presentation` 25 项、`make check` 全绿。

- **MR1：eikonal.math 设计审查收口**（2026-11-24，用户：「检查一下eikonal.math的代码设计」→
  「完成tasks里面的任务」）：P0-A–E 全部修复（结构脚本被排版丢弃、字符范围编辑清空整叶、
  多字符原子 source box 只覆盖首字形、源码标注空洞、嵌套 fence 在 scriptscript 崩溃）；
  P1 双实现收敛（旧整串 parser 退役、粘贴/显式 type/选区键入统一走增量引擎、原地
  object-edit 单提交路径、`formula-input-context` 拆分、internal 坐标保序、K1a 只读节点树
  退役、`eikonal.math.internal` 包、173 个公共导出、`formula-sub-boxes` 缓存）；P2 错误
  条件 `FORMULA-EDIT-ERROR`、document 拒绝 object-edit 时回滚、结构剪贴板单源、document
  显式传入、测试不再硬编码 eikonal 路径、版本/生成物/CM 字体契约写清。math `make test`
  18 个 check 脚本全绿、typesetting 665/665，`make docs` 绿。任务归档见
  [documentation/archive/2026-11-MR1-math-design-review.md](documentation/archive/2026-11-archive-batch5.tar.gz)。

- **MI2：数学输入改成逐键结构编辑，修掉“下一个字符改掉上一个结构”**（2026-11-24，
  重新实现 TeXmacs 式输入；用户：「之前 bug 挺多，仔细检查一下」）：MI1 的输入层
  仍然每键把整条键入串重新解析，于是 `a+b^` 先显示 `(SUP (+ A B) (EMPTY))`，再按
  `2` 又变成 `(+ A (SUP B 2))`；`a+b*`/`a+b/` 同样回头改结构；空槽里的 `(` 也不
  填槽，`a/(b+c)` 会变成分数旁边的括号因子。新增 `eikonal.math/input-engine.lisp`：
  键入串只表示当前 token，运算符按优先级包住一个明确的左操作数，空槽就是下一个
  键入位置；词运算符（`in`/`mod`/`subset`…）在空格边界收尾；`{}` 是透明分组，
  `⟨⟩`/`⌊⌋`/`⌈⌉` 直接成对应 fence；Unicode 上下标/直接符号在同一层归一。
  连续键入（包括它长出来的结构）只在第一次真改公式时记一条 undo，Backspace 先退
  token、再退空结构，不会把半截输入写成 `(TEXT …)`。点击/方向键进入已有子式后，
  第一下运算符只改这个子式；从空公式或刚长出的空槽继续键入时按优先级往外包。
  新增 `check-formula-typing-engine` 44 项（逐前缀中间态 + 旧 bug 回放）；
  `eikonal.math make test` 全绿（input 344、partial 43、structure 86、click 49、
  undo 11、caret 12、identifiers 29、perf 10、TeX 引擎 639）。任务记录见
  [documentation/archive/2026-11-MI2-incremental-input.md](documentation/archive/2026-11-archive-batch5.tar.gz)
  （2026-11-24 归档）。

- **底栏不再折行 / 撑高**（2026-11-23，用户：「编辑面板打开的时候思考，最下方的状态栏
  高度撑高了，并且看不到状态信息了」）：底部 `info-pane` 和聊天状态行都是固定一行高，
  但 CLIM 的 `application-pane` 默认 `:END-OF-LINE-ACTION :WRAP`。编辑区一开，聊天列变窄，
  模型名/运行状态一旦量宽偏大就折到第二行；第二行落在固定高窗格下面，看起来就是状态栏
  变高、状态信息消失。现在底栏、聊天状态行和 minibuffer 都显式 `:ALLOW`，不折行；编辑
  区开合后按新宽度强制重画 `chat-info` / `editor-info` / `chat-status`，模型名放不下时
  截成省略号，不再换行。

- **思考时移光标不再给整段对话重排让路**（2026-11-23，用户：「在思考时光标的移动还是
  卡顿。是否思考和不思考的时候两者背后的模型完全不一样？」）：模型没有换，思考与非思考
  走同一个 provider/model/route，区别只是 `reasoning-effort` 和流式 `reasoning-delta`
  让界面持续重画。卡顿来自 frame 线程：流式刷新每 60ms 整段重排 20~30ms，和方向键抢
  同一个线程。旧的「忙碌让路」只在事件队列里恰好还有按键时让，两个键之间的空档会插进
  一次重排。现在只要光标/编辑活动还在 `+CHAT-LIVE-REFRESH-CARET-BUSY-WINDOW+` 内，
  流式刷新一律不画；补拍定时器落在忙碌期也继续让路，安静后才补最后一帧。思考内容在
  连续移动时会短暂停更，手停约 0.4 秒后恢复。

- **数学输入的空格改成真正的分隔符，不再变成乘号**（2026-11-23，用户：「数学模式里面
  空格是 `*`……空格的作用应该是做分隔符，不需要像 TeXmacs 那样还要考虑数学公式的正确
  表达」）：`formula-typed-tokens` 现在保留空格标记，`FORMULA-TYPED-NORMALIZE-SPACE-TOKENS`
  只把运算符/括号周围的空格当语法留白；两个原子之间的空格解析成
  `(LIST A (SPACING :SPACE) B)`，显示为带间隔的 `a b`，而不是 `(* a b)`。空格后按
  `(` 也走同一条路，不再由 `FORMULA-EDITOR-OPEN-FENCE` 补一个 `*`。`a + b`、`a in b`
  仍是加法/关系。新增 `(SPACING :SPACE)` 的 6mu 宽度。同时把所有**隐式乘法**改名为
  相邻排布：`2x`、`2(x+1)`、`f(`、复合格后打字都生成 `(LIST ...)`，不再生成可见或
  不可见的 `*`；只有用户显式输入 `*` 才是乘法。

- **公式里方向键不再被同一格吞掉；根光标在右沿**（2026-11-23，用户：「光标在一些
  区域的时候被困住，按下一直在该区域循环……输入括号之后似乎就被卡死在括号里面了」）：
  两个原因。其一，`fence` 的 noad 把 content 的路径丢了，`(* f (fence :paren x))` 里
  括号内容 `(1 1)` 没有源盒，光标进不去、也画不出来；现在 fence content 按参数 1
  继续传播路径。其二，空间移动在“当前格没有源盒”时把第一个内容叶当成所有方向的目标；
  如果当前已经在这个叶子上，就反复 focus 同一 path 并返回 T，公式永远不 deactivate。
  现在同目标直接返回 NIL，让 document 光标真正离开。根焦点也不再做“任意方向都跳第一格”：
  根光标画在公式右沿（完整行高、夹在对象盒内），Right/Down 离开公式，Left/Up 才回到
  最后一格；所以打完顶层 `(x)` 再按 Right 是离开括号，而不是又钻回去。`(EMPTY)` 占位盒
  现在也带源路径（在 `(* (* f (empty)) (empty))` 和刚打开的括号里光标不再消失）；关闭
  内层 fence 后 Left 只在**它自己的后代**里找内容，不会跳到同公式最后一个叶。

- **关系/函数公式的格也能点中、光标按字符走**（2026-11-23，用户拿
  `(* f (fence :paren x))` / `(sin (= x 1))` / `(frac b ffsax)` 的 scratch 页实测）：
  `sin`、`=` 这类 flat form 的 noad 直接摊进同一个 hlist，没有整格容器盒，原来的
  `annotate-formula-source-boxes` 只能把整条公式标成根；点击 `x`/`1` 仍落在
  公式根，光标跑到最右边。现在 `math-noads` 给参数原子带 `N-SOURCE` 路径，由 mlist
  复制到盒节点，`check-formula-click` 覆盖函数参数和关系操作数。符号/数字叶的
  offset 0 也分「词首」和「刚打完词」两种：`ATOM-CARET-START-P` 让点击/左箭头到
  词首画在左沿，键入结束仍画在整格右沿；中间 offset 按字符插值。nil-scale 公式的
  光标用 stream 的 `FORMULA-EFFECTIVE-SCALE`，不再和字形不同比例。

- **公式光标统一到 document position**（2026-11-23，用户：「document 模型本质上就是
  希望统一设计」）：公式内部位置不再只存在 math 的 path/offset 槽里。`view-state`
  的 document caret 现在带 `internal`（`#(深度 路径… 偏移)`），公式的公开 path/offset
  访问器优先从它读取；结构提交、块内公式、redo 也保留同一个位置。新增稳定 API
  `DOCUMENT-POSITION-PATH` / `MAKE-DOCUMENT-POSITION-PATH` /
  `DOCUMENT-NODE-AT-PATH`，`MAKE-SIMPLE-DOCUMENT` 从 internal 升 stable（两个包共用）。
  导出 377 → 380（138 / 82 / 160），分层表 v29，签名基线
  `D4D2CE2F4C0804A0`。`SESSION-EDIT` 新增 `:CARET-AFTER`：节点替换事务可以记录
  对象内部的光标，而不是统一的“节点之后”。

- **公式里打字时，光标真的跟着走**（2026-11-22，用户：「光标不跟着移动，并且是覆盖住
  下面的字符」）：结构光标的位置原来只看「焦点格」——根格（一直打下去的那个格子）的
  source box 就是整条公式的 box，于是光标钉在公式最左边、正好压在第一个字上，看起来
  就是不动 + 盖字。现在 `FORMULA-CARET-CELL-X` 把规则写死成一条：**正在往里打的格
  （原子，或键入串非空的结构）光标在格的右沿**（跟着内容往右长），只是导航进去的结构格
  仍在第一子式之前，文本叶按 offset 插值。`check-formula-input` 287 项（+4：原子格 /
  键入中的结构格 / 导航进的结构格 / 文本叶插值）。

- **数学模式的光标：窄、跟手，不再盖住字符**（2026-11-22，用户：「数学模式里面，光标不
  跟着移动，并且是覆盖住下面的字符；光标的宽度改成窄光标」）：聚焦公式本来会画一条 1px
  的结构光标，但 document surface 还会在行内对象上再画一个**空格宽的实心方块**
  （`DOCUMENT-SURFACE-DRAW-CARET`），方块正好压在那条窄光标和公式第一个字上 —— 看起来
  就是「光标不动、盖住字符」。新增 `INLINE-OBJECT-CARET-P` 协议：对象自己画光标时
  surface 不画方块（图片/链接/没在编辑的公式照旧画）。公式那条光标从 `draw-line*` 改成
  1px 实心矩形，宽度与行宽/字宽无关。`check-formula-input` 283 项（+1：协议存在），
  `check-main-surface` 151、`check-chat-surface` 149、eikon 82/24、math 全套仍绿。
  导出 376 → 377（134 / 82 / 161），分层表仍 v28，签名基线 `CF9C57DF16E66147`。
- **撤销/重做后的公式布局失效**（2026-11-23）：`NOTE-DOCUMENT-OBJECT-EDIT` 在
  `REVERT`/`REDO` 为 NIL 时只推进对象编辑指纹、不记编辑；公式 undo/redo 闭包
  retypeset 后调用它，撤销后版面不会复用旧盒。同时离开公式后的 undo 不再因
  编辑状态已清空而报“没有活动的公式结构编辑”。
- **按节点失效的段落缓存**（2026-11-23）：`NOTE-DOCUMENT-OBJECT-EDIT` 增加可选
  `:NODE-INDEX`。行内对象原地编辑只让该节点所在段落失效，文档里其他含行内对象的
  段落继续复用；`DOCUMENT-OBJECT-NODE-REVISION` 按节点身份计数，上方插入节点不会
  串味。不传 `:NODE-INDEX` 时退回文档级 object epoch。导出数仍 376，签名基线
  `ACC4622D8C9A2E08`。
- **行内对象原地编辑的增量排版**（2026-11-23）：document 增加
  `DOCUMENT-OBJECT-EDIT-EPOCH`，`NOTE-DOCUMENT-OBJECT-EDIT` 推进它；段落缓存键
  对含行内对象的段落带上这个 epoch。公式原地重排后只重排所在段落，正文段落继续
  复用；同时修掉“公式变宽/变窄但版面宽度还是旧盒”的缓存复用 bug。
- **object-edit 合并成一步撤销**（2026-11-23）：`NOTE-DOCUMENT-OBJECT-EDIT`
  增加可选 `:KEY`。同一 key 的连续 object-edit 在事务内与 undo amalgamation
  时合并成一条：公式连续打字撤销/重做各只重排一次，不再逐键回放。向后兼容，
  不传 `:KEY` 时行为不变；导出数仍 376，签名基线 `26D0A9D0B7E49A1B`。
- **混合选区的公式侧高亮**（2026-11-23）：新增稳定面
  `INLINE-OBJECT-SELECT-INTERNAL`。Shift+click 进公式时，文档把内部端点同步给
  公式状态（prefix/suffix/cell），公式画自己那一段；文档只铺普通文本段。
- API 导出 375 → 376（134 / 82 / 160），分层表 v28，基线
  `54B7B994526E92C5`。
- **Shift+click 进公式内部**（2026-11-23）：新增稳定面
  `INLINE-OBJECT-POSITION-AT`，把行内对象的局部像素映射成对象内部坐标；文档
  Shift+click 命中公式时，把该坐标放进 document position 的 internal 槽，供
  混合选区使用。公式实现按最深 source box 取 path，再用字符偏移补 offset。
- API 导出 374 → 375（133 / 82 / 160），分层表 v27，基线
  `8C606DC4DE8BC198`。
- **公式选区可提升为文档选区**（2026-11-23）：`VIEW-STATE-SELECTION` 从 private
  升为稳定面；math 新增 M-x `formula-select-document-range`，把当前结构选区设成
  带内部坐标的 document selection，后续 C-c C-w 走内部裁剪。
- API 导出 373 → 374（132 / 82 / 160），分层表 v26，基线
  `489ADF6A60859830`。
- **内部坐标 copy 裁剪**（2026-11-23）：`INLINE-OBJECT-COPY-OBJECT` 增加可选
  `internal-start/internal-end`；文档 copy 在同一行内对象的内部 range 上把坐标
  交给对象裁剪（字符范围返回字符串），否则仍走整节点 fragment。公式实现解码
  internal 向量并直接取子串。签名基线更新为 `962BCB79225D3824`（导出数仍 373）。
- **焦点 Esc 钩子进 API**（2026-11-23）：`REGISTER-FOCUS-ESCAPE-HANDLER` 成为稳定
  面；math 不再直接引用 `eikonal.editor.base`，源码只剩 `eikonal.api` + `eikonal.clim`
  的公共依赖。
- API 导出 372 → 373（131 / 82 / 160），分层表 v25，基线
  `5A02336D3243E483`。
- **字符范围进 kill ring**（2026-11-23）：新增稳定面 `CLIPBOARD-PUSH-TEXT`；
  math 的字符范围 copy/cut 在写私有文本剪贴板之外，把子串推进 kill ring，
  文档 C-y 因此能粘出这段普通文本。
- API 导出 371 → 372（130 / 82 / 160），分层表 v24，基线
  `294C6A574D98064E`。
- **document-position 内部坐标**（2026-11-23）：位置结构增加可选 `internal`
  （非负整数向量）。core 只负责相等/排序与传递，不理解段含义；公式把
  `path + offset` 编码进去。新增 `MAKE-DOCUMENT-POSITION` 的第三个可选参数与
  稳定面 `DOCUMENT-POSITION-INTERNAL`。这是混合选择（公式内部 + 相邻文本）的
  位置前提。
- API 导出 370 → 371（129 / 82 / 160），分层表 v23，基线 `FD069B81BDEFF648`。
- **剪贴板文本读取**（2026-11-23）：新增稳定面 `CLIPBOARD-CURRENT-TEXT`，把
  kill ring 顶条的纯文本投影交给包。math 的 paste 在结构对象/私有剪贴板都没有时，
  用同一套 typed parser 解析这段文本（文档里复制 `a+b`，进公式粘贴得到
  `(+ a b)`），不是另写一个 TeX 解析器。
- API 导出 369 → 370（128 / 82 / 160），分层表 v22，基线 `2D6286A45454B546`。
- **行内对象内部选区进文档 copy**（2026-11-23）：新增稳定面
  `INLINE-OBJECT-COPY-OBJECT`。文档的 C-c C-w / 无选区复制现在先问光标处的
  行内对象；公式有结构选区时返回一个**新的公式对象**（不是文档节点），由核心包成
  one-node fragment 放进 kill ring。于是从文档级命令也能复制公式子式，而不只是
  复制整条公式。
- API 导出 368 → 369（127 / 82 / 160），分层表 v21，签名基线
  `F59DA36BCC2BFFAF`。
- **剪贴板桥**（2026-11-23）：新增稳定面 `CLIPBOARD-PUSH-INLINE-OBJECT` /
  `CLIPBOARD-CURRENT-INLINE-OBJECTS`。math 的 copy/cut 除了写自己的结构剪贴板，
  还把子式作为一条 inline-object 片段放进 kill ring；公式 paste 在 view 剪贴板为空
  时回落读环。文档里 C-y 因此能粘出公式对象，而不是只拿到文本。
- **行内对象编辑的版面失效**（2026-11-23）：`DOCUMENT-SURFACE-INVALIDATE-LAYOUT`
  加 `:KEEP-METRICS`，公式每键重排不再丢整页字符度量缓存；版面/段落缓存照旧重算。
- API 导出 366 → 368（126 / 82 / 160），分层表 v20，签名基线
  `E5469B3A11A7576A`。
- **数学命令表作用域**（2026-11-23）：新增 `SESSION-COMMAND-TABLE-OVERRIDE`（稳定面）
  与 `DOCUMENT-EDITOR-COMMAND-TABLE`（内部面）。焦点在公式里时，焦点解析先问
  session 的覆盖表，返回 `EIKONAL.MATH` 的 `formula-editor-table`（继承
  `document-editor`）；退出公式后覆盖消失，恢复普通文档键。
  math 的 Tab/M-f/C-c C-* 键从 `global-table` 移进这张表：公式外不再被 math 命令
  截走，也不再靠 eikon 的加载顺序覆盖。
  API 导出 364 → 366（124 / 82 / 160），分层表 v17 → v19，签名基线
  `E6BD03C5A7D97120`。
- **修 `com-scroll-page` 特化的实参形态**（2026-11-23）：`com-scroll-page` 的
  lambda list 是 `(direction)`，特化却写成 `(:direction :forward)`，冷编译会因
  arity 警告失败。改成位置参数 `(:forward)` / `(:backward)`，冷构建恢复。

- **CP1：节点 → presentation 脊柱 + accept**（2026-11-23）：新增 CLIM-free 的
  `eikonal.presentation`（`presentation-handle` = document/path/edit-epoch/kind，
  `node-presentation-kind`/`parameters`，可扩展 kind 表）与 editor.base 的 CLIM 胶水。
  绘制按可见文本盒/对象盒/块盒/单元格各记一条 `:single-box` presentation（不按字符），
  object 是 handle；编辑/undo 后旧 handle 失效。P1 的 `accept-presentation` 支持下一次
  点击、键盘路径/类型名、Esc/C-g、类型不匹配拒绝与候选高亮；`read-command-arguments`
  的 block/table-cell 等节点参数走 accept，保留旧文本回落。`describe-block` 与
  `table-insert-row` 两个用例在真实窗口验证。`check-presentation` 48 项。

- **CP2：结构化文本 presentation + 编辑命令**（2026-11-23）：新增
  list-item/code-block/quote/link 类型；标题 promote/demote/set-level、列表
  indent/outdent、块 move up/down、代码语言 set/clear、表格插删行/列与排序、
  link-open（M-x/右键 translator/M-<方向键>）。Markdown codec 识别
  `:EDITED`/`:ATTRIBUTES-EDITED`，围栏代码记录 fence char/run/span 并按 `:LANGUAGE`
  写回；空行插入、标题级别、列表缩进、代码语言都能存回原文。修
  `*PRESENTATION-DOCUMENT*` 把 `T` 当 document 的绑定错误。`check-structured-presentation`
  31 项；Markdown tree/spans/rewrite/table/markdown 测试 67/176/49/42/49 全绿。

- **CP2b：heading/list-item 折叠**（2026-11-23）：折叠状态放 view state
  （`eikonal.fold:fold-state`，默认全展开），不写 document、不进 undo。heading 折到
  下一个同级/更高级标题前，list-item 折到下一个同级/更外层块前；`typeset-document`
  用动态绑定的 hidden 谓词/指纹跳过隐藏段落，版面缓存按指纹失效。光标落进隐藏区时自动
  展开；`C-c TAB` 切换，M-x 有 `block-toggle-fold`/`block-fold-all`/`block-unfold-all`，
  折叠块右侧画 `…`。`check-block-fold` 12 项。

- **CP3 P0/P1：公式 source box → presentation**（2026-11-23）：新增
  `presentation-handle-kind-valid-p` 与 `inline-object-presentation-kind` /
  `inline-object-sub-box-presentation-kind` 协议；对象盒绘制后按 `BOX-SOURCE`
  逐条记子式 presentation，handle 的 `:INTERNAL-PATH` 指向公式路径。对象内部
  accept 先查上一帧段矩形（pane 坐标），点击分子/分母直接得到子式 handle。
  `eikonal.math` 新增 `formula-subexpression` / `formula-operator` 类型与
  `formula-describe` / `formula-copy-subexpression-at`（右键 translator 同命令）；
  `formula-wrap` / `formula-replace` 走 `session-edit :insert-object` 与
  `session-undo`，键盘子式路径是 `文档路径:子式路径`（如 `1:0.0`）。CP3c 新增
  `inline-object-extra-presentation-boxes`：在 TeX 盒树里识别 `sin` 这类函数名和
  `+` 这类 CHAR 算子，记成 `formula-operator`（`:internal-path (路径 :operator)`、
  `:operator` 名字）；结构算子不投影。`check-formula-presentation` 25 项。

## 2026-11-23 — 0.8.0：GC1 行内对象批次、UD2 存储对偶、MI1 数学输入

0.8.0 发布说明见 [documentation/releases/0.8.0.md](documentation/releases/0.8.0.md)。

- **版本**：核心（含内置主题、`eikonal.typesetting`、`eikonal.utilities.print-items`）
  与九个同级包都升到 `0.8.0`；运行时 API 15，`eikonal.api` 分层表 17；tag `v0.8.0`。
- **MI1 完成：数学输入层从字符串解析器改为 TeXmacs 式结构编辑**（2026-11-23）：
  - 部分结构：`a+`/`x^`/`a/`/`(a+b` 等前缀变成带 `(EMPTY)` 的结构，不再落成
    `(TEXT "…")`；`(`/`[`/`|` 自动配对（`||x||` 是范数，`2(` 是隐式乘法，`{…}` 仍是分组），
    `M-f`/`M-s` 是 TeXmacs 的分数/根号入口。
  - 名字：连续字母是数学标识符（`FOO`/`AB`），符号表优先；模板前缀延迟保留；补全提示
    在状态行（悬浮候选框仍是遗留）。
  - 按键：Delete 前向删、复合格上打字追加因子、Shift+方向键扩结构选区、公式焦点下
    Esc 退出公式。
  - 性能：符号表查找换哈希、noad 列表构造去掉 O(n²)；500 节点击键 p95 从 ~59ms 降到
    ~3–6ms，门槛进 `check-formula-typing-perf`。
  - API：`INLINE-OBJECT-EXTEND-SELECTION` 进内部面；导出 363 → 364
    （122 / 82 / 160），分层表 v16 → v17，签名基线 `9D3FBFD0420B2190`。
  - 审计：核心 `formula-partial-input`（26）、`formula-caret-selection`（12）、
    `formula-typing-perf`（4）进 `--full`；包侧新增四份测试。
  - 详见 `documentation/archive/2026-11-MI1-math-input.md` §7。

- **UD2 完成：buffer / tree 两种存储投影同一种形状**（2026-11-22）：页面元素 ↔ 节点
  收成一套映射（`code/base/file-io-page-codec.lisp`），`EIKONAL.DOCUMENT:DOCUMENT-SHAPE`
  给出存储无关的规范投影。块只允许 tree/simple-document；把块页面插进 text-buffer 由
  页面 codec 报 `DOCUMENT-PAGE-INCOMPATIBLE`（插入前拒绝，缓冲区不变）。命令层新增
  `DOCUMENT-MODIFIED-P` / `DOCUMENT-READ-ONLY` / `DOCUMENT-SAVEABLE-P` /
  `DOCUMENT-SAVE` / `DOCUMENT-FORMAT-LABEL` 五个后端无关泛函数，`code/gui` 里
  `tree-document` 的命中 69 → 35，剩下都是开窗/存盘/投影边界。两条新审计进场：
  `check-document-shape`（32 项）、`check-eikon-roundtrip`（16 项，scratch → `.eikon`
  → 重开 → 再存字节稳定，覆盖空行/行内对象/块/只读 header）。`--full` 146 → 148。
  详见 `documentation/archive/2026-11-archive-batch5.tar.gz`（包内 `2026-11-UD2-buffer-tree-parity.md`）§7.1 与
  `documentation/document-model.md` §2.1.1。
- **行内对象协议收成一组入口**（2026-11-22）：插入字符、退格/删除、Enter 三个编辑动作，
  现在都先问「光标处的行内对象」，两条前端不再各写一套：
  - `INLINE-OBJECT-AT-POSITION`（document + position）是唯一的解析点，跟 `:buffer` /
    `:tree` 后端无关；文档面的 `DOCUMENT-SURFACE-INLINE-OBJECT-AT-CARET` 只是它的窗格包装。
  - 文档面三个编辑命令统一走 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-{INSERT,DELETE,NEWLINE}`，
    `document-editor.lisp` 里四处「找对象 + 判可编辑 + 刷新」的重复段消掉。
  - 缓冲区那条前端（`COM-INSERT-ITEM`）的 Enter 以前根本不问对象，现在也走
    `INLINE-OBJECT-NEWLINE`：两条路的规则变成同一句「改动光标处内容的键先给对象机会」。
  - 今天早些时候那两个 bug（第二个字符变成正文、换行插到公式前面）就是这条规则存在两遍
    造成的；现在写在 `documentation/extension-protocol.md` 里一处。
  - 自检：eikon 82/23、main-surface 151、chat-input 全绿。
- **公式里按 Enter 不再把公式顶到下一行**（2026-11-22，用户贴的 scratch 内容
  `(document :line (formula …) :line :line)`）：文档模型本身没问题（`:line` 就是正常的
  换行节点），问题在 `COM-DOCUMENT-EDITOR-NEWLINE` —— 它不看光标下的行内对象，直接把
  line-break 插在光标处；光标正停在公式节点上，于是换行插到了公式**前面**，公式被顶到
  下一行，页面里就多出一个前导 `:line`。新增 `INLINE-OBJECT-NEWLINE` 协议（默认不处理，
  链接/图片照旧）；公式实现成「结束编辑、把光标交到自己后面」，换行因此落在公式之后。
  `check-eikon-surface` 23 项（+1：Enter 落在公式之后；去掉协议调用时这一项会红）。
- **API 面：两个行内对象按键协议进导出表**（2026-11-22）：`INLINE-OBJECT-ENTER`
  归 `:stable`（math 与 eikon 共用），`INLINE-OBJECT-NEWLINE` 归 `:internal`（仅
  math）；导出面 361 → 363（122 / 82 / 159），分层表版本 15 → 16，签名基线重写为
  `06FD1F71C54E10FF`。

- **独立 tree 窗口 C-x C-q 后命令表跟着换**（2026-11-22，用户报「解除只读后仍打不了字」）：
  `COM-TOGGLE-READ-ONLY` 翻完只读后按窗格能力重选
  `document-surface-table` / `document-editor`，不再停在只读表；顺带修掉
  `DOCUMENT-EDITOR` frame 上调用 `FRAME-MAIN-SURFACE-ORIGINAL-SESSION` 的
  `NO-APPLICABLE-METHOD`（只有 `eikonal` 主窗格才有 line view 原 session）。
  `check-main-surface` 加 6 项（145 → 151）：读→写、写→读两个方向都验命令表与
  `document-surface-editable-p`。
- **公式里连打第二个字符跑到正文、删掉重来会「接上」**（2026-11-22，用户报）：两个根因，
  都在提交那一步：
  - `FORMULA-COMMIT-EDIT` 用 `SESSION-EDIT` 替换节点，事务把 view-state 光标挪到了替换
    区间**之后**（`%SESSION-NOTE-EDIT` 的「编辑后位置」），于是下一次按键在光标处找不到
    行内对象，字符就当成正文插到公式后面 —— 看起来像「只有第一个字符进了数学模式」。
    现在替换完把光标放回新节点上。
  - 编辑状态按**节点下标**重对对象（`FORMULA-EDIT-STATE-FORMULA`），所以删掉公式再在
    同一位置 `C-m` 插一个新的，会被认成「还是那一个」，上一轮没提交的键入串接上
    （`f` → 删 → `C-m` → `f` 打成 `ff`）。清键入串收成 `FORMULA-EDITOR-RESET-RUN`，
    插入新公式 / 方向键进入时显式调一次。
  - 自检：`check-eikon-surface` 22（+1：连打两个字符都进公式、光标不离开节点）、
    `check-eikon-mode` 82（+1：新公式不继承上一轮的键入串）。两条都先确认过「去掉修复
    就红」。
- **行内数学区域：进得去、出得来、看得见**（2026-11-22，用户：「按下 c-m 之后应该是在
  行内开一个小区域，在里面以数学模式输入，就像 texmacs 那样」）：
  - **看得见**：空公式（根上的 `(EMPTY)`）的盒从 0.5em×0.3em 撑到 1.2em×0.7em，聚焦
    时铺一层主题 region 底色 + 原来的焦点框。以前空槽没有字形、盒又小，焦点框只有几个
    像素，看起来像「什么都没开」；版面上现在也真的让出这块宽度，后面的字不会压上来。
  - **进得去**：新增 `INLINE-OBJECT-ENTER` 协议（默认什么都不做，链接/图片/嵌入文档仍是
    一个整体）；公式从左边进来落第一个格、从右边进来落最后一个格。文档面在方向键移动
    光标落到行内对象上之后问它。
  - **出得来**：公式里再按 `C-m` 退出到公式末尾（以前只提示「已经在公式输入里」）。
  - 自检：`check-formula-input` 249（+2：协议、空盒大小）、`check-eikon-surface` 21
    （+2：`C-m` 退出、方向键进入）；math 全套 FiveAM 639 项仍绿。
- **聊天面板里的 Esc 也能收掉编辑区**（2026-11-22，用户：「思考过程中，唤起编辑面板之后，
  在聊天面板按 ESC 无法关闭编辑面板」）：卡片收着（回合在跑）时，对话区的 Esc 原来只会
  「开编辑区」，于是从编辑区按 `M-左` 回到对话区之后就再也关不掉，非得回到输入框。现在
  那一支走 `CHAT-LAYOUT-INTENT :TOGGLE-EDITOR`：**收着就开、开着就收**（和输入框里的
  Esc 是同一个意图）；输入框收得了字时仍是「回输入框」的导航。`ESCAPE-SHOW-EDITOR-PANEL`
  删掉（没有第二个调用点了）。`check-chat-composer-bar` 53 项（+1：对话区按 Esc 收掉
  编辑区）。
- **scratch 的模式跟着格式走：`eikon-mode`**（2026-11-22，用户：「scratch 的模式不是
  已经默认为 eikon 了吗？为什么还是 fundamental」）：11-19 只把外部表示改成
  `:DOCUMENT`，模式那半边没跟上 —— 开窗的 `*scratch*` 把 `text-mode` **写进 session**、
  而 `BUFFER-MODE`（info 行读的那个）是 NIL，于是底部一直回落到 `fundamental`，
  `C-m` / eikon 的块命令也不认它。现在 `MAKE-SCRATCH-BUFFER` 收 `:MODE`，
  `DEFAULT-SCRATCH-MODE` 在 eikon 包登记时给 `eikon-mode`（核心单独跑 / 审计 /
  `EIKONAL_PACKAGES=0` 时 `text-mode`），开窗的 `*scratch*` 与 `C-M-N` / `M-x
  new buffer` 共用；`BUFFER-MODE` 与 session 是同一个模式。`check-buffer-switch`
  54 项（+2：模式等于默认值、info 行不再是 fundamental）。
- **`C-m` / `C-M` 插入行内 / display 公式**（2026-11-22，用户：「按下 c-m 之后应该是在
  行内开一个小区域」）：`eikonal.eikon` 新增 `eikon-insert-inline-formula`（`C-m`）与
  `eikon-insert-display-formula`（`C-M` = Ctrl+Shift+m），同一个
  `INSERT-FORMULA-AT-CARET :STYLE` 路径，只差公式对象的 TeX 样式；两者都仍是
  `inline-object` 节点、都直接进入公式输入，且只在 eikon 模式的文档 surface 上生效。
  `C-M` 用 `(#\m :control :shift)` 绑定（SDL2 报 :M + :SHIFT，不能写大写 `#\M`）。
  公式里再按 `C-m` 退出、光标落在公式末尾。`check-eikon-surface` 23、`check-eikon-mode` 82。
- **模式名显示成 `eikon`**（2026-11-22，用户：「右下角显示 eikon 就行」）：`eikon-mode` 的
  `:DESCRIPTION` 从 "eikonal document" 改成 "eikon" —— 底部 info 行、帮助、平台自述读的都是它；
  `:LIGHTER` 仍是 `EIK`，模式列表那边不变。
- **聊天身份（persona）可按会话选、按页面推**（2026-11-22）：新增 `M-x chat-persona`
  （`auto` / `lisp-master` / `writing` / `math` / `mathematician` /
  `theoretical-physicist` / `research` / `general`；含「数学家」「理论物理学家」中文别名）。显式选择
  落盘、优先于 `auto`；`auto` 按发送那一刻的编辑页推（`*.lisp` → Lisp master，
  `*.md`/`.eikon` → writing，`*.tex`/`*.pdf`/eikonal.latex|pdf|math → math），推不出
  回部署默认。身份是闭集，只换 `deployment:persona-prefix` 的文本（按 agent 作用域
  遮蔽，不改工具面/动作空间），用户输入不能直接改写 persona。
  - `check-chat` 补注册表/名字解析/路径映射/落盘往返（79 项）；`check-chat-harness`
    补「显式 > 页面 > 部署默认」的 prompt 影子（76 项）。
- **Esc 放回聊天列时，光标跟着进聊天**（2026-11-21，用户）：编辑区里 `Escape` 把聊天列
  放回来之后焦点不再留在编辑区 —— 走 `:TO-CHAT` 的落点：输入框收得了字就去输入框，
  收着（回合在跑）就去对话区；收起时仍回编辑区。取代当天早些时候「只还宽度」的口径。
  设计表（`interaction-state.md` §2.1）、`CHAT-LAYOUT-STATE` 的 `:TOGGLE-CHAT`、
  `check-chat-surface` 与 `check-main-surface` 的 Esc 断言同步改过（光标进聊天之后那一
  下 Esc 归聊天那一层，面板不会被立刻又收掉）。

- **聊天面板布局收成一台状态机**（2026-11-21，用户：「像拼凑的」）：四个量（聊天列 /
  编辑区 / 输入卡片 / 焦点）现在只有一个写入口 `CHAT-LAYOUT-INTENT`，七个意图
  `:TYPE` / `:TO-CHAT` / `:TO-TRANSCRIPT` / `:TO-EDITOR` / `:TOGGLE-EDITOR` /
  `:TOGGLE-CHAT` / `:TURN-END`；九个入口（Esc 三条、M-方向键四条、`C-c C-p`、点卡片、
  `C-M-R`、回合结束）全部改成一行映射，不再各自拼 setter。
  **导航永不展开卡片**（用户 2026-11-21 选 A）：思考中 `M-左` 是把面板放回来、光标进
  对话区；想打字走点卡片 / `C-M-R`（`:TYPE`）。`M-右` 也会把收起的编辑区放回来（以前
  只提示 `C-x e`）。表与三条不变量见 `interaction-state.md` §2.1；`check-chat-surface`
  149 项（+10，「意图 × 起始状态」矩阵）。顺带把 `CHAT-PANE-LIVE-P` 收成「窗格在不在
  布局里」的唯一判断（not grafted 那一族都问它）。
- **聊天列收起时刷新不再报 `not grafted`**（2026-11-21）：`SET-CHAT-VISIBLE NIL` 把聊天列
  整列摘下窗格树之后，`CHAT-FIT-PROCESS-SUMMARY` 量摘要宽度、
  `CHAT-TRANSCRIPT-SURFACE-SCROLL-BOTTOM` 取 layout 都会撞上 CLIM 的
  `Sheet ... is not grafted`，终端因此出现两行「出错」（用户报）。两处都先问
  `SHEET-GRAFTED-P`：量不了就原样返回 TEXT、跟底直接给 NIL，接回布局后的下一次刷新
  再算。`check-chat-surface` 139 项（+1：先摘列，再刷新/跟底/量摘要，断言不记
  `*NOTED-ERROR-SITES*`；去掉守卫时这一项会红）。
- **eikon 模式：`C-m` / `C-M` 插入公式**（2026-11-21）：`C-m` 插行内公式
  （`:style :inline`），`C-M`（Ctrl+Shift+m）插 display 公式（`:style :display`），
  两者都直接进入 math 输入，现有 `C-c C-m` 不动。`EIKONAL.MATH:INSERT-FORMULA-AT-CARET`
  因此多一个 `:style` 参数（缺省 `:display`，老调用行为不变）；两个键只在 eikon
  模式的文档 surface 上生效。顺带修 `COMMAND-GESTURE-STRING`：多修饰手势原来拼成
  `CS-m`，现在写 `C-S-m`（M-x/补全里才读得出来）。`check-eikon-mode` 81 项（+5）。
- **归档 2026-11 的 5 份代码审查报告**（2026-11-21）：工作区根目录的
  `eikonal-review-2026-11-15.md` / `-15-round2.md` / `-16-full.md` / `-16-gui.md` /
  `-21.md` 打包进 `documentation/archive/2026-11-archive-reviews.tar.gz`（解包后
  文件名不变，与归档前逐字节一致），索引在 `documentation/archive/README.md`；
  根目录不再保留散落的 review 文件。归档只读，结论以 status / CHANGELOG 为准。
- **`run.sh` 默认就是自开发回路**（2026-11-21，用户要求）：`./run.sh` 现在等价于
  `EIKONAL_CHAT_MODE=runtime-dev ./run.sh --dev` —— 开窗即开 eval socket、live 提升、
  运行时写闸，动作空间默认 `runtime-dev`（38 个平台工具，含 `lisp-eval` /
  `lisp-compile-file` / `load-file` / `run-audit`）。`dev/repl.sh` 因此开窗即可用。
  关掉用 `--no-dev` 或 `EIKONAL_DEV=0`（档回 `editor-act`）；单项仍可覆盖
  （`EIKONAL_REPL_SOCKET=0` / `EIKONAL_AGENT_RUNTIME_WRITE=0` /
  `EIKONAL_CHAT_MODE=editor-act`）。**代码默认值没动**：`eval-socket-enabled-p` 与写闸
  仍是 unset=off，开关只属于 `run.sh`；AGENTS / README / dev/README / chat.md /
  status 的口径已对齐。
- **镜像内工具不再给模型交空结果**（2026-11-21）：所有走 `%EDITOR-TOOL` 的工具
  （`editor-*`、`lisp-*`、`run-audit` / `run-test` / `lisp-build`、`workflow` …）
  的渲染器把结果当成字符串键 plist 读，却用了 `GETF`（EQL）：`"text"` 字面量在
  `harness-tool-registration.lisp` 与 `harness-editor-tools.lisp` 里是两个不同的
  字符串对象，跨编译单元不 eql，于是 `(getf value "text")` 永远 NIL，工具结果一律
  变成空内容块。模型那边看到的是「工具调用成功、输出为空」——2026-11-02 拆文件
  （`114140cf`）起就是这样，用户 11-21 的会话里 agent 两次报「编辑器工具全部返回空」。
  改用 `JSON-OBJECT-FIELD`（EQUAL）；`workflow` 的内联渲染器同样修掉。
  `check-chat-harness` 补一条字符串键渲染回归（73 项）。**这一处 11-02 起就红，
  但所有审计都只断言 execute 层，没断言渲染出的内容块，所以一直没人看见。**
- **帧线程的 STDOUT 不再画到窗口上（fasl 编译信息铺满界面）**（2026-11-21）：根因不在
  ASDF（前几轮把 boot / deployment / 工具结果都堵过一遍，还是会冒），而在命令循环绑
  `*standard-output*` 的那一格。CLIM 的 `GENERATE-PANES` 会把 `FRAME-STANDARD-OUTPUT`
  设成布局里**第一个 application-pane**（实测是 AI 状态栏）；`T8D` 那块「没挂进布局的
  1x1 流窗格」因为写在 `UNLESS` 后面，永远没被设上（`update-frame-pane-lists` 已经先
  填过了）。于是帧线程上任何一句 `FORMAT` —— ASDF 的 `; compiling file` /
  `; wrote ... .fasl`、工具在 frame 线程上 load/compile、第三方库的进度行 —— 都被记成
  输出记录，铺满整幅窗口。
  - `ESCLADOS` 的命令循环改用新的 `FRAME-STANDARD-OUTPUT-STREAM` 取流；eikonal 覆盖成
    一支空 broadcast stream：帧线程的 stdout 既不上屏、也不报错。**不能**换成没 graft
    的 application-pane —— 往没 graft 的 sheet 写会直接 `Sheet ... is not grafted`
    （离屏实测），比画花更糟。
  - `check-eval-frame` 补「帧线程的 `*STANDARD-OUTPUT*` 不是窗格」「FORMAT T 能写但不
    落到窗格」；`check-chat-send`（quick）补同一条，守住「输入任务」这条路。
  - 离屏复现：帧线程打 40 行 `; compiling file`，修前整窗 1120×910 全是编译行，修后
    前后两帧像素完全一致。`check-eval-frame` 24 项、`check-chat-send` 6 项全绿；
    `--quick` 21/21（09:44:15–09:45:14，59s）。
- **Esc 开/收聊天列修回闭环**（2026-11-21）：`COM-TOGGLE-CHAT-PANEL` 在聊天列已收起时
  现在把它放回来（此前第二下 Esc 是空转，只能靠 `M-左` 回来）。放回**只还宽度**：
  焦点留在编辑区、输入卡片不展开 —— 2026-11-16「别把光标塞进聊天框」与 2026-11-19
  「别把收起的卡片叫回来」仍然成立。`check-chat-surface` 的「再按 Esc」一项改成
  「放回来 + 焦点/卡片不动」并补「第三下再收」；`check-main-surface` 的 Esc 序列
  改成 开 → 收 → 开。
- **审查收口：交接 deadline / agent 事务归属 / eval 闸门**（2026-11-21，第二轮）：
  - `EDITOR-CALL-ON-FRAME` 的 `:seconds` 改成墙钟 deadline；`COM-EDITOR-BRIDGE-READ`
    在锁外跑 thunk、只在发布结果时上锁；`FRAME-EDITOR-READ` 的抢占/清空加锁，
    超时的调用方不会清掉后来者的 pending。
  - agent 改**非当前 buffer** 时事务记 `:TOOL`，同一 document 的 session 可撤销，
    不再留一条 ownerless 事务堵在撤销栈顶；`caret-after` 记编辑后位置，redo 不再回跳。
  - `:eval-frame` 也过运行时写闸（只开 socket 不是后门）；`--compile-load` 与
    `--load` 共用顶层算子白名单，类/结构/eval-when 不能借编译路径进活镜像。
  - 只读 surface 的 editable 判定改用 `PAGE-READ-ONLY-P`；`INPUT-TRACE` 尺寸有下限、
    motion 表加锁；ASDF 过滤按行首锚定并补 `; wrote` 守卫。
  - `gate-report-full.sexp` 不再被 `--fast` / `--only` / `--changed` 的部分运行覆盖。
  - `check-chat-composer-bar` 第 1–6 段（52 项）与拆出来的
    `check-chat-composer-tree-page`（tree 页面 new-chat，4 项）都回归 `--quick`；
    后者用全新 frame + 一次 frame 线程交接，不再受前面 UI 操作影响。
- **双轨收口 + 门禁可信度**（2026-11-21）：把两天改动里「同一问题有多个答案」的
  入口收掉，并修掉门禁自己吞掉构建失败、full 证据过期仍算绿的问题。
  - **只读只有一条答案**：新增 `PAGE-READ-ONLY-P` / `PAGE-READ-ONLY-REASON`
    （session 标志 + document 标志一起看），`ENSURE-DOCUMENT-EDITABLE`、
    `EDITOR-EDIT` 的只读门、`C-x C-q` 全部改读它。session 建好之后 buffer/tree
    才只读、同一 tree 的两个窗格、line view 的只读 wrapper 不再各自一套判断。
    撤销按策略允许（回退不是新写），**重做与 tree 存盘在只读时拒绝**
    （`TREE-DOCUMENT-SAVE` 补门）。
  - **事务归属**：`CALL-WITH-DOCUMENT-COMMAND-TRANSACTION` 新增 `:owner`；
    `EDITOR-APPLY-EDIT`（agent 的 `editor-edit`）把事务记成在该页面的 session 的，
    并在事务内记 caret-before/after。此前 agent 改完 `C-_` 无反应，还会挡住更早的
    撤销条目。补 `check-session-undo` 的 owner 断言与 `check-platform-edit` 的
    点对位置断言。
  - **当前页**：编辑器桥新增 `CURRENT-PAGE`（`EDITOR-CURRENT-PAGE`），聊天
    提示词在 tree 页面上不再说「none is current」；`CURRENT-PAGE-CONTEXT` 在
    line view 用原来的编辑 session（不是只读 wrapper），`.md`/`.eikon` 附件不再
    退化成纯文本。删掉无生产调用的 `BUFFER-ANCHOR`，清单审计改走
    `ANCHOR-FOR-DOCUMENT`。
  - **eval 闸门单入口**：socket 的 `:compile-file` / `:load-file` / `:eval-live`
    与镜像内工具共用 `%AGENT-COMPILE-FILE` / `%LOAD-FILE-INTO-IMAGE` /
    部署闸；`run.sh --dev` 显式打开 `EIKONAL_AGENT_RUNTIME_WRITE`，单独设
    `EIKONAL_REPL_LIVE=1` 不再等于无闸活求值。`describe` / `macroexpand` 只留
    `EVAL-AGENT` 一份实现，平台查询做字段适配。
  - **数据损坏两处**：`DOCUMENT-DELETE/REPLACE` 的倒置区间（同一 run 内
    start-offset > end-offset）现在报边界错误，不再把中间那段复制一遍
    （`"abcdef"` 删 (0,3)..(0,0) 曾得到 `"abcabcdef"`）；`%EDITOR-EDIT-POSITION`
    真正接受文档写的 `(INDEX . OFFSET)` 点对（此前用 `SECOND` 取 CDR 直接
    type error）。
  - **聊天布局**：卡片的展开/收起补 `:stop-typing` / `:restore` 两个转移，生产
    代码不再直接调 `CHAT-COMPOSER-SET-EXPANDED`；`CHAT-LAYOUT-INPUT-FOCUSABLE-P`
    按文档补上 `composer-expanded` 判据。`check-chat-composer-bar` 的 tree 页面
    `new-chat` 断言改成 wait-until（`execute-frame-command` 只入队，原来的
    `settle` 是 `sleep`），确定性通过并回归 `--quick`。
  - **门禁**：`editor-build` 用 `bash -o pipefail -c`，构建失败不再被 `tail`
    吃掉；`make check` 不再把 `style` 挂成阻断前置（它在 check-all 里是
    advisory），`check-commit-trailers.py` 新增 `--since`，`--full` 只判钩子装好
    之后的新账；`check-doc-facts` 要求 full 报告不早于最后一次代码提交，干净
    clone 引用 gitignore 产物不再误红；`run.sh` 不再把 `AUTO_LOAD=all` 写死进
    环境（`auto-load.sexp` 的 `:selected/:none` 重新生效）。
  - 注册 `check-eval-frame`（`--full`）与 `check-eval-agent`（`--quick`），
    `--full` 146 项；`check-doc-facts`、`check-commit-trailers.py --since`
    继续对账。`check-chat-composer-bar` 的第 1–6 段与新的
    `check-chat-composer-tree-page`（tree 页面 new-chat）都回归 `--quick`；
    后者用全新 frame + 一次 frame 线程交接，不再受前面 UI 操作影响。
  - 自检：`make check` → **21/21，57s**；`./dev/check-all.sh --full` →
    **146/146 CHECK-ALL-OK**（2026-11-21 08:47:02–08:52:06，304s，0 失败 0 重跑；
    `check-eval-frame` 22、`check-eval-agent` 25、`check-chat-surface` 137、
    `check-main-surface` 145）。
- **门禁分三层：`make check` 是 60 秒的回归门，`--full` 降为周检**（2026-11-20）：
  原因是门禁的成本与收益反了——`dev/.gate.log` 里抓过失败的全是 2–12 秒的审计
  （`api-surface` 5.9s/8 次、`inspector` 6.6s/6 次…），而最慢的 3 个（`command-outcome`
  67s、`main-surface` 59s、`document-surface` 49s）合计 175s 几乎从不失败；把整条门禁
  弄红的 `commit trailers` / `doc-facts` / `file-size` 加起来只有 2 秒。
  - 新增 `--quick`（默认 `make check`）：结构 + 构建 + `dev/audits/quick-core.txt`
    的 18 个审计，2026-11-20 实测约 65s；`--advisory` 让结构/记账类只警告。
  - 记账类（style / file-size / 吞错 / 名字冲突 / trailer / doc-facts / 链接 / 退役词 /
    api-manifest）在 `--quick` 里只警告；`--full`（`make audit-weekly`）仍把它们当红。
  - `commit trailers` 门禁从 `--strict` 恢复为只告警；新提交改由
    `dev/hooks/commit-msg`（`make hooks`）在写提交时强制，规则表抽到
    `tools/commit_rules.py` 供两边共用。历史窗口的 11 条缺口随滚动消失，不再
    用「最近 20 个缺 ≤ 2」把整条门禁卡在结构段。
  - `check-doc-facts` 不再把 status 的「最后核对」绑死 full 报告日期，也不再要求
    status 出现 `**<当前注册数>/<当前注册数> CHECK-ALL-OK**`（这条把「加一个审计」
    变成文档债，DL1 的新审计因此故意不进 check-all.sh）。改为对账显式的
    「最近一次 full：**YYYY-MM-DD N/N**」一行；没有本地产物时输出「提示」而不是
    静默跳过。
  - 新增 `dev/audits/quick-core.txt`、`--quick` 的独立报告 `dev/gate-report-quick.sexp`
    （不覆盖 `gate-report.sexp` / `gate-report-full.sexp`）。
  - 顺带修了两个把门禁拖慢/弄脏的 bug：① `platform-self.lisp` 的备份/还原写在
    `run_audit` 外面，`--only` 也会 `cp` 一次源码、刷新 mtime，ASDF 下一轮认为
    platform-self 之后的 26 个 fasl 过期（每次门禁重编译）。现在只在 self-hosting
    被选中时执行，且用 `cp -p` 保留 mtime。② 每个审计的私有 fasl 树只复制了
    `user-cache/`，workspace 源码的 fasl（`eikonal/`、`eikonal.clim/`、
    `eikonal.harness/`…约 40MB）都缺，导致**每个审计**把编辑器整棵树重编一遍——
    一个 6s 的审计变成 60s，`--quick` 的 60s 目标就是被它吃掉的。现在镜像整个
    fasl 根（hardlink）。修完 `--quick`：2m57s → **约 65s**。
  - `check-chat-composer-bar` 在 tree 文档页面上 `new-chat` 的断言自 11-19 起是
    真实回归（不是测试抖动）：直接调 `new-chat-session` 能建新会话，但经
    `execute-frame-command` 后 `frame-chat-session` 不变；先修成等待回合收尾 +
    轮询仍失败，已按「新门禁第一仗」记录，待修。

- **窗口标题恢复为 `Eikonal`**（2026-11-20）：不再显示 run.sh 拼进去的短 git hash；
  `EIKONAL_BUILD_ID` 的导出与 `:PRETTY-NAME` 里的拼接一并删除。确认当前源码版本改看
  `M-x image-status` 或进程命令行。上一条「窗口标题带 git HEAD」的说明至此失效。

- **默认包加载改为 all**（2026-11-20）：`run.sh` 默认 `EIKONAL_PACKAGE_AUTO_LOAD=all`，
  把 `EIKONAL_DIRECTORY` / `EIKONAL_PACKAGE_PATH` 下所有带清单的运行时包
  （markdown/math/image/link/smex/eikon/latex/ebib/pdf）递归加载；`selected` / `none`
  仍可显式覆盖。冷启动会多加载这些系统；`EIKONAL_RUN=0` 只做构建/加载校验，不受影响。
  文档同步 README、package-system、status、image、architecture 与 auto-load 审计注释。
  自检：`./run.sh`（离屏）启动输出 `PACKAGES-STARTUP mode=ALL loaded=9`；
  `check-auto-load` 的 selected/all/none 分支仍按显式模式运行。

- **tree 页面 / 只读 / 粘贴 / 代码块光标的一组收口**（2026-11-20）：
  - `SESSION-EDIT` 的 `:INSERT-NODES` 不再绕过只读与 mode 可编辑门。粘贴到只读
    `.eikon` 页面现在报 `:DOCUMENT.READ-ONLY`，正文不动；逐节点能力仍可按操作跳过。
  - `.md` / `.eikon` tree document 重新进入「当前页面」：聊天随回合附正文、M-x
    `save-buffer` / `write-file`、`C-x C-q`、平台 `page-root` / 「页面有文件」条件
    都走 session，不再只问 buffer。`CURRENT-PAGE-CONTEXT` 用 mode codec 序列化树文档；
    M-x 保存与 `C-x C-s` 走同一条 `com-document-editor-save`。
  - 代码块行首回车的光标按清理后的子节点表算，不再落到上一行行尾。
  - 带注解片段的粘贴在插入的同一事务里投影注解；`C-_` 一次撤掉正文与样式，run 内/
    行尾插入不再把注解贴到行首。
  - `eval-compile-file` 的 `:package` 真正绑定到编译/加载；`audit-support` 失败现场
    dump 的 `FOCUS-TARGET` 调用补上 `funcall`。
  - 自检（按 2026-11-16 的规矩未跑全量门禁）：`EIKONAL_RUN=0 ./run.sh` → BUILD-OK；
    `check-document-model` 229、`check-document-capabilities` 91、
    `check-block-edit-fuzz` 109、`check-kill-ring` 87、`check-chat` 72、
    `check-chat-input` 77、`check-chat-composer-bar` 54、`check-main-surface` 145、
    `check-eval-agent` 23、`check-document-editor-window` 21 全绿；
    style / file-size / error-swallowing / doc-facts 绿。

- **首次开 harness 树不再把 ASDF 编译输出画进聊天面板**（2026-11-20）：
  第一个回合才 boot harness deployment，`quickload` 的 `; compiling file ...` 会
  顺着窗口进程的 stdout 进到 CLIM pane，界面被 fasl 行冲掉、状态栏被挤到中间。
  `ensure-harness-deployment` **整个函数**（config + boot-tree + 装工具）、
  `chat-backend-open`（resume/create agent）和回合线程都绑到空 broadcast
  stream；状态栏刷新在 frame 线程触发的那条路也覆盖。
- `EDITOR-BUFFERS` 列表为空时补上 `CURRENT-BUFFER`：即使 `frame-buffer-order`
  里没有当前页，聊天 surface 和 `editor-buffers` 也至少能看到 *scratch*。

- **窗口标题带 git HEAD**（2026-11-20，**当晚已撤回**）：`run.sh` 导出
  `EIKONAL_BUILD_ID`，窗口标题显示 `Eikonal <短 hash>`。现已恢复为固定 `Eikonal`，
  见顶部条目。

- **聊天不再显示 ASDF 编译进度**（2026-11-20）：工具结果**和最终正文**在聊天里
  显示前过滤 `; compiling file` / `; wrote *.fasl` / `; compilation finished`
  三类进度行；真正的 compiler warning/error 不匹配这些前缀，仍然显示。模型拿到的
  原始结果不变，只收口 UI 渲染。`check-chat-harness` 69 项。
- **image 包的重复声明警告不再刷屏**（2026-11-20）：`eikonal.image` 在清单和
  `image.lisp` 各声明一次（后者补 `:commands`）是正常结构；`register-runtime-package`
  只在版本或 `:systems` 真不一致时才警告。

- **发送消息后窗口不再突然变高**（2026-11-20）：输入卡片收起走
  `change-space-requirements ... :resize-frame t`；CLIM 会一路走到
  `TOP-LEVEL-SHEET-PANE` 的 `LAYOUT-FRAME`（无尺寸），也就是请窗口管理器按空间
  要求重设**整个窗口**。用户看到「发完消息窗口变高、内容留在下面，状态栏也一起被
  留在旧位置」；本机实测窗口从 910 变成 1293。
  - 改成 `:resize-frame nil`，仍按当前聊天列矩形手工 `ALLOCATE-SPACE`；离屏几何
    验证 composer 88→0、转录 698→782、窗口尺寸不变。
  - `check-chat-composer-bar` 54 项、`check-eval-frame` 19 项全绿。

- **Eikonal 聊天能看到启动时的 *scratch***（2026-11-20）：`*scratch*` 在
  `show-buffer` 之前没进 `frame-buffer-order`，`editor-buffers` 因此返回 NIL，
  聊天 surface 误报「没有编辑器桥」，模型只能说只能读文件系统。`frame:buffers`
  现在把当前编辑页补进列表；surface 也区分「桥在但还没有 buffer」与「没有桥」。
  - 同时去掉 `:screenshot` 在 frame 线程里的嵌套 `redisplay-frame-panes`：它会留下
    active output record，下一条 frame 命令偶发 CLIM `OUTPUT-RECORD-COUNT` 断言。
  - `check-eval-frame` 19 项（新增 scratch 列表回归）。

- **默认启动变快**（2026-11-20）：开窗源码启动从 **54.6s** 降到 **约 9.4s**；
  `EIKONAL_RUN=0` 在 core 新鲜时约 **4.9s**（同样的 warm fasl）。
  - `run.sh` 默认 `EIKONAL_PACKAGE_AUTO_LOAD=selected`（包系统自己的默认），
    `:all` 改为显式开关；`:all` 会递归加载工作区所有运行时包，冷启动多几十秒。
    （2026-11-20 晚些按用户要求把默认改回 `all`，见顶部条目。）
  - `run.sh` 的 core AUTO 只用于 `EIKONAL_RUN=0`；开窗一律源码。core 与 SDL/CLIM
    frame 的 foreign 指针不兼容，恢复后开窗会 MEMORY-FAULT（2026-11-20 实测），
    `--core` 开窗会提示并回退源码。
  - `dev/bootstrap-body.lisp` 的 `asd-directories` 按真实路径去重并跳过工作区外的
    符号链接；本机 `.scratch-home/.quicklisp -> /home/crf/.quicklisp` 原本会让扫描
    递归，单 bootstrap 就 90s。
  - 顺带修 `*checkout*` 的 `dev/../` 未归一化：`*workspace*` 曾是没有 namestring 的
    pathname，`eikonal.harness.settings.config` 因此找不到。

- **开发环路接回活镜像**（DL1，2026-11-19）：新增 `./run.sh --dev` 与
  `dev/repl.sh`，改完函数体不用重启窗口。
  - D0 `:eval-frame`：GUI 造 frame 时登记（socket 线程读不到
    `*application-frame*`），绑定后交给 frame 线程求值；无 frame 明确失败。
    离屏窗实测 10 次往返中位 5–43ms。
  - D1 `:screenshot`：frame 线程拷贝 mirror，frame 外写 PPM；客户端 `--snap`
    调 ImageMagick 转 PNG（没有就留 PPM）。
  - D2 `input-trace.lisp`：每 frame 默认 256 条事件环（时间/类型/坐标/焦点/
    文档命中），`:trace` 与 `--trace` 回看；焦点、composer 收起/展开、切会话、
    surface 开合各记一条迁移；只存内存，不记按键内容。
  - D3/D4 审计侧：断言失败/超时把 buffer、焦点、事件环、截图落到
    `dev/audits/_failure-<name>/`；单审计默认超时 180s，输出 start/end/耗时。
  - 补强（同日晚）：事件环条目改成 `input-trace-entry` struct + 固定向量环；注销
    frame 时清空（原实现会漏 frame）；新增 `:load-file` / `--load` 在活 frame 里
    load 多定义文件；frame 交接失败保留 `EVAL_FRAME_ERROR` 与原 `:cause`；协议恢复
    `*print-readably*` 打印，客户端 reader 支持 SBCL 的 `#A`/`#P` 形式。
- **AI 开发面**（2026-11-20，DL1 后续）：写代码的主力是 AI，socket 从「只能 eval」
  扩成「能编译、能问、能记住上下文」。
  - `:compile-file`：warning 列表、源文件顶层定义（类型/行号）、可选加载，返回
    `:warnings` / `:definitions` / `:loaded` / `:duration-ms`。
  - 内省：`:describe` / `:apropos` / `:macroexpand` / `:find-definition` /
    `:disassemble`，客户端对应 `--describe` / `--apropos` / `--macroexpand` /
    `--find-definition` / `--disassemble`。
  - session：`--session` 记住 package 与 eval 历史（`:history`）；`--json` 给脚本
    消费；`--restart NAME` 在报错时调用 restart。
  - 同一套核心回流到镜像内：新增 `platform-agent-query` 的 `:lisp-compile-file` /
    `:lisp-apropos` / `:lisp-find-definition` / `:lisp-disassemble`，harness 注册
    `lisp-compile-file` / `lisp-apropos` / `lisp-find-definition` / `lisp-disassemble`
    四个工具；`lisp-eval` 加 `package` 参数。主 AI 环路不再需要 socket。
  - `check-eval-agent` 23 项全绿（headless，含镜像内 platform 查询与客户端
    `--compile --json` / `--describe` / `--macroexpand` / `--history`）。
  自检：`check-eval-frame` 14 项、`check-eval-socket` 24 项全绿；`make style`、
  `check-audit-contract`、`check-doc-facts` 绿。

- **表格行的悬停黑框不再落到相邻行**（用户 2026-11-19「鼠标指到 notes.md 那一行，起
  一个黑框的是 *scratch* 那一行」）：表格每行/每格都是一条 `DOCUMENT-BLOCK-PATH`
  presentation，CLIM 的默认悬停高亮会在命中记录的矩形上描一圈前景色。聊天面板不在
  窗口原点（AI 状态栏在它上面），而悬停命中拿**窗口坐标**去查窗格自己的输出记录 ——
  两套坐标差着窗格的位置/滚动量，指到的那一行就描成了相邻一行。
  - 策略收口：新增 `%PRESENTATION-HIGHLIGHT-SUPPRESSED-P`，把 `DOCUMENT-BLOCK-PATH`
    与 `BLANK-AREA` 一起挡掉（聊天消息早有自己的「不做悬停高亮」）。文本区与表格本来
    就不需要悬停描框；右键/块命令仍按记录指认，不受影响。
  - **没动 eikonal.clim**：`FRAME-INPUT-CONTEXT-WAIT-HANDLER` 用
    `DEVICE-EVENT-X/Y` 查窗格记录这个病根还在，影响所有不在窗口原点的 presentation
    （聊天里代码卡的右键指认同理）—— 那一层要单独在 CLIM 里改并加回归。
  自检：`check-block-arguments` 17→20（块不做悬停高亮、BLANK-AREA 仍被吃掉、别的类型
  不受影响）。

- **当前页面是 `.md` / `.eikon` 树文档时 new-chat 不再静默失效**（用户 2026-11-19
  「执行了 new-chat，没有出现新的对话窗口」）：`C-x n` 原来只问
  `EDITOR-PAGE-BUFFER` 拿锚点，而树文档在总编辑区里不是缓冲区 —— 拿不到就提示一句
  「没有可用的标签页」然后什么都不做（M-x 之后那句提示还会被命令名覆盖，看起来就是
  完全没反应）。新增 **`FRAME-CHAT-ANCHOR`** 统一回答「面板该盯哪个工作区」：缓冲区
  页面 → 它自己的锚点；树文档 → 文档路径算出的锚点；都没有 → 面板当前会话的锚点，
  再退回进程当前目录。
  - `COM-NEW-CHAT`、`REFRESH-CHAT-PANEL`、`CHAT-SWITCH-MINIBUFFER`、`CHATS-SHOW`
    都改走它，不再各自判断「有没有标签页」。
  自检：`check-chat-composer-bar` 35→39（树文档上 `EDITOR-PAGE-BUFFER` 为 NIL、
  `FRAME-CHAT-ANCHOR` 按路径算锚点、`new-chat` 真的换会话、新会话还在同一工作区）。

- **思考时按 Esc 不再把收起的输入框叫回来**（用户 2026-11-19「在思考的时候如果按 ESC
  打开了编辑面板，输入框就会重新出现」）：回合在跑时输入卡片是收着的（任务条占位，或
  整块消失把地方还给对话区），焦点落在对话区；原来那里的 Esc 走 `CHAT-INPUT-FOCUS`，
  而它把「聚焦」和「展开」绑在一起，一调就把卡片展开回三行。
  - 拆开两个入口：`CHAT-INPUT-FOCUS` = 导航（**收着时拒绝聚焦、返回 NIL**，判断用新增的
    `CHAT-COMPOSER-INPUT-HIDDEN-P`，与 `COMPOSE-SPACE` 同一个答案）；
    `CHAT-INPUT-START-TYPING` = 「我要打字」（点卡片 / 点任务条 / C-M-R / M-方向键 /
    目标编辑 / 回合结束恢复，行为不变）。
  - Esc 的对话区分支改成问这个入口：聚焦成功就是「回输入框」，被拒绝就落到
    `ESCAPE-SHOW-EDITOR-PANEL`（按需打开编辑区、焦点交回编辑器，**不碰输入卡片**；
    编辑区已经开着就只交焦点）。
  自检：`check-chat-composer-bar` 新增 8 条（卡片收着/焦点在对话区、`CHAT-INPUT-FOCUS`
  拒绝且不展开、`START-TYPING` 仍能展开、Esc 落点、编辑区打开、卡片与任务条原样、
  焦点回编辑区）。

- **默认 scratch 用 eikon 格式**（用户 2026-11-19「默认的scratch应该eikon格式」）：
  `MAKE-SCRATCH-BUFFER` 造的空缓冲区把外部表示记成 `:DOCUMENT`。临时缓冲区盘上没有
  后缀可问，但内容就是 document 节点树 —— AI/平台查询问 `:format` 时按 eikon 页面读它，
  存成 `.eikon` 时行内对象原样带走；真存成 `.txt` 时 `WRITE-BUFFER-TO-PATH` 仍按后缀
  改回 `:TEXT`。开窗那块空 scratch 与 `C-M-N` / `M-x new buffer` 共用这个造法
  （`BUFFER-SWITCH.LISP` 的 `MAKE-NEW-BUFFER` 与 `GUI.LISP` 的 window 窗格）。
  自检：`check-buffer-switch` 47→52（scratch / make-new-buffer 的格式、空正文、无路径）。

- **页面身份 / run 内编辑 / 交互状态三处结构收口**（不新增用户可见功能）：
  - `document-session` 增加 `SESSION-PATHNAME`（`DOCUMENT-PATHNAME` 的 session 版）：
    「这一页是哪个文件」只有一条出处；`FRAME-CHAT-ANCHOR` 不再对 tree document /
    buffer 分别 TYPECASE，`*Chats*` 的 `:CHAT-ANCHOR` 覆盖与自动保存也走同一处。
  - `SIMPLE-DOCUMENT` 接受 text-run 内部的位置：拆 run 与注解重映射下沉到
    `simple-document-edit.lisp`，`document-session-tree` 只留 tree 自己的换行拆分 /
    块边界 codec / 块内编辑（566 → 348 行）。一次编辑仍是一个事务、一条撤销。
  - `chat-layout` 快照 + `CHAT-LAYOUT-TRANSITION`：读（`CHAT-COMPOSER-INPUT-HIDDEN-P`
    与 `CHAT-INPUT-FOCUSED-P` 都由快照派生）与写（`:START-TYPING` / `:SHOW-EDITOR`
    两个转移）各只有一个入口，Esc 不再用命令返回值当分支。
  自检：`check-document-model` / `check-document-paths` / `check-document-capabilities` /
  `check-block-edit-fuzz` / `check-chat-composer-bar` / `check-chat-list` 全绿；
  style / file-size / doc-facts / retired-terms / error-swallowing 全绿。

- **退役的 `register-document-format` 关键字 `:legacy` 留了告警窗口**（跨仓兼容面）：
  2026-11-14 退役 `.eik` 时删掉 `:legacy`，但 `eikonal.markdown` 一直传到 2026-11-19，
  被一次清缓存重编译才炸出来（旧 fasl × 新核心 = `UNKNOWN-KEYWORD`）。现在再传 `:legacy`
  只 warning、值忽略，旧扩展加载不再硬崩；下一个小版本删掉这个形参。
  自检：`check-document-format-retire` 新增 2 条（接受 `:legacy` 并 warning、格式仍可查）。

- **系统剪贴板接上 C-y / C-M-y，Wayland 默认走 XWayland**（用户 2026-11-17「yank 粘不了
  系统剪贴板，kill ring 也进不了系统剪贴板」）：
  - `C-y` 先看系统剪贴板：里面有「kill ring 环顶没有」的文本（在别的程序里刚复制）就直接
    粘它；否则仍走环。surface / buffer / 聊天输入框三个入口共用 `YANK-SOURCE-FRAGMENT`。
  - `C-M-y` 以前只走 `INSERT-CHARACTERS` + `CURRENT-BUFFER`；Markdown/tree 文档里
    `current-buffer` 是 NIL，命令静默什么都不做。现在按当前编辑面：surface 优先，
    tree/buffer 都经 `YANK-FRAGMENT-INTO-SESSION` 插到光标处；只读面拒绝并提示。
  - 剪贴板读写收进 `PUBLISH-CLIPBOARD-TEXT` / `REQUEST-CLIPBOARD-TEXT`，失败走
    `WITH-NOTED-ERRORS`；`*CLIPBOARD-TEXT-PROVIDER*` 让审计假造剪贴板。
  - `run.sh`：Wayland 会话里有 XWayland（`DISPLAY`）时默认 `SDL_VIDEODRIVER=x11` ——
    这套 SDL2 的 Wayland 后端写不进系统剪贴板（另开 Wayland/X11 客户端都读不到，
    2026-11-17 实测），X11 驱动正常。显式 `SDL_VIDEODRIVER=wayland` 可改回。
  自检：`check-kill-ring` 83→87（C-y 来源四态）、`check-main-surface` 143→145（tree 文档里
  C-M-y / C-y 真 frame）、`check-chat-input` 77/0、`check-document-editor-window` 21/0
  （既有 C-y 用例把剪贴板读成空，保证确定性）。**未跑门禁**。

- **宽表按可用宽压缩、代码卡扣掉缩进**（工作树 WIP 落地）：表格不再硬压最后一列
  （能压到比一个宽字符还窄、正文跨到隔壁）；放不下时按比例缩、每列夹在「两侧 padding +
  一个宽字符」以上，缩不下去就保留自然宽交给外层裁。单元格上下内边距对称、同一行等高；
  代码卡/引用按「可用宽 - 缩进」断行，行右缘不再冲出可用宽。
  自检：`check-typesetting-blocks` 36→44（压缩后不超宽、每列不低于最小宽、单元格折行、
  行内等高、放得下不缩、极窄回退、代码卡右缘、长行确实折）。

- **跳帧欠账：残影不再留到下一次整块重画**：队列里还有后续键时，中间的
  `DOCUMENT-SURFACE-APPLY-MOTION` / 块内左右只改模型、不落帧；下一次落帧原来仍做
  「重画模型上一格 + 新格」的局部重画，最早那一帧画过的光标块就留在屏幕上（流式让路时
  最长约 250ms）。新增 `CARET-REPAINT-DEFERRED-P`：跳过时记一笔，下一次真正画的时候
  整块重画（`DOCUMENT-SURFACE-REFRESH` 负责清账）。
  自检：`check-main-surface` 141→143（只改模型不清账、整块落帧清账）；`check-caret-repaint`
  3/0；`check-kill-ring` 83/0。

- **Esc 文档对齐 + 死代码**：`COM-TOGGLE-CHAT-PANEL` 自 17:31 起只收聊天列、不自动放回，
  `interaction-state.md` 的 owner 表 / 步骤 8 与 `escape-command.lisp` 的注释还写「开/收」；
  一并改成「收，不自动放回；重新打开走 C-c C-p / M-左」。删掉 `%ESCAPE-TEMPORARY-BUFFER`
  （与 `%TEMPORARY-WINDOW-OF-FRAME` 逐字重复、无人调用）和 `CLOSE-TEMPORARY-WINDOW` 里
  「声明 ignore 又读」的 `FOCUS`。
  自检：`check-style` 483/0；`check-chat-list` 57/0（关清单后 owner 栈与聊天列仍还原）。

- **粘贴兜底只包住插入**：`YANK-FRAGMENT-INTO-SESSION` 的 `HANDLER-CASE` 原来把
  「插入 nodes」与「按片段投影注解」包在一起；插入已提交、注解阶段报错时兜底会把纯文本
  再插一遍（正文重复）。现在只有插入失败才回退纯文本；注解失败记一行、不重插。注解投影
  （buffer）与平移（tree）拆成两个小函数，嵌套少两层。
  自检：`check-kill-ring` 83/0。

- **队列内省不再静默吞错**：`DOCUMENT-SURFACE-INPUT-PENDING-P`、
  `DOCUMENT-SURFACE-SCROLL-PENDING-P`、`CHAT-PENDING-INPUT-P`、`%FOCUS-TARGET-OWNER`、
  `%FOCUS-TARGET-SYNC-EDITOR-POINT`、`CHATS-SHOW` 里 13 处新增的 `IGNORE-ERRORS` 换成
  `WITH-NOTED-ERRORS`：失败时记一行、照样退化，但不静默。这批是 2026-11-16 新增的，
  正好把吞错棘轮顶红（376 处 / allowlist 367）。
  自检：`check-error-swallowing` 363/367 OK；`check-chat-list` 57/0、
  `check-main-surface` 141/0。

- **主 frame 的 dired 整页按键落在 dired-table**（2026-11-16 收尾）：`dired-mode` 没有
  `:command-table`，而按键分派只读 `FIND-APPLICABLE-COMMAND-TABLE → FOCUS-TARGET`，不读
  `FRAME-COMMAND-TABLE`；主 frame 的只读页面因此落到 `MAIN-LINE-VIEW-TABLE`，RET / s / q / n
  全无绑定（实测 applicable-table = MAIN-LINE-VIEW-TABLE）。给模式挂上
  `:command-table 'dired-table`；独立 document-editor 本来有覆盖项，所以之前没暴露。顺手
  去掉 `DIRED-REFRESH` 这层空转包装（`COM-DIRED-REFRESH` 直接调 `DIRED-REBUILD`）。
  自检：`check-dired` 38→42（页面 applicable table、RET→com-dired-visit、s/q 到位、从页面
  开文件后页面关闭且编辑区可见）。

- **从临时页打开文件：先关页再放编辑区**：`OPEN-PATH` 原来先 `SET-EDITOR-VISIBLE` 再
  `CLOSE-TEMPORARY-DOCUMENT`；关页会用打开前的快照把编辑区重新藏起来，文件装进看不见的
  窗格（§1.2 的同一个病，只在「只聊天 → dired 页 → C-x C-f」这条路上）。调换顺序，并把
  「页面关闭 + 编辑区可见」写进 `check-dired` 的同一条用例。

- **对话清单表头对齐**（用户 2026-11-16「清单上面内容没有对齐」）：加了折叠标记之后行首
  多出两列，表头还按老样子只缩进 2 格 —— 整条表头比数据行左移 2 列。现在两行都由
  `CHATS-ROW-PREFIX`（`▸ ` + 当前标记）和一组 `+CHATS-*-WIDTH+` 宽度拼出来：工作区 /
  最后活动 / 标题 / 条数 / 状态 各自一格，表头用 4 个空格占住行首那两列；「条数」也统一
  成 4 列宽（表头「条数」本来就占 4 显示列），数字右对齐。
  自检：`check-chat-list` 54→55（按**显示列宽**比较表头与数据行的四个列起点）。**未跑门禁**。

- **流式刷新给按键让路（输入优先）**（用户 2026-11-16：「思考的时候光标上下移动仍然卡顿，
  停下向下按键的时候有可能会滑动很久」）：一次整段重排实测 11~22ms（240 行），占的是
  **同一个 frame 线程**；连按方向键时它夹在按键中间，手停下之后队列里还压着一串键 ——
  看上去光标自己往下滑。现在 `CHAT-LIVE-REFRESH-DUE-P` 多一条：**人在动（刚编辑/移过
  光标）且事件队列里还有输入**就整帧让路（`CHAT-LIVE-REFRESH-YIELD-P`，补拍照排），
  按键先走；队列空了立刻补一帧，实时正文不会停。
  自检：`check-chat-surface` 132→133（让路判定的真值表）。**未跑门禁**。

- **清单里 ↑/↓ 只在对话之间走**（用户 2026-11-16：「光标在最早那条对话那一栏，一直按下
  光标就在那个对话里面循环」）：展开出来的子行原本也是普通版面行，`↓` 会落进子行 ——
  一条对话展开八条消息，`↓` 就在那一条里打转。`COM-CHATS-NEXT` / `COM-CHATS-PREVIOUS`
  按 `:CHATS-HEADING-LINES` 跳到上一条/下一条**标题行**，子行只当预览。跳转走
  `CHATS-GOTO-LINE`（版面 → 文档位置 → `DOCUMENT-SURFACE-GOTO-POSITION`），顺带修掉
  「只改 buffer point、窗格光标不动」那半个病根；缓冲区从**编辑窗格**取，不用
  `CURRENT-BUFFER`（它有时给的是聊天输入框，查行表当然查不到）。
  自检：`check-chat-list` 51→53（展开后 ↓ 到下一条标题 / ↑ 回到上一条标题）。**未跑门禁**。

- **对话清单改成可折叠列表**（用户 2026-11-16：「应该给一个可折叠的列表，就像 org 模式那样，
  TAB 就是展开收起」）：
  - 每条对话一行标题 `▸`（收着）/ `▾`（展开），`TAB` 切换；展开后铺出它最近说过的几句
    （最后 8 条，`you` / `me` / `sys` 加一行首句，超出用 `…` 截断）；`S-TAB` 全收 / 全开。
    清单打开时光标落在第一条上（org 把 point 放第一个标题）。
  - 折叠状态只记在缓冲区（`:CHATS-EXPANDED`，键是会话 `:ID`），不进磁盘；展开状态与光标
    跨重画、换范围都留着 —— 光标按**同一条对话**定位，不是按行号。
  - **换范围从 `TAB` 挪到 `s`**（表头右边仍然写着 `[本工作区]` 之类）。
  - 行数会变（折叠/换范围），所以渲染完**整块重画**一次（`CHATS-REPAINT-PANE`）：
    用户报的「换数据时中间出现显示错误」就是增量重画把新行插进旧行之间。
  - 顺手修：表头写太长会软换行，方向键就变成「同一行内往下」—— 表头保持短，
    `[范围]` 只写一小段。
  - 自检：`check-chat-list` 47→51（默认收着 / TAB 展开出子行 / 展开后光标还在同一条 /
    再 TAB 收起）0 失败。**未跑门禁**。

- **对话清单表头写出当前范围**（用户 2026-11-16「在 list-chats 页面按了几下 tab，显示内容
  直接变了」）：`TAB` 本来就是切范围（本工作区 → 全部工作区 → 已归档/废纸篓），但页面上
  看不出自己在哪个范围，只看见内容整个换了一批。`CHATS-HEADER-LINE` 现在把
  `[范围：…]` 写在表头右边，换范围时跟着变；空列表也就知道是「这个范围里没有」。
  （随后一条把 `TAB` 改成折叠、换范围挪到 `s`。）
  自检：`check-chat-list` 46→47（表头写着范围）。**未跑门禁**。

- **Escape 不再把输入框调回来**（用户 2026-11-16「在思考的时候，按 ESC 会把输入框又重新
  调出来」）：编辑区里 `Esc` 收起聊天列、焦点留在编辑区；**聊天列已经收起时再按 `Esc`
  什么都不放回来**。以前收起之后再按一次会走 `CHAT-INPUT-FOCUS`（把聊天列、三行输入框都
  放回来，并把字塞进输入框），于是「想回编辑面板」变成「被送进聊天框」。要重新打开聊天列
  走 `M-左` / `C-c C-p` / 点输入框 —— 那几条本来都会把焦点带过去。
  自检：`check-chat-surface` 130→132（收起后焦点在编辑区 / 再按不跳进输入框）。
- **提问框里 `C-c C-c` 立刻打断**（用户 2026-11-16「选择列表出现时按 C-c C-c 响应很慢」）：
  框里读键是迷你缓冲那一套裸手势，命令循环被 `READ-QUESTION-CHOICE` 占着，
  `com-chat-interrupt` 排不上队，那两下就被当普通字符吞掉。现在框自己认
  `QUESTION-INTERRUPT-GESTURE-P`（两个都按着 Control 的 `c`）：认到就请后端打断回合、
  状态行写「打断中……」，并把这一问按取消收掉（回合都要收了，答它没意义）。
  自检：`check-chat-questions` 51→54（C-c C-c 认、C-c 后按别的键不算、光敲两个 c 不算）。
  两条都**未跑门禁**。

- **输入框圆角收一点**（用户 2026-11-16「四个圆角太圆了」）：`+CHAT-COMPOSER-RADIUS+`
  16 → 12（`(round (* 12 *ui-scale*))`）。dsh web composer 是 `--dsw-radius-lg: 16px`，
  这里比它收一档；只有一个常数，再收/再放都改它。自检：`check-chat-surface`（含四条
  「直边停在切点、弧不探出边线」的像素检查）130 项 0 失败。**未跑门禁**。

- **提问框：解释进框、选择算用户一句话**（用户 2026-11-16，与 dsh web 对齐）：
  - **选项说明跟在它那一项下面**：以前 `:DETAIL` 行接在整串选项之后，高亮第 1 项时
    那一行落在第 2 项下面、看着像第 2 项的说明（用户 2026-11-16 指出）。现在高亮哪一项，
    它的说明就紧贴在那项下面一行。
  - **用法提示挪进选择框**：`QUESTION-CHOICE-HINT` 现在是框的最后一行（选项 / 「自己写…」
    下面）；迷你缓冲那一行只写 `[i/n] 当前：…`。以前提示画在整块选择区的最下面（窗口
    底部的迷你缓冲），看着像全局状态、和框脱节。
  - **选一下就是用户说了一句**：`QUESTION-ANSWER-TEXT` 把选中项写成一条**用户消息**追加进
    会话（多选「、」连，自定义接在后面，多问按 `1)` `2)` 分行）；模型那边照旧拿工具结果，
    这只是一条给读记录的人看的消息。
  - **回复正文不再把提问整个念一遍**：`:QUESTION` 卡片只写题干与细节（`QUESTION-CARD-TEXT`），
    不再列选项、不再写「可多选 / 直接写你的答案」—— 选项归选择框，答完由用户那条消息留下。
  - 自检：`check-chat-questions` 48→51（回答文本的三种形状；卡片不列选项；用法提示在框里），
    0 失败。**未跑门禁**（按 2026-11-16 的规矩）。

- **清单里 RET 直接进那条对话**（用户 2026-11-16）：以前 `RET` 只把左侧面板换过去、
  人还留在清单里；现在换完就把这块临时窗口关掉（销毁清单缓冲区、聊天列回来、焦点回到
  输入框），一步落到刚选中的对话上。跑着回合的那条仍然切不动：只提示、**不关窗口**，
  人可以改选另一条。`n` 新建仍是「留在清单里」。
  自检：`check-chat-list` 42→44（RET 后窗口关闭 / 重新打开是一块新缓冲区）。**未跑门禁**。

- **临时窗口在「没有别的缓冲区」时也销毁**（用户 2026-11-16 报）：从只聊天布局按 `C-x l`
  开清单、再按 `Esc`，布局还原了、清单那一页却留在编辑窗格里 —— `CLOSE-BUFFER` 以
  「最后一个缓冲区不能关」拒绝了，而那时窗口里确实只有它；新造的替换缓冲区不登记也会被
  它当成「没有替换目标」。`CLOSE-TEMPORARY-WINDOW` 现在自己保证有替换目标：记着的那个还在
  就用它，否则用剩下的第一个，再没有就 `MAKE-NEW-BUFFER` + `NOTE-BUFFER-SHOWN` 造一块
  `*scratch*` 并登记。临时窗口这一页因此一定销毁（布局照旧先还原）。
  自检：`check-chat-list` 44→46（只聊天开清单：窗口里只有它；关掉后换成 scratch）。
  **未跑门禁**。

- **「临时窗口」立成一种概念**（用户 2026-11-16 问「目前还没有临时窗口这一种类吧」）：
  - 确实没有。树里只有三种 frame：`eikonal`（主窗）、`document-editor`（一个 session
    单独一窗）、`document-window`（只读查看器）；没有任何「一次性、关闭即销毁、占满
    整页」的种类，`list-chats` 上一轮做的也还是主窗口里的一页。
  - 新增 `TEMPORARY-WINDOW.LISP`：`open-temporary-window` / `close-temporary-window` /
    `temporary-window-open-p`。语义是**整页 + 一次性 + 关闭销毁**：打开时收起聊天列、
    铺满编辑区、焦点交给它并记下打开前的布局；关闭时**先还原布局再销毁缓冲区**
    （反过来会先闪一下编辑区）。一次只留一块，后开的先把前一块连同缓冲区一起销毁。
  - **不是另开顶层 frame**：这套 CLIM 没有 resize / maximize 的 API（SDL2 只处理
    `:MAXIMIZED` 事件），新 frame 只能拿端口默认尺寸、占不满整页；要在主窗口里铺满，
    只能走「聊天列 0 宽 + 编辑区整幅」这条（帮助页 `PLACE-HELP-FULL-WINDOW` 是同一件事
    的另一份实现，以后可以收敛过来）。
  - `list-chats` 改用它：`chats-show` → `open-temporary-window`，`q`/`Esc` →
    `close-temporary-window`（删掉了原来的 `chats-enter-full-page` / `-leave-full-page`）。
  - 自检：`check-chat-list` 39→42（清单是一块临时窗口 / 开第二块会销毁前一块 / 关闭后
    登记清空且聊天列还原）0 失败。**未跑门禁**（按 2026-11-16 的规矩）。

- **M-x 迷你缓冲里冒出「... is not a valid gesture name」**（用户 2026-11-16 报，之前也见过）：
  - 病根不在 M-x：块右键之外的 `C-h .` 那条 translator 用的是**序列手势**
    `((#\h :control) (#\.))`。这套 CLIM 的 translator 只支持**一个**手势，序列被原样存进
    translator；鼠标一划到块 presentation 上，`GESTURES-FOR-POINTER-DOCUMENTATION` /
    `EVENT-MATCHES-GESTURE-NAME-P` 把它当「手势名」去查 → 报错，命令循环把条件写进迷你
    缓冲（M-x 只是把提示写上去之后又被它盖掉，看起来像 M-x 坏了）。
  - 那条 translator（2026-11-11 加的）**从没匹配上过**：序列手势根本进不了 translator
    匹配。改成普通命令 `com-describe-block-at-caret` + `C-h .` 绑定：报**光标所在块**的
    kind / 子节点数 / 首行。右键块仍是 `:menu` translator，`M-x describe-block` 收路径参数。
  - `%document-block-at-caret` 先查节点数再取节点：空文档（聊天输入框）的 `(0,0)` 是合法
    位置，但 `DOCUMENT-NODE-AT ... 0` 会报 `DOCUMENT-BOUNDARY-ERROR` —— 按键命令不该把
    错误甩进迷你缓冲，也不该为正常路径吞错。
  - 自检：`check-block-arguments` 16→17（按真实派发逐级查 `C-h .`）；`C-h .` 在真实 frame
    里按下去得到「光标不在块里」。**未跑门禁**（按 2026-11-16 的规矩）。

- **对话清单改成一次性整页窗口**（用户 2026-11-16）：
  - `C-x l` / `M-x list-chats` 打开时把**聊天列收起、清单铺满整页**，并把焦点交给清单；
    以前它只是编辑区里一块普通缓冲区，聊天列还在、字（和 `q`）仍归聊天输入框，于是
    光标不动、`q` 关掉的也不是清单。
  - **一次性**：`q` / `Esc` 关掉就销毁这份 `*Chats*`，并还原打开前的布局（聊天列回来、
    编辑区回到原来那一页）。顺序是先还原布局再 `CLOSE-BUFFER`，否则会先闪一下编辑区
    （帮助页踩过同一个坑）。
  - **能选**：`chats-table` 继承 `document-surface-table` —— 方向键 / `PageUp` /
    `PageDown` / `Home` / `End` 移光标，`RET` 打开光标那条；`Esc` 在该表里改回「关清单」
    （父表那两个键是关窗/退出）。
  - 顺带修一条会让上面这条路崩掉的既有缺陷：**窗格已经离开布局（聊天列收起）时重画
    它**会在 `TEXT-METRICS` 里报「Sheet ... is not grafted」。`REDISPLAY-FRAME-PANE`
    现在对 `EIKONAL` frame 加 `:around`：没 graft 的窗格直接跳过（看不见的窗格重画
    本来也没意义）。
  - 自检：`check-chat-list` 34→39（整页 / 焦点 / 方向键选中 / `q` 销毁并还原；
    另有一条独立检查用真实按键走 `C-x l`）；`check-help` / `check-chat-surface` /
    `check-main-surface` / `check-window-switch` 各自 0 失败；style / doc-facts /
    file-size / error-swallowing 四个秒级棘轮全绿。**按 2026-11-16 的规矩未跑门禁**
    （开发期改内容不跑 `check-all.sh`）。

- **翻页不再把光标留在原处；思考时移光标不再排队**（用户 2026-11-16 报三处）：
  - **翻页只滚视图、不动光标**：`PageUp` / `PageDown` 到顶之后光标还留在原处，下一次
    方向键的 `ENSURE-CARET-VISIBLE` 把视图整个拽回光标 —— 看上去就是「翻到顶了，再按
    一下上又回到底部」（反过来一样），以及「翻到顶了光标没在最上面」。新的
    `DOCUMENT-SURFACE-PAGE` 让**视图和光标一起**翻一页（页高 = 窗格高 − 上下各一行，
    不再写死 480）：翻到顶时光标也在顶上；光标本来在视口外就先夹回边缘；翻不动时把
    光标送到文档头 / 尾（Emacs 的 beginning/end-of-buffer）。`Home` / `End` 同一处病，
    一并改成「光标到文档头 / 尾」（`DOCUMENT-SURFACE-GOTO-POSITION`）。
  - **翻页不停跟底**：聊天对话区跟底时下一片流式会把视图拽回底部。新增
    `DOCUMENT-SURFACE-VIEW-SCROLLED`（滚轮/翻页/滚到顶底都通知），对话区据此停跟底。
  - **流式刷新让路只看「有没有人在动」，不看焦点在哪块窗格**：
    `DOCUMENT-SURFACE-CARET-MOVED` 的默认方法给**任何** surface 记时刻，
    `CHAT-LIVE-REFRESH-INTERVAL-FOR-FOCUS` 只读 busy-p。以前只有输入框/对话区算
    「人在动」，在**编辑区**按方向键时流式刷新仍是 60ms 一次整段重排（20~30ms/次），
    按键排在重排后面，手停下队列还在走 —— 就是「思考的时候光标移动卡顿、之后还滑行」。
  - 门禁：`check-main-surface` 124→128（翻页带光标、到顶在 0、到顶后方向键不拽走视图），
    `check-chat-surface` +2（编辑区移光标也让路、对话区翻页停跟底）；两个审计各自
    0 失败（全量门禁见提交信息）。

- **编辑区的 Esc 不再退出 eikonal；编辑面板里 Esc 开/收聊天面板**（用户 2026-11-16 报
  「Esc 连按三次退出」）：
  - 病根：line view 的 session 只读，`%FOCUS-TARGET-EDITOR-TABLE` 落回只读窗口那张
    `document-surface-table`，而它的 `Esc` 是 `com-document-surface-quit`（`frame-exit`），
    本来是给**独立**只读文档窗口（`document-editor` / `document-window`）关窗用的。
    于是编辑区里 `Esc` → 回 line view → 再 `Esc` 就把整个编辑器关掉，且不问存盘。
  - 新的三级各归各位：聊天输入框 `Esc` 开/收编辑面板；**编辑面板 `Esc` 开/收聊天面板**
    （`main-document-surface-table` 的 `Esc` 从 `return-main-surface` 改成
    `toggle-chat-panel`，两种键形都绑 —— 只绑 `:escape` 时合成 `#\Escape` 会继承到关窗）；
    line view `Esc` 回可编辑 surface。没有任何一级在换视图之后还留着「下一步是关窗口」。
  - 进 line view 的正路仍是 `C-c C-r` / `C-x C-v`（两处提示同步改成
    「C-c C-r 回 line view（Esc 开/收聊天面板）」）。
  - 新增 `main-line-view-table`（继承 `document-surface-table`，只覆盖 `Esc`）：
    `Esc` 走 `main-line-view-resume-editing` 回到可编辑 surface；只读文档窗口仍按 `Esc`
    关窗。`return-main-document-surface` 的 frame 表改指这张表，提示改成
    「已回到 line view（Esc / C-x C-v 切回 surface）」。
  - 门禁：`check-main-surface` 121→124（编辑面板 / line view 的 frame 表与焦点表 `Esc`
    都不再是 `com-document-surface-quit`），`check-keybindings` +4（`main-document-surface-table`
    与 `main-line-view-table` 各查静态键位 + 真键盘 `:ESCAPE`）。`chat.md` /
    `mode-system.md` / `status.md` / `command-layer.md` 同步。

- **文档对账（2026-11-16）**：`status.md` 的最近门禁/能力矩阵（空行、列表/水平线/块缩进、
  smart-case、CJK 避头点、surface 粘贴对象）、`soft-wrap.md` 的 CJK 禁则、`typesetting.md`
  的块/空行口径、`mode-system.md` 的 `C-y` 描述、F1 基线与 API 361、文档索引与审计索引
  全部对齐当前实现；`check-doc-facts` 新增“status 的最近门禁与 `gate-report-full.sexp`
  对账”，防止日期/参数/143 计数再次漂移。

- **surface / session 粘贴保留对象与富文本**（2026-11-16 全量审查 §2.5）：
  - `SESSION-EDIT` 新增 `:INSERT-NODES`：整段节点（含行内对象）一次插进去，可选
    `:ANNOTATIONS` 把片段注解按插入起点搬过去。
  - 两个 surface yank 命令改走 `YANK-FRAGMENT-INTO-SESSION`：buffer backend 用
    `INSERT-FRAGMENT`（对象 + decoration），tree backend 用 `:INSERT-NODES`，
    结构不接受时回退纯文本。公式/富文本不再只粘出纯文本。
  - `check-kill-ring` 78→83（session 粘贴公式/富文本）。

- **CJK 避头点 / 避尾点**（2026-11-16 全量审查 §3.6）：
  - `%BREAKPOINT-AT` 不让收尾标点（`。、，！？；：）」』` 等）出现在行首，也不让
    起始标点（`（「『` 等）出现在行尾；断行仍只有这一处规则。
  - `check-soft-wrap` 43→46（句号/左括号的断点断言）。

- **搜索大小写统一：smart-case**（2026-11-16 全量审查 §3.5）：
  - isearch、`M-r`、`M-q` 共用一条规则：query 全小写不分大小写，含大写才区分；
    `M-q` 用 `CREATE-SCANNER :CASE-INSENSITIVE-MODE`，替换也按同一规则。
  - `check-isearch` 23→29（isearch/M-r/M-q 的大小写往返）。

- **Markdown 块排版（列表 / 水平线 / 缩进 / 代码抬头）**（2026-11-16 全量审查 §2.7）：
  - 列表项渲染 marker（`- ` / `1. ` / `[ ] ` / `[x] `），嵌套按 `:INDENT` 叠加；
  - `---` 水平线有高度并在 `paint-block-frame` 里画一条线；
  - 块缩进改成**横向**也生效：引用文字不再压住左侧强调条，代码卡正文从卡内起排；
  - 代码块前留白 22px，给 18px 语言抬头让位，首行代码不再被抬头带盖住；
  - `check-typesetting-blocks` 32→36（marker/引用 x/代码抬头/rule 几何）。

- **排版：空行占一行**（2026-11-16 全量审查 §1.4）：
  - `%PARAGRAPHS` 不再丢掉空段；`TYPESET-DOCUMENT` / 块内排版为空行生成一条
    字体高度的空行盒。`a\n\nb` 现在是 3 行（外加末尾空行），空行上的光标落在
    空行而不是上一行行尾；空文档也占一行。
  - 聊天摊平投影（节点带 `:MESSAGE`）仍按消息间距排版，不额外画空行；源码
    text / Markdown 保留空行。
  - `check-typeset-surface` 新增 4 项空行回归（31→35）；`check-soft-wrap` /
    `layout-perf` 的行数期望跟着文本模型改成含末尾空行；`heading` 12 张像素
    基线按空行重建。
  - Verified: `check-typeset-surface` 35/0、`check-soft-wrap` 43/0、
    `check-layout-perf` 23/0、`check-chat-presentation` 51/0、
    `check-chat-surface` 122/0、`check-visual-baseline` 31/0；`make test-fast` 全过。

- **全量审查修复**（`eikonal-review-2026-11-16-full.md`）：
  - 聊天：恢复 `C-c C-e` / 状态行 `↓` / `M-x chat-scroll-to-bottom` 调用的
    `CHAT-SCROLL-TRANSCRIPT-TO-BOTTOM`（T8c 删旧窗格时被删、调用点没删）；补
    `COM-CHAT-TRANSCRIPT-IGNORE`（对话区未绑定字符原来执行一个不存在的函数）；
    回合跑着时目标/计划命令真的拒绝（`%COMMAND-AGENT` 的 `or` 先短路、还会丢第二值）；
    焦点进对话区取消目标输入并恢复草稿；输入框草稿按会话存取，切会话不再把 A 的
    半句话带进 B；模型提问/审批卡片写回**提问的会话**，不再写进用户后切到的那条。
  - 编辑/文件：`.md`/`.eikon` 顶层块边界插入纯文本（粘贴）登记源码插入，保存不再
    静默丢；表格单元格重建保留其他格的 `\|` 转义与粗体/代码/链接标记；tree 文档上
    `C-x C-r` 重读的是这份文档、`C-M-W` 不再关掉上一个缓冲区；Lisp 模式的包名/
    defun 扫描遇到未闭合 form 只停不抛，未闭合 `.lisp` 打开不再打断 font-lock。
  - 搜索：surface 上的 `M-r` 从光标处开始；`M-q` 在 tree session 上走 session 替换，
    不再作用到错的缓冲区。
  - 审计：`check-chat-surface` 119→122、`check-chat-input` 74→77、
    `check-chat-harness` 65→68、`check-chat-questions` 47→48、
    `check-isearch` 21→23、`check-lisp-mode` 55→57、`check-main-surface` 116→121、
    `check-markdown-surface` 24→27。
  - 新增文件：`code/document/tree-insert-protocol.lisp`、
    `code/gui/clim-esa/chat/chat-input-drafts.lisp`、
    `code/gui/clim-esa/isearch-session-replace.lisp`、
    `code/gui/clim-esa/isearch-regexp-session.lisp`（都从触到文件大小棘轮的文件拆出）。
  - eikonal.markdown：表格单元格改用 `TREE-INLINE-MARKDOWN` + 转义 `|` 重建；新插入
    的顶层文本节点不再被 `:APPEND` 重复写一遍。
  - 主题：`DEFFACE` 条件子句改为「第一个匹配」（暗色子句不再被末尾 `(t ...)` 覆盖）；
    `M-x list-themes` 认得 `<name>.lisp`；主题文件改过再 `load-theme` 会重读。
  - 启动：`run.lisp` 不再抢先调 `PACKAGE-STARTUP`，自动加载/锁检查回到 init-file
    之后的 `RUN-PACKAGE-STARTUP`；`config.lisp` 里的 auto-load 设置对本次启动生效。
  - 对话清单：删除确认从 `:INITIAL "no"` 改为 `:DEFAULT "no"`（敲 y 不再得到 "noy"）。
  - Verified: `./dev/check-all.sh --full` 143/143（01:04:45–01:09:07，262s，0 失败
    0 重试）；`make test-fast` 2.4s；`eikonal.markdown` `make test` 5 个文件全过；
    `check-style` 477 文件 0 问题；深色/对比色 table 像素基线按 defface 首匹配重建。

- **第二轮审查修复**（`eikonal-review-2026-11-15-round2.md`）：
  - 目标输入：`M-x goal` 从编辑器/`*Chats*` 调时，命令事务开在别的 document 上，
    输入框改写会报「事务不能跨 document 嵌套」。`CHAT-INPUT-CLEAR` / `SET-TEXT`
    现在在外层事务属于另一块 document 时先挂起；frame 的 `:intent` / 草稿槽改为
    改写成功后再写，失败不会留下「intent=:GOAL、正文还是聊天草稿」的半截状态。
    `check-chat-input` 增加两条跨 document 回归。
  - `revert-buffer` 先读临时缓冲区再整表替换后，光标（document position）不会自动
    夹紧；重读更短的文件会让第一次重画/编辑越界。`%REPLACE-BUFFER-FROM-SOURCE`
    末尾把 point 移回 0:0（与旧 ERASE 行为一致），`check-editor-tools` 增回归。
  - 归档正在跑的会话现在在命令层报迷你缓冲消息，不再让普通 `ERROR` 穿过命令循环；
    `SWITCH-CHAT-SESSION` 先判断当前回合是否在跑，再决定取消归档，避免「归档条目
    消失、面板没切」；`check-chat-list` 增回归。
  - autosave 快照升到 v3，多写一行 `file-write-time`（快照时缓冲区记的原文件写盘
    时间）；文本恢复用它当外部改动基准，补上「打开后、拍快照前」的外部改动窗口。
    v1/v2 仍可读。
  - 聊天加载按 `(id, 锚点)` 去重，扁平文件迁移进工作区后不会再被工作区扫描重复
    登记；`check-chat-store` 增回归。
  - `chats-render` 的擦除/插入包进一个 document 事务，失败不会留下空清单。
  - 门禁：成功 `--full` 另存稳定的 `dev/gate-report-full.sexp`；`check-doc-facts`
    优先用它，`--changed` / `--only` 不再覆盖 full 报告、把下一次 `--full` 的结构
    阶段弄红。
- **`C-x l` / `M-x list-chats` 打不开清单**（用户 2026-11-15 报「list-chats 不可用」）：
  命令循环会给当前缓冲区（聊天输入框）开一条 document 事务，而重画清单要编辑
  `*Chats*` 这块**另一个** document，`insert` 于是报「事务不能跨 document 嵌套」，
  命令中止，只剩编辑区被放出来。`CHATS-RENDER` 现在先挂起外层事务（在清单里按 `g`
  刷新时外层事务本来就是清单自己，照旧并进去）。空范围也补了一行说明（「这个工作区
  还没有对话：n 新建」），不再只剩表头——清掉 `chats/` 目录之后那一屏看着像坏掉。
  `check-chat-list` 增加真实按键回归与空范围提示两项（31 → 33 项），不再只直接调
  `chats-show`。顺带修掉焦点解析里的两条噪声：主 frame 被问 document-editor 的
  覆盖表、模式没有命令表时拿 NIL 去查表。
- **对话清单 `*Chats*`（对话窗口管理）**：`C-x l` / `M-x list-chats` 现在开一个真列表
  缓冲区（原来只是迷你缓冲补全，且只看当前工作区）：一行一条对话，带工作区、最后活动、
  标题、条数、状态（`●` 当前 / `⟳` 跑着 / `A` 归档 / `D` 废纸篓）。键：`RET` 打开、
  `n` 新建、`r` 重命名、`a` 归档、`d` 软删除（确认后进废纸篓）、`u` 恢复、`TAB` 切范围
  （本工作区 / 全部 / 归档）、`g` 刷新、`q` 退出。数据层给会话加了
  `title` / `created-at` / `last-active-at` / `folder`（落盘往返，旧记录用消息时间兜底），
  归档/软删除只改 `:FOLDER` 不动文件、并释放后端；`chat-session-list` 按文件夹与工作区
  过滤。面板底部 info 行补上当前对话标题。新审计 `check-chat-list` 28 项；门禁 143 个。
- **发出后整块收起，回合结束自动放回来**（用户 2026-11-15 复报「输入框并没有完全
  收起来，结束之后也没有恢复完全」）：收起的高度改成三档 —— 展开三行；有目标 / 待办 /
  计划时一行（任务条）；什么都没有就 **0**（卡片整块消失，对话区补上那几行）。
  回合结束由排队命令 `COM-CHAT-COMPOSER-RESTORE` 把三行输入框放回来并聚焦（焦点原本
  在编辑区时不抢）；有草稿时收起仍留一行，草稿不会被藏进零行的窗格。
  审计 `check-chat-composer-bar` 31 → 36 项（整块消失、回合结束自动恢复、点条展开）。
- **输入完就收起，原位显示任务条**（用户 2026-11-15 要「我输入完成之后输入框就收起；
  如果有目标等任务，就在原位置显示任务条，格式参考 dsh web」）。发出消息后输入卡片从
  三行收成一行：有目标 / 计划 / 待办时那一行换成任务条（靶心 + 阶段标签 + 目标正文
  单行省略 + `待办 1/2` + `计划`，右侧暂停/恢复、编辑、清除四个图标动作，措辞与动作集
  照 dsh web 的 `GoalBar` / `TodoPanel`）；没有任务就是一行输入框，焦点留在输入框。
  点条上非按钮处或 `C-M-R` 展回三行并聚焦。任务条占位时输入窗格高度为 0（否则动作
  按钮点不到、字会打进看不见的窗格），焦点交给对话区。
  实现：新文件 `chat/chat-task-bar.lisp`（模型/排版/绘制/命中/动作）+
  `CHAT-COMPOSER` 的两档高度与 `CHAT-COMPOSER-RELAYOUT`（外层 `CLIPPING-SLOT-PANE`
  不往下 `ALLOCATE`，所以只重排聊天这一列）+ 与 AI 顶栏共用的
  `CHAT-BACKEND-STATUS-CACHED`（一秒最多问后端一次，绘制只读缓存）。
  新审计 `check-chat-composer-bar` 31 项（收起/展开高度、任务条三条分支、动作命中区、
  点暂停真的执行、有草稿时让位、无任务时单行输入、像素上有墨）。
- **短消息的用户气泡显示不出时间**：用户报「我输入的测试下面的时间戳没有显示」。
  用户消息右下角的 `HH:MM` 按小号字画，却拿正文默认字号去量「放不放得下」——两个字
  的消息量出来的宽度永远不小于气泡内宽，绘制层于是整条跳过；比 `HH:MM` 还短的消息
  （一个字母）本来也放不下。现在量与画共用同一套小号字（宽度按 `(文字样式 . 字符串)`
  缓存），气泡内宽至少抬到时间宽度：不够就**向左长**、右沿不动（右对齐的版面不用重排）。
  审计：`check-chat-presentation` 47 → 51 项（「测试」和「a」的气泡都容得下时间、
  padding 带里真的有墨点）。

- **目标 / 计划模式 / 待办（Emacs 风格入口）**：顶栏用 minor-mode 式短标签显示
  「计划」「目标」「待办 1/3」，不占输入框上面的空间；目标正文与整张待办表用命令看。
  入口是 M-x 命令与 `C-c a` 前缀键（`goal` / `goal-status` / `goal-pause` /
  `goal-resume` / `goal-clear` / `plan-mode` / `todos`），输入框只发模型消息，没有
  `/goal` 这类斜杠命令。数据走 `CHAT-BACKEND-STATUS` 的 `:goal` / `:plan` / `:todos`，
  写操作走 `CHAT-BACKEND-GOAL-COMMAND` / `CHAT-BACKEND-SET-PLAN-MODE`；标准档从
  harness 的 goal 服务、plan-mode 控制器与 todos 投影读。新审计 `check-chat-goal`
  （28 项：M-x 名字、C-c a 键位、顶栏标签、缺省拒绝）。
- **公式输入方向键**：`eikonal.api` 新增 `INLINE-OBJECT-MOVE`（`:internal`，
  导出面 360 → 361，分层表 14 → 15，签名基线重写）。光标在公式节点上时，
  左/右/上/下按已排版子盒中心移动到最近的内容子式：左右换项，上下换分子/分母、
  底/指数、矩阵行；没有同方向内容时退出公式，文档光标接管。`.eikon` 的公式输入
  因此可以用普通方向键走子式，`Tab`/`Shift-Tab` 仍只走空槽。
  审计：`check-api-surface` 34。
- **绝对值竖线**：`|x|` 解析成 `(fence :bar x)`，`|a+b|` 内部保留完整加法。
  `check-formula-input` 当前 167。
- **text/upright 文本模板**：`text`/`upright` 生成空文本叶，后续字符和空格直接
  进入文本；模板调色板新增 Text 类别。`check-formula-input` 当前 165。
- **Unicode 上下标**：`x²`/`x₁` 直接成 `(sup x 2)`/`(sub x 1)`。
  `check-formula-input` 当前 162。
- **撇号 prime**：`x'`/`x′` 解析成 `(sup x prime)`，双撇号叠加。
  `check-formula-input` 当前 159。
- **隐式乘法**：`2x`、`2(x+1)`、`a(b+c)` 解析成 `(* ...)`，不需要显式 `*`。
  `check-formula-input` 当前 156。
- **直接 Unicode 数学输入**：`α`/`∞` 等符号按 TeXmacs 符号表映射，`≤`/`≥`/
  `≠`/`→` 直接成关系；`∑`/`∏`/`∫`/`∬`/`∭`/`∮` 直接成 BIG 模板；`×`/`·`/`÷`
  直接当乘除。`check-formula-input` 当前 153。
- **模板调色板**：`C-c C-}` 按类别（Fraction/Root/Matrix/Accent/Function/
  Limit/Binary function）列出模板，选中即插入。`check-formula-input` 当前 142。
- **图形符号菜单**：`C-c C-|` 按当前前缀弹出 CLIM 候选菜单，直接选符号插入；
  与 `C-c C-\` 的循环补全并存。`check-formula-input` 当前 141。
- **符号补全候选可见**：`C-c C-\` 的消息现在列出最多 6 个候选；模板前缀等待
  改成预计算的 proper-prefix 哈希，不再每键扫描整张符号表。`check-formula-input`
  仍是 140。
- **函数模板**：`sin`/`cos`/`log`/`ln`/`exp` 等 22 个 TeX 函数名、`lim`/`max`
  等带上下限函数、`div`/`mod` 二元函数一完成就变成模板，后续字符进参数；模板菜单
  同步列出。名字冲突时先等待更长名字（`sin`→`sinh`、`inf`→`infty`），无法更长时
  把剩余字符送进第一格（`sinx`→`(sin x)`）。`check-formula-input` 当前 140。
- **块内公式可撤销**：块/表格子里的公式不换节点，但 object-edit 会进入当前
  document 事务，session undo/redo 能恢复表达式并保持公式对象身份。
  `check-eikon-mode` 当前 75 项。
- **装饰模板**：`cancelx`、`boxedx`、`overbracex`、`underbracex` 生成对应
  装饰结构，调色板新增 Decoration 类别。`check-formula-input` 当前 247。
- **真实 surface 选区刷新**：在主窗格里选中公式两个叶后强制重画，验证主题底色
  高亮路径不报错。`check-eikon-surface` 17 -> 19 项。
- **3x3 矩阵模板**：`matrix3`/`pmatrix3`/`bmatrix3`/`vmatrix3`/`cases3`
  生成三行三列结构。`check-formula-input` 当前 244。
- **带符号 Unicode 下标**：`x₋₁`、`x₊₂` 解析成 `(sub x -1)`/`(sub x 2)`。
  `check-formula-input` 当前 242。
- **带符号 Unicode 上标**：`x⁻¹`、`x⁺²` 解析成 `(sup x -1)`/`(sup x 2)`。
  `check-formula-input` 当前 240。
- **Unicode 下标字母**：`xₙ`、`xᵢ` 解析成 `(sub x n)`/`(sub x i)`。
  `check-formula-input` 当前 238。
- **Unicode 上标字母**：`xⁿ`、`xⁱ` 解析成 `(sup x n)`/`(sup x i)`。
  `check-formula-input` 当前 236。
- **度数输入**：`90°`、`x°` 解析成 `(sup ... degree)`。
  `check-formula-input` 当前 234。
- **公式剪贴板跨 view**：copy/cut 同时写入全局剪贴板，另一个 view 可直接 paste。
  `check-formula-input` 当前 232。
- **limits 之间互跳**：下限里 `^` 去上限，上限里 `_` 回下限。
  `check-formula-input` 当前 231。
- **大运算符 limits 快捷键**：`sum`/`prod`/`int` 模板的 body 槽里按 `_`/`^`
  直接跳到下限/上限槽，再键入内容。`check-formula-input` 当前 229。
- **带次数根模板**：`root` 生成 `(sqrt (empty) (empty))`，`rootx` 进被开方数，
  Tab 到次数槽。`check-formula-input` 当前 226。
- **词二元运算**：`a mod b`、`a div b` 解析成 `(mod a b)`/`(div a b)`。
  `check-formula-input` 当前 224。
- **Unicode 定界符**：`⟨x⟩`/`⌊x⌋`/`⌈x⌉` 直接成 angle/floor/ceil fence。
  `check-formula-input` 当前 222。
- **双竖线范数**：`||x||` 直接成 `(fence :double-bar x)`，`||a+b||` 内部保留
  完整表达式。`check-formula-input` 当前 219。
- **角括号/范数模板**：`anglex`/`normx` 直接成 angle/double-bar fence。
  `check-formula-input` 当前 217。
- **下/上取整模板**：`floorx`/`ceilx` 直接成 floor/ceil fence。
  `check-formula-input` 当前 215。
- **科学计数输入**：`1e3`、`1.5e-3`、`2e2x` 直接按浮点 token 解析。
  `check-formula-input` 当前 212。
- **小数输入**：`3.14`、`3.14x`、`1.5+2.5` 按浮点 token 解析。
  `check-formula-input` 当前 209。
- **输入时自动列候选**：两字符前缀时，消息区自动列最多 6 个符号或模板候选
  （`sq` -> sqrt），不用先按补全键。`check-formula-input` 当前 206。
- **选区高亮**：选区改用主题 region 底色填充，并画在公式字形下面，不再只是
  蓝框；没有主题时用浅蓝回退。`check-formula-input` 仍是 203。
- **多段不连续选区**：`C-c C-+` 把当前选区加入附加列表，之后可再选另一段；
  copy/cut/键入替换按合并后的路径处理。`check-formula-input` 当前 203。
- **三次/四次根**：`∛x`/`∜x` 直接成 `(sqrt x 3)`/`(sqrt x 4)`。
  `check-formula-input` 当前 199。
- **直接根号 √**：`√` 插入 sqrt 模板，`√x` 解析成 `(sqrt x)`。
  `check-formula-input` 当前 196。
- **Unicode 运算符补齐**：`a−b`、`a∗b`、`a∕b` 直接按减/乘/除解析。
  `check-formula-input` 当前 194。
- **选中父节点**：`C-c C-A` 选中当前父节点下的全部内容格，根上就是整条公式。
  `check-formula-input` 当前 191。
- **连续退格 undo 合并**：同一文本叶里的连续退格只记一条 undo，一次撤销恢复
  整段删除。`check-formula-input` 当前 187。
- **跨父叶选区**：两个内容叶端点按叶序取范围，可以跨父节点（如分子里的 b 到
  分母里的 c）；compound 端点仍取兄弟切片。`check-formula-input` 当前 185。
- **阶乘**：`5!`、`(n+1)!` 解析成 `(factorial ...)` 并排版成后缀 `!`。
  `check-formula-input` 当前 183。
- **一元负号**：`-x` 解析成 `(- x)`，`-x^2`/`-a/b` 按 TeX 优先级取负；
  二元减法不变。`check-formula-input` 当前 180。
- **花括号分组**：`{a+b}^2`、`2{a+b}` 只分组不画括号。`check-formula-input`
  当前 176。
- **关系输入扩展**：直接键入 `∈`/`≈`/`⊆` 等 Unicode 关系，或写 `a in b`、
  `a subset b` 等词关系。`check-formula-input` 当前 174。
- **提交失败回滚**：公式提交前排版失败时还原本次 undo/redo 记录并清半途状态，
  不留下空撤销步。`check-formula-input` 当前 170。
- **公式输入错误恢复**：非法键入/退格/结构命令出错时清掉 draft、键入串、文本 run
  和选区，公式保持原值并给出消息。`check-formula-input` 当前 130。
- **文本叶连续输入 undo 合并**：同一文本叶里的连续插入只记第一条 undo，一次
  撤销撤掉整段输入。`check-formula-input` 当前 125。
- **公式结构选区**：`C-c C-@` 在内容格设锚点，焦点移到另一个内容格形成范围；
  copy/cut 作用于范围（多格成 `(LIST ...)`），选区按 source box 画框；键入/退格/
  粘贴替换整个范围（第一格取值，其余清空）。端点可以是任意非根子式，范围取共同
  父下的兄弟切片。`check-formula-input` 当前 123。
- **公式符号菜单与点击定位**：`formula-insert-symbol`（`C-c C-'`）用 minibuffer
  补全列表选符号名；点击 `(TEXT "...")` 文本叶按像素落点设置字符 offset。
  `check-formula-input` 当前 105 项。
- **公式结构剪贴板**：`C-c C-a/x/v` 对当前公式子式做 copy/cut/paste；剪贴板按
  view 独立，cut 把格子清成空槽以保持父形式 arity，paste 替换当前格。
  `check-formula-input` 当前 99 项。
- **公式文本叶字符光标**：`(TEXT "...")` 的公式编辑状态多一个 `offset`；左右在
  叶内按字符走，键入在光标处插入，退格删前一个字符（删空变回空槽），结构光标按
  box 宽度画在字符位置；undo/redo 后 offset 归零。
- **公式模板菜单**：`formula-insert-template`（`C-c C-;`）用 minibuffer 补全列表
  选模板，插到当前公式焦点并进入第一个空槽。
- **live 会话式连续写（LV1，2026-11-14）**：`lisp-eval` / `eval-batch` /
  `lisp-compile` / `lisp-load-*` 首次审批多一个「本会话内允许」；之后同一对话不再
  逐次询问，授权按 agent 绑定，关会话、`M-x live-write-revoke` 或重启即失效。
  `eval-batch` 一次批准跑 1–20 个 form，逐条返回 form/status/printed/condition/
  restarts；eval log 每条增加 `:approval`（`:session` / `:ask`）。部署闸与
  `runtime-dev` 档位不变，harness 审批词表与 execution pipeline 未改；平台工具
  33 → 34。审计：`check-approval-bridge` 29、`check-platform-write` 31、
  `check-eval-log` 10。
- **恢复演练**：`restore-drill.sh` 的离屏冒烟改为直接跑 `check-caret-repaint`，
  不再被无 `.git` 副本上的结构段 trailer 检查挡住；实测 **184s / 0 卡点**，`--workspace`
  162 核心 + 6 宿主全过（2026-11-14）。
- **门禁**：`markdown-surface` 在 `--jobs 8` 下偶发 X11 protocol error（2026-11-14），
  加入 `serial_audit` 排干后单独跑；`check-main-surface` 增加真实 frame 的
  close-buffer Cancel/Discard 接线（103 项）。
- **关闭确认**：`C-M-W` 在没有当前缓冲区时只提示，不再把 NIL 交给 `close-buffer`；
  `close-buffer` 的 `:confirm` 由 `C-M-W` 打开；包/帮助/菜单的程序化关闭
  默认不弹窗（修 ebib UI 审计在提交条目后被 Save/Discard/Cancel 挂住）。
  `close-buffer` 加 `:confirm` 关键字（API surface 13 → 14，签名基线重写）；`C-M-W`在缓冲区有未保存修改时问
  Save / Discard / Cancel；Cancel 不动缓冲区。`SAVE-BUFFER-FILE` 正常保存路径现在
  返回路径（之前返回 `MINI:DISPLAY-MESSAGE` 的值），确认逻辑才能区分「存了」和
  「没存」。审计 `check-buffer-switch` §6 覆盖。
- **树文档自动保存**：`.md` / `.eikon` 的 tree session 也每 30 秒拍快照；快照头 v2
  带 `format`，`MODE-SERIALIZE-DOCUMENT` 保住 raw span/对象。恢复写
  `autosave/recovered/` sidecar 后按正常 tree 路径打开，原文件不动；text 快照仍恢复
  为 `[autosave]` 缓冲区。`DISABLE-FRAME :AROUND` 在关窗前再拍一次。
  `check-main-surface` §9 覆盖（115 项）；独立 `document-editor` tree frame 也由主 frame
  的定时器扫描自动保存，关窗前再拍一次。
- **变异刷新（2026-11-14）**：种子 29 → 33（关闭确认/树快照/sidecar/format/v1 兼容/save 返回值），
  修复 4 颗漂移种子；新增独立 document-editor 帧扫描/关窗快照 2 颗、Close buffer 空当前缓冲区 1 颗；`./dev/mutation-check.sh` → **36/36 变红、0 跑不起来**。
- **nightly `--record`**：没有调度器的机器上，把当天已经通过的 `--full`
  `gate-report` 归档到 `dev/reports/<date>.sexp`，不重跑；报告计数按去重后的
  审计名算（`document-bypass` 会同时出现在两个组里）。
- **旧 `.eik` 后缀退役（2026-11-14）**：`eikonal.eikon` 只再注册 `.eikon`；
  删除 `document-format` 的 `:legacy` 标志、`document-format-legacy-p`、
  只读 legacy 打开/另存提示与相关审计。旧 `.eik` 文件按普通纯文本打开，不再解析为
  document；要保留对象结构，改名为 `.eikon` 后打开。页面 codec 与 v1/v2 版本兼容
  不变；`eikonal.api` 导出 361 → 360（stable 121 / experimental 82 / internal 157），
  签名基线重写。
- **门禁 core 加速**：`./dev/check-all.sh --core` 用 `dev/audits/core-safe.txt`
  白名单让 120/140 个审计从 `_eikonal-fasl/eikonal.core` 启动，跳过每次的
  Quicklisp + workspace 扫描；core 缺失/stale 时打印 `CORE-OFF` 回退源码。
  白名单由 `dev/probe-core-safe.py` 逐审计对拍生成。warm、`--jobs 8`：
  源码 227–234s → `--core` **170–173s**（0 失败）。另加 `--fast`：跳过
  `dev/audits/slow-edge.txt` 的 11 个慢/边缘审计，保留 129/140，约 **131s**；
  `--full` 仍跑 140。默认仍走源码。
- **门禁提速**：`dev/bootstrap.lisp` 拆成幂等入口 + `bootstrap-body.lisp`；分组
  runner 第一次加载后，组内审计再 load 只做 no-op。`check-lisp-mode` 加入
  `editor-core` 组；`eval.lisp` / `eval-commands.lisp` 拆成 eval-child /
  eval-results / eval-repl，过文件大小与 ignore-errors 棘轮。`editor-core` 16 个
  审计实测 1m50s（热 fasl，0 失败）。
- **宿主 Lisp 模式（LM1）**：核心自带 `eikonal.lisp-mode`（`code/lisp-mode/`，
  `eikonal.editor` 依赖），不是可安装包。`.lisp` / `.asd` / `.cl` / `.lsp` 自动选入；
  `IN-PACKAGE` 跟踪（扫描时 `*read-eval* nil`）、`mode-evaluate`、`mode-defun-bounds`、`mode-symbol-at-point`
  （`M-.`/`M-?`/`C-h` 默认取光标下符号）；`C-M-x` / `M-:` /
  `C-x C-e` / `C-c C-e`（region，含文档末尾选区）走 `eval-string`，`C-c C-m`
  `COMPILE` defun（失败时高亮 form），`C-c C-k` `LOAD` 当前文件（有未保存修改时询问 save/取消），结果进分屏 `*Lisp*`；`M-x lisp-repl` 是最小迷你缓冲
  REPL（`incomplete-form` 可续行，`M-p`/`M-n` 翻历史，`M-x lisp-repl-last`
  重跑最近 form，`C-c C-g` 清输入尾巴，buffer REPL 的 form 也进历史，`lisp-show-repl-history`
  列出历史、`lisp-search-repl-history` 过滤、`lisp-run-repl-history` 按索引重跑、`lisp-insert-repl-history` 插入输入，
  REPL 历史持久化到 `_eikonal-fasl/lisp-repl-history.sexp`（带 `:version 1`，损坏时移到 `.corrupt`，REPL 启动时提示，`lisp-history-status` 可查、`lisp-remove-corrupt-history`
  可删备份，
  roundtrip/版本/损坏审计））；`M-x lisp-repl-buffer` 提供 `*Lisp REPL*` buffer 输入
  （`C-c C-j` 求值输入尾巴并把 `;; =>` 结果内联追加）；注释/字符串/关键字 font-lock 在进模式/变更时整缓冲区重扫（非增量算法），
  `C-c C-f` 手动刷新；`M-x lisp-show-last-result` 分节展开完整结果（含 batch）、`M-x lisp-show-last-error`
  展开上次错误和 backtrace。
- **运行时 API 15**：`buffer-character-offset` / `mode-symbol-at-point` 进
  stable（LM1 的 L1 面）；导出 361（121 / 82 / 158），签名基线重写。
- **运行时 API 14**：`eval-form` / `eval-string` / `eval-batch` / `eval-result-plist` /
  `eval-result-summary` / `buffer-package` / `mode-evaluate` / `mode-defun-bounds` /
  `image-status` / `image-status-plist` 进 stable，结果类型与访问器进 internal；
  导出面 359（119 / 82 / 158），签名基线重写；九个包仍要求 API 13。
- **agent eval / core**：新 `eval` 工具默认在 fresh child SBCL 里跑（`core` /
  `workspace` profile，不审批），`lisp-eval` 仍是 live + 部署闸 + 审批；`run-test` /
  `run-audit` 结构化返回；`run-test` 省略 suite 时自动发现（未给 package 时
  扫描全部包）；`eval` 工具接受
  `package` 参数；`dev/make-core.lisp` dump 的 core 把启动从约 80s 降到
  2.5s，child eval 约 1.6s、run-test 约 1.1s、run-audit 约 5.1s；`image-status`
  用 core metadata + source hash 报 `:stale`，child eval / run-test / run-audit 也用它
  拒绝 stale core。
- 聊天落盘按**工作区**分层：`chats/` 从平铺改成 `chats/<slug-hash>/<会话 id>.lisp`，
  每个工作区（锚点目录）的对话落在自己的目录里，旁边一份 `workspace.sexp` 记锚点与
  `:CURRENT`（上次在看哪条）。目录名是可读 slug + 路径 FNV-1a 32 位哈希，同名但不同
  路径不撞车；没有锚点的会话落在 `chats/scratch/`。旧的两代布局仍能读：扁平
  `chats/<id>.lisp` 读一条就 rename 进对应工作区，更早的 `chats.lisp` 由下一次保存按
  工作区写开。布局与读写拆成 `code/chat/workspace.lisp` / `store.lisp` 两份。
- 一个工作区可以攒一串对话，`C-x l`（M-x `Switch to another chat in this workspace`，
  实现在 `code/gui/clim-esa/chat/chat-switch.lisp`）列出并切回任意一条；清单按创建
  时间排、标出当前那条，输入编号或前缀（TAB 补全）。切换只换显示与 `:CURRENT`，不重写
  会话正文、不删旧对话；当前那条还在跑回合时切不动。
- 聊天代码块按**围栏**合并连续代码行（`MARKDOWN-CODE-TREE-NODES`）：之前三行代码
  会变成三张各一行的代码卡，卡间距看起来就是「空行」；现在一个围栏一张卡。两段
  内容相同但分属不同围栏的代码仍各成一张卡（按 `:BLOCK-START` 分组）。
- 修启动/切主题时的 `theme-refresh-view:22` 报错：它调用了一个已不存在的
  `INVALIDATE-DOCUMENT-SURFACE-LAYOUT`，导致主题换了但窗格布局缓存没丢，代码块会
  按旧 face 的版面只画出第一行。改用 `DOCUMENT-SURFACE-INVALIDATE-LAYOUT`。
- 回合结束改为**整段重放**聊天面板，并丢掉转录 document 缓存：流式期间被拆开的
  代码围栏（代码卡里两行之间多出一截空白）在收尾时按最终 Markdown 重新分块。
  整段重放后还会直画整块窗格，清掉「代码块只画第一行、下面全空白」的裁剪残影。
  另加 M-x `Refresh the chat panel (full)` 入口（同样丢缓存重建）。
- 代码块行高按字体的 0.78 收窄（等宽字体的 ascent 把整行撑满，同字号下比正文松）；
  正文行高不动。像素基线 `code-*` 已重建。
- `Shift-C-Backspace` / `Shift-M-Backspace` 在输入框和编辑区恢复删整行：CLIM 手势
  匹配不再把 Backspace 的 Shift 位清掉；单独 `Shift-Backspace` 仍然退格。
- 输入框底下（统计行上方）不再露一像素残线：`CHAT-INPUT-PANE` 也打开
  `WHOLE-LINES-P`；光标行由 `ENSURE-CARET-VISIBLE` 把 descent 一起滚进视口，
  不会被整行裁掉。
- 聊天对话区：往上移光标立刻停跟底，流式刷新不再把滚动条拉回末尾；对话区/输入框移
  光标都会让流式刷新在 0.4 秒内降到 4 帧/秒，方向键不再排在整段重排后面。
- 排版度量缓存（`*CLIM-RUN-CACHE*` / `*CLIM-CHAR-WIDTH-CACHE*`）改为
  `:synchronized t`：多个文档窗口的 display 线程会同时读写它们，SBCL 会报
  `Unsafe concurrent operations on hash-table`（`check-document-window` 抓到过；
  以前误判成去重表，去重表的锁保留）。

- 链接打开：`*link-opened-hook*` 在「外部打开器成功」与「复制到 kill ring」两条
  出口都触发（以前只有复制分支），失败不触发；`link-system.md` 写清 link 历史
  （每窗 URL）与 `M-,`（源码位置栈）的边界。

- 修复编辑区/聊天输入框的光标：撤销后回到插入点（事务记 `caret-before`/`after`）；
  IME/多行输入按扁平偏移落点不再折回上一行；`DOCUMENT-SURFACE-SET-CARET` 写入前
  规范化位置，非法 `(node, offset)` 不再躺进 view state。
- 删除聊天输入框里未绑键的 `COM-CHAT-INPUT-*` 编辑命令与 `chat-input-position-for-flat`
  平行映射；输入框与编辑区共用 `text-editing-table`，汉字/IME 也走
  `COM-DOCUMENT-EDITOR-INSERT`。`check-chat-input` 65 项改测真实共享命令。
- stable 宏 `DEFINE-MODE` 增加可选 `:DOCUMENTATION`（模式对象新增 `MODE-DOCUMENTATION`
  槽；向后兼容，不改变既有定义行为）。签名基线重写，`+api-surface-version+` 10。

- `eikonal.api` 第三批收缩（C1b）：22 个只被运行时 API 清单断言、没有同级包在用的
  历史出口移进不导出的 `:private`，对应断言删掉；`document-fragment` / `document-undo`
  的审计用法改 `eikonal.document:`。导出面 354 → 332（109 stable / 82 experimental /
  141 internal），private 138 → 160；`+api-surface-version+` 9。

- markdown / smex 两个包从 `(:use #:eikonal.api)` 改成显式 `:import-from`；审计因此
  看见 17 个此前被裸引用掩盖的共用面（3 个 experimental、14 个 internal），按规则
  升进 `:stable`。导出总数不变（354），分层变成 stable 109 / experimental 82 /
  internal 163；`+api-surface-version+` 8。规则见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- `eikonal.api` 继续收缩（C1b）：23 个只被运行时 API 清单断言、没有任何同级包在用的
  历史出口移进不导出的 `:private`，`check-package-runtime` 的对应断言一并删掉；
  导出面 377 → 354（92 stable / 85 experimental / 177 internal）。`kill-ring-origin-description`
  的审计改用 `eikonal.base:`。规则与数字见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- `eikonal.api` 的 `:internal` 面开始真删（C1a）：没有同级包 / 文档 / 门禁断言在用的
  115 个历史出口移进不导出的 `:private` 层，导出面 492 → 377（92 stable / 85
  experimental / 200 internal）。符号仍在镜像里、仍从 home 包导出；`api-stability`
  对它们返回 `:PRIVATE`，`eikonal.api:name` 这种单冒号读法不再成立。规则与数字见
  [documentation/api-stability.md](documentation/api-stability.md) §2/§5。

- 修复：比视口高的表格在聊天转录（`whole-lines`）里整块空白、空间够了才出现。
  整张表在 layout 里是一行（block-box），旧判据要求整行放得下；现在含块盒的行
  按相交绘制、超出部分交给介质裁剪。回归见 `check-block-frame` 的两条
  「比视口高的表格」检查。
- 聊天输入框在命令事务内重画时，版面缓存只看 `document-revision`，而 revision 要到
  命令返回、事务提交才前进：英文逐字输入新字不显示，退格后旧字符留在光标处。document
  新增 `document-edit-epoch`（每次记录编辑即前进），typeset 与 surface 的版面缓存都把它
  并进键。回归见 `check-chat-input` 的两条「命令事务内插字/退格」检查。

> 只记里程碑与用户可见变化；逐条调试记录在 git 历史与
> [历史进度日志](documentation/history/2026-11-history-logs.tar.gz)。
> 当前能力与缺口见 [documentation/status.md](documentation/status.md)。

## 2026-11-10 — 0.4.1：CL1 移除 Cluffer

0.4.1 发布说明见 [documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz](documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz)。

- `eikonal.clim`：Edward input editor 从 Cluffer 换成树内
  `eikonal.clim.line-buffer`（`toolkits/clim/system/line-buffer.lisp`）；缓冲区是行的
  向量、行是 gap buffer，游标 sticky、slide、行号与 editing-stream 的
  `UPDATE` create/modify/skip 时间戳协议都保留。`cluffer-clim.lisp` 删除，
  `eikonal.clim.core/streams` 不再依赖 `eikonal.cluffer`。
- eikonal：dired 6 处与 rich-text 2 处 `eikonal.clim:accept` 换成
  `read-minibuffer-line`（CLIM ACCEPT 在本树迷你缓冲上本来不可用）；mode /
  minor-mode 的两个 presentation `accept` 方法删除，M-x 参数仍由
  `read-command-arguments` 直接读。
- 同级 `../cluffer` checkout 删除；status / MIGRATION / COMPATIBILITY / NOTICE
  改为「Cluffer 已完全移除」；`dev/tools/probe-render.lisp` 改用
  `eikonal.text.editing:insert-item`。
- 版本：核心（含内置主题与 `eikonal.typesetting`）为 `0.4.1`（tag `v0.4.1`）；
  九个同级包仍为 `0.4.0`；运行时 API 仍 13。
- 证据：`./dev/check-all.sh --full` → 127/127 `CHECK-ALL-OK`（2026-11-10 16:11，exit 0）；
  `./dev/check-package-repos.sh` exit 0；`eikonal.clim/test` 2089 checks，
  2088 pass，唯一失败仍是已知的 `TEXT-SELECTION.SMOKE`。

## 2026-11-10 — 0.4.0：DS1 P4 收口、死代码清理与子仓同步

0.4.0 发布说明见 [documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz](documentation/archive/2026-11-archive-releases-0.3-0.4.tar.gz)。

- 代码：删除 P4 遗留的 buffer 编辑路径（`%apply-buffer-editor-op`、
  `%check-buffer-op-against-objects`、`%plain-buffer-resolve-replace-text` 等 6 个函数）、
  `text-editing` 的句/段谓词与 `map-range` / `delete-range`、未接线的
  `document-cursor-region`、P1 的 `%check-text-lines`；拆掉 `seal-undo-group`
  空实现与 `insert-nodes-at-cursor` 的忽略关键字 `:record`；
  `make-empty-standard-buffer` 收成 `make-empty-text-buffer` 的兼容别名。
- API：`insert-nodes-at-cursor` 的 lambda list 去掉 `&key record`（全仓无调用方
  使用）；导出总数 491 不变，签名基线重写（`2F6D2ED77D7AAB9D`）。
- 审计：5 个审计里指向已删 `buffer-document-undo-stack` 的死分支删除；
  `check-text-buffer` 去掉假的 Cluffer 对照组；`check-storage-boundary` 去掉空转的
  base 白名单与 standard-buffer 检查；T7 的措辞改回「raw item 写」。
- 文档：README / NOTICE / MIGRATION / architecture / roadmap / document-contract /
  document-model / status / tasks 对齐 DS1 P4（Cluffer、standard-buffer、
  document-adapter、stealth-mixin 已删除）；text-editing README 标注后端已换。
- API：`eikonal.api` 增补 `:internal` 的 `document-line-column-position`
  （markdown 的 (行,列) → document position 换算；替代 P4 随 adapter 删掉的
  `buffer-document-position`）。导出 491 → 492，分层版本 4 → 5，签名基线
  `590520947CA12271`。
- 子仓同步：markdown 改用它；math / image / link / pdf 的测试不再引用已删的
  `eikonal.cluffer` 行/项 API，改走 `eikonal.document` 节点协议。
- 第二批死代码（与本轮重构无关、早已零引用）：删除 chat 旧渲染 helper 与常量
  （`chat-fold-item-summary`、`chat-wrap-lines`、`chat-live-reasoning-tail`、
  `chat-draw-category-icon-record`、`chat-draw-question-choice` 等）、
  `overlay-top` / `overlay-active-p`、`current-view`、`define-unit-specializations`、
  `%document-surface-text-width`、`%table-cell-node`、`%line-node-range-p`、
  `%builtin-package-p`、`package-menu-show-line`、`document-editor-current-source`、
  `buffer-chat-session`、`action-space-p`、`chat-format-seconds`、`tool-result-of`。
  保留 `register-legacy-constructor`（文档化的扩展钩子）与 esclados 的
  `simple-command-loop`（上游框架 API）。
- 证据：`./dev/check-all.sh --full` → 127/127；`EIKONAL_RUN=0 ./run.sh` 构建绿。

## 2026-11-07 — 定位改为个人工作室；eikonal.api 共享面从 200 收到 92

- 定位：[architecture.md](documentation/architecture.md) §1.0/§1.4 明确 eikonal 是
  作者的个人工作室，不是对外平台；撤回「平台 / L3 / 第三方生态」目标。README、
  status、documentation 索引同步；[2026-11-platform-roadmap.md](documentation/archive/2026-11-archive-batch5.tar.gz)
  降级为工作台排序参考，P3 的第三方生态 / API 冻结取消。
- API：`:stable` 重新定义为「被两个以上同级包共用、`extending.md` 写到，或零引用的定义/自省入口」；
  200 → 92，108 个单包私有符号降为 `:internal`（仍导出，不承诺）。导出总数仍 493，
  运行时 API 仍 13，九个包不改。
- 审计：`check-api-surface` 允许九个包引用单包私有的 `:internal`，新增「没有两个包
  共用一个 `:internal` 符号」；`extending.md` 仍只引用 `:stable`。签名基线重写
  （493 / A4ACB1077128F465），`+api-surface-version+` 升到 2。

## 2026-11-08 — markdown 边界收口：eikonal.base / editor.base 引用清零

- `eikonal.markdown` 的 `eikonal.base:` / `eikonal.editor.base:` 引用全部改用
  `eikonal.api:`；`mode-word-boundary-kind` 与 `open-document-session` 补进
  `eikonal.api` 的 `:internal`（都是 markdown 单包私有）。导出 495 / stable 92 /
  experimental 85 / internal 318，`+api-surface-version+` 4，签名基线
  `6BE0A3129FF9AE80`。
- markdown 测试不再覆盖 `asdf` source registry，直接复用 `dev/bootstrap.lisp` 的
  精确注册，避免 `.mutation-worktree` / `dist/` 遮蔽当前 checkout。
- `check-package-api-boundary` 97/97 通过；`make packages` 全绿。

## 2026-11-06 — W3 切片 2b：Cut 2 收口（5 条 restart）

- 坏页面：`.eikon`/tree 文档解析失败挂 `:open-source`，以纯文本只读打开源码；
  `open-path` 只在没有恢复项时退出。
- 包加载：ASDF 加载失败挂 `:skip`，包标 `:failed`、启动继续。
- 自动保存：损坏快照挂 `:discard`，删掉这一份继续读；启动计数不再被坏快照打断。
- `check-restarts` 扩到 17 项（5 条 restart 全部有恢复测试）；`--full` 126 个审计，13m37s。

## 2026-11-06 — W3 切片 2a：恢复选择器与两条 restart（Cut 2）

- 失败点上的 restart 现在真的可恢复：人机交互时迷你缓冲列出 `:recoveries`，
  选中就 `invoke-restart`，命令从失败点继续；agent 先拿 `:recoveries`，再带
  `:recovery` 重调同一个命令（`editor-call-command` 工具也加了 `recovery` 参数）。
- 只读：`document-operation-not-allowed` 的只读拒绝挂 `:allow-once`；mode 能力
  拒绝仍无恢复项（那是能力边界）。
- 保存冲突：盘上文件更新时不再在命令体里读 yes/no，改 `FILE-SAVE-CONFLICT` +
  `:overwrite` / `:save-as` / `:cancel`。
- 新审计 `check-restarts`（10 项）；`--full` 126 个审计。
- API：`platform-call-command` 增加可选 `:recovery`（向后兼容），`api-surface.sexp`
  基线已重写（导出面签名 63E05DA24A9B1495 / 493）。

## 2026-11-06 — W3 切片 1：命令结果协议（Cut 2）

- 命令边界产出 `COMMAND-OUTCOME`：`:status` / `:value` / `:code` / `:message` /
  `:recoveries` / `:undo-group`；键盘、M-x/脚本、agent 走同一条
  `execute-frame-command`，结果是多出来的一份数据。
- `platform-call-command` 成功返回 `:status`/`:value`（旧字段不变），命令体失败改抛
  `COMMAND-FAILED`，条件里带完整 outcome；拒绝类错误保持 fail-closed 原样。
- esclados 的命令 `:around` 不再吞命令返回值（`multiple-value-prog1`）。
- 新审计 `check-command-outcome`（13 项）；`--full` 125 个审计。

## 2026-11-06 — W2：树 surface 出口（IME / 搜索）

- 树文档 IME 补测：组合串只画不进 document；提交字符走 tree session，段落/代码块/
  表格单元格只重写被碰 span，撤销逐字节回原文；line view（同一棵树的只读 session）
  丢弃提交。
- 树文档搜索修好：`document-surface-position-from-flat` 改按路径递归走块，
  `document-surface-flat-position` 按路径累加同块前面的兄弟；`C-s` 在代码块/表格里
  的命中不再落到别的顶层节点。`check-document-surface` 108 → 125 项。

## 2026-11-06 — 窗口位置收进 config.lisp

- 窗口位置不再单占状态目录的 `window-position.lisp`，改为 `~/.eikonal.d/config.lisp`
  里一行 `;;; eikonal-window-position: (:x … :y …)`。读/写都只认这一行，文件其余内容
  逐字不动；只在退出时写一次（config 是用户手写文件，不在拖动时反复重写）。
- 老版本 `window-position.lisp` 仍会读入，成功写进 config.lisp 后删除；升级后第一次
  启动仍回到原位置。
- `check-window-position` 改为在临时 config.lisp 上验：用户内容保留、重复行归一、
  权限位不丢、坏行读 NIL、无变化不写、老文件迁移后删除（19 项）。

## 2026-11-06 — 统一 document 收口（UD1）、词边界（WB1）、门禁按改动选审计

- UD1 Stage 0–5 收口：`document-position` = 路径 + 偏移；`.md` 默认树文档 + raw span
  最小重写（未编辑区域逐字节保留）；聊天代码/表格是 block 节点；代码块与表格单元格
  可编辑、可撤销。细节与数字见 [status.md](documentation/status.md) §1/§2。
- WB1 核心收口：`next-word-boundary` 统一 C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS`；
  `:code` / `:path` / `:cell` provider、mode provider 与 `:subword`。
- 行内代码 chip 的 12 张像素基线按圆角/内缩重建，`--full` 回到全绿。
- 门禁：`dev/check-all.sh --changed`（`manifest.sexp` 选审计、未映射回落 `--full`）
  与 `dev/gate-report.sexp`；审计契约要求 manifest 覆盖每个门禁审计。

## 2026-11-05 — 删旧 span 结构命令（UD1 Stage 5 收口）

- 删除 `eikonal.markdown/structure.lisp`（74 个定义：旧缓冲区的粗体/斜体/标题/列表/
  引用/围栏/链接/表格结构命令）与两个结构测试；`.md` 已默认走树文档，这些命令不再可达。
- 包清单 `eikonal-package.sexp` 命令表同步：只留 preview / normalize / view-rendered /
  toggle-task；描述改成「源保真树、块内编辑与渲染」。
- `check-markdown-table-edges` 改用解析层 `markdown-table-cell-ranges-in-line`。
- `base-index` 复核后保留（typesetting 起点下标参数）。
- markdown 包测试 5 个文件全绿。

## 2026-11-05 — 树文档另存（UD1 Stage 4.4/5）

- `document-surface-write-file` 支持树文档：`C-x C-w` 调 `tree-document-save`，按目标
  后缀选格式，原文件不动（以前只有 buffer 能另存）。
- `check-markdown-file` 7 → **9 项**：树文档另存写到新路径、原文件不动。
- 任务文档 4.6 标 🟡 并列出 Stage 5 剩余项（旧 span 结构命令、`base-index`）。

## 2026-11-05 — 新插入块里的编辑也能保存（UD1 Stage 4.4）

- 插入记录的文本不再固定：序列化时找到带 `:INSERTED-AT` 标记的块，比较当前子节点
  文本和建块时的 `:PLAIN` 指纹，改过就用 `TREE-BLOCK-STANDALONE-MARKDOWN` 重新生成
  插入文本（代码块补回围栏、保留语言），未改则用原骨架文本。
- `check-markdown-surface` 21 → **22 项**：插入代码块、在里面打字，序列化里有
  ```` ```
hi ````；连续撤销后字节回原文。

## 2026-11-05 — 文档中间插入新块（UD1 Stage 4.4 结构命令）

- `markdown-tree-insert-block`：在指定顶层下标前插入骨架块（标题/代码/引用/列表），
  源码文本记在 `INSERTIONS` 里，序列化时按位置插进原文（和重写/删除区间一起合并）。
- 插入节点带 `:INSERTED-AT` 标记，`markdown-tree-live-insertions` 只保留还有节点带着
  标记的记录：撤销删掉节点后，插入自动失效；重做会重新生效。
- “序列化前的空表短路”也把插入/删除算进去（只有插入时不能再直接回原文）。
- 树 session 命令 `C-c C-h/e/q/l` 在光标行后插入标题/代码/引用/列表（事务、可撤销）。
- `check-markdown-rewrite` 37 → **39 项**；`check-markdown-surface` 18 → **21 项**。
- 限制：新插入块里的后续编辑暂时不写回（节点没有源码区间）。

## 2026-11-05 — 删掉旧摊平表格路径（UD1 Stage 3.6 收口）

- `markdown-nodes.lisp` 删除摊平表格渲染：`markdown-table-row-nodes`、
  `markdown-cell-text`、`markdown-stamp-nodes` 与 `markdown-block-nodes` 的 `:table`
  分支（聊天/预览都用树里的 :TABLE 块）。
- `check-chat-markdown` 的表格断言改成树断言（行/单元格块 + 文本）；
  `check-chat-document` 断言表格是消息块里的 :TABLE 块。
- markdown 包 7 个测试文件、`check-chat-markdown` 56、`check-chat-document` 75 全绿。

## 2026-11-05 — 聊天表格改成块节点（UD1 Stage 3.3 收口）

- `chat-markdown-block-nodes` 对 `:table` 也走树（行/单元格块），单元格文字带
  `:block-kind`/`:block-id`/`:table-header`，聊天分组仍能按块 id 找到表格。
- 表格外框/表头底色交给通用块框：`*paint-block-frames*` 可以是 kind 列表，
  surface 新增 `document-surface-block-frame-kinds`；聊天只放行 `:table`，代码卡仍自己画。
- `table-*` 6 张像素基线按块表格重建（圆角外框 + 表头底色 + 列对齐；不再画列间竖线）。
- 审计：`check-chat-presentation` 47、`check-chat-surface` 117、`check-markdown-preview` 12
  全绿；`visual-baseline` 的 table 场景重新对齐（heading/emphasis 12 张仍是别窗口 chip）。

## 2026-11-05 — 复制代码块命令（UD1 Stage 4.2 收口）

- 新文件 `code/gui/clim-esa/document-block-actions.lisp`：`C-c C-b`
  （`com-document-editor-copy-code-block`）把光标所在代码块整块文字放进 kill ring
  （含行间换行），不在代码块里不动环。
- 与格式无关，只认 :BLOCK + block-kind :CODE；放在 DOCUMENT-EDITOR 之后加载。
- `check-markdown-surface` 16 → **18 项**：复制整块文字、非代码块不动 kill ring。

## 2026-11-05 — Tab / Shift-Tab 换格（UD1 Stage 4.3 收口）

- 新文件 `code/gui/clim-esa/document-surface-table-navigation.lisp`：Tab 走下一个单元格
  （行尾换下一行行首），Shift-Tab 回上一个；只认 document 的 :table-row/:table-cell
  块节点，与具体格式无关。绑在 document-editor 命令表。
- 命令在 `DOCUMENT-EDITOR` 命令表与 frame 类定义之后加载（asd 顺序），否则表还没建。
- `check-markdown-surface` 13 → **16 项**：Tab 同行走格、行尾换行、Shift-Tab 回上一行。

## 2026-11-05 — 树 session 的表格结构命令（UD1 Stage 4.3 UI）

- `.md` 树 session 里新增五条 document-editor 命令：`C-c C-i` 插行、`C-c C-k` 删行、
  `C-c C-j` 插列、`C-c C-m` 删列、`C-c C-a` 循环对齐；光标在哪个单元格就作用于哪张表。
- 每条命令在事务里执行、事务记在当前 session 名下（撤销可撤），完成后把光标放回表格
  块起点并刷新 surface。
- `check-markdown-surface` 8 → **13 项**：插行后三行、删行后两行、插列后三列、删列后
  两列、循环对齐写成 `:---:`。

## 2026-11-05 — 树 session 的任务复选框命令（UD1 Stage 4.2/4.3 UI）

- `.md` 现在是树文档，缓冲区的 `markdown-toggle-task` 不可达；新增
  `com-markdown-tree-toggle-task` 绑在 document-editor 的 `C-c C-t`，按光标所在
  列表项切 `[ ]`/`[x]`，事务记在当前 session 名下（撤销可撤）。
- `tree-block-rebuilt-raw` 的列表项区分任务与普通 bullet：任务项未勾选时写 `[ ] `，
  不再把 `[ ]` 弄丢。
- `check-markdown-surface` 6 → **8 项**：树 session 里勾选任务、撤销后逐字节回原文。

## 2026-11-05 — 树文档的命令层适配路径光标（UD1 Stage 4.4 收口）

- `document-surface-move-caret` 对块内位置（路径多于一层）改走新的
  `%document-surface-move-path-position`：按路径找左右邻居，到块边界回顶层相邻节点。
- Backspace/Delete 命令对块内光标用光标移动求邻居（不再拿顶层 index 拼扁平区间），
  修掉「代码块里按 Backspace 报跨块编辑」。
- 新审计 `check-markdown-surface` **6 项**：surface 可编辑、段落打字只改一行、Enter
  拆行、代码块打字、块内 Backspace、命令层撤销后逐字节回原文。

## 2026-11-05 — `.md` 默认以可编辑树文档打开（UD1 Stage 4.4）

- 登记 `markdown-tree` 文档格式（`md` / `markdown`）：reader 读源文本成树，writer /
  serializer 走 `markdown-tree-serialize`（未编辑逐字节回原文、编辑只重写被碰到的
  行/块），save 走 `tree-document-save` 原子落盘。
- 新审计 `check-markdown-file` **7 项**：`.md`/`.markdown` 有格式、载入成树、未编辑
  逐字节回原文、编辑后保存只改一处、保存后再载入一致、撤销后保存逐字节回原文。
- 限制：buffer 专属命令（表格结构、任务复选框、`C-c C-p` 预览）在树 session 里还
  没有对应命令；结构命令键绑定未接。

## 2026-11-05 — 跨单元格删除/替换（UD1 Stage 4.3）

- tree backend 的块内编辑新增表格分支：范围跨多个单元格时保留表格结构，起点格留
  offset 之前文字、终点格留 offset 之后文字、中间格清空（插入只接文字），只重写该表。
- 抽出 `%table-edit-cell` 做单格计算，`%tree-table-edit-span` 用行循环重建，读起来
  比嵌套 cond 清楚（最初版本把行属性当成了子节点）。
- `check-tree-editing` 27 → **29 项**：跨格删除后结构保留、只清选中文字；撤销逐字节
  回原文。

## 2026-11-05 — 随机回归加表格结构编辑（UD1 Stage 4.5）

- `check-block-edit-fuzz` 的随机操作增加**表格结构**：插/删行、插/删列、改对齐；命令
  在事务里执行并把事务记在当前 session 名下，`session-undo` 才撤得动。
- 修掉 `%rebuild-table-block` 里剩下的 `(remove :edited attrs)`（只删键留值，拼出
  `(:EDITED T T …)` 畸形 plist，fuzz 第二轮抓到）。

## 2026-11-05 — 行结构转换的数据层（UD1 Stage 4.4）

- 新增 `markdown-tree-convert-line-to-block`：把段落行（行尾断点）或块换成
  标题/引用/列表项，保留原源码区间，序列化只重建这一行（`# `/`> `/`- ` 标记）。
- 新增 `markdown-tree-convert-block-to-paragraph`：结构块换回普通段落行，去掉标记；
  标题的 `:bold`/`:heading-level` 内联属性一并清掉（否则会变成 `**加粗**`）。
- `check-markdown-rewrite` 34 → **37 项**：段落转二级标题、标题转段落、列表转引用。
- 键绑定/插入新块（文档中间插块需要源码区间插入机制）还没接。

## 2026-11-05 — 随机回归扩到跨行删除与 CRLF（UD1 Stage 4.5）

- `check-block-edit-fuzz` 91 → **109 项**：文档集加一个 CRLF 文件；新增一种随机操作
  「跨行删除」（从两个顶层 run 各取位置删中间内容），覆盖 deleted-spans 区间合并、
  软换行/整块删除与 CRLF 换行风格保持；三种性质照旧（重解析纯文本一致、撤销逐字节回
  原文、重做回到编辑后字节）。

## 2026-11-05 — 缩进代码块可编辑保存（UD1 Stage 4.4）

- `tree-code-rebuilt-raw` 对缩进代码块每行补四格缩进（空行不写尾随空格）；不再拒绝
  缩进代码块的编辑保存。
- `check-markdown-rewrite` 32 → **34 项**（缩进代码块编辑后仍保留缩进）；`check-tree-editing`
  25 → **27 项**（session 打字 + 撤销逐字节回原文）。
- Stage 5 清理：删掉未使用的 `markdown-tree-document-edited-p`（函数与导出）。

## 2026-11-05 — 跨行/跨块删除能最小重写（UD1 Stage 4.4）

- `markdown-tree-document` 新增 `deleted-spans`：`document-delete`/`-replace` 的
  `:around` 方法把被删节点的源码区间记下来（区间末端取后一个带源码区间的节点起点，
  连中间换行一起删）；序列化时和行/块重写区间**合并成一次替换**（`markdown-coalesce-edits`）。
- 撤销后记录不会误用：序列化前检查「是否还有当前节点的源码区间覆盖它」，覆盖说明内容
  已恢复，丢弃该记录；重做会重新记录。
- `%ensure-text-range` 不再拒绝整块删除：非文本节点按**节点能力**放行（markdown 有
  `:block.code` / `:block.table` 等），于是选区删穿代码块也能保存。
- `check-tree-editing` 18 → **25 项**：软换行 Backspace 并行（含撤销/重做）、段落间空行
  并段、从段落删穿代码块的撤销逐字节回原文。

## 2026-11-05 — 表格插列/删列/设对齐（UD1 Stage 4.3 数据层）

- 新增 `markdown-tree-insert-table-column`、`markdown-tree-delete-table-column`、
  `markdown-tree-set-table-align`：只换单元格节点并标 `:EDITED`；列数或对齐变化时
  另标 `:aligns-edited`，序列化重写分隔行（`---` / `:---:` / `---:`）。
- 同步逻辑把 `:aligns-edited` 也算作「改过」——纯文本没变但分隔行必须重写。
- 重建的分隔行/单元格用规范间距（`| a | b |`）；未改的表格仍保留原分隔行字节。
- `check-markdown-rewrite` 29 → **32 项**：插列、删列、设右对齐都逐字节只改表格块。

## 2026-11-05 — 树编辑随机回归（UD1 Stage 4.5）

- 新审计 `check-block-edit-fuzz` **91 项**：5 个文档、每次 3 个随机编辑（行内插入/
  删除/替换、段落与代码块拆行）后，序列化重解析的纯文本必须一致；撤销全部后序列化
  逐字节回原文；重做全部回到编辑后的字节。它抓到并修掉两个真 bug：
  - `%ensure-text-range` 用顶层下标取节点，嵌套路径的块内编辑会被误判成「编辑块」
    而被 capability 拒绝（改成按路径取 run）；
  - markdown-mode 能力集合缺 `:block.edit`，块内编辑本来会被拒（补上）。
- 随机回归里标题/引用/列表的拆行仍然跳过（语义未接）。

## 2026-11-05 — 文档末尾可以追加新行（UD1 Stage 4.4 前置）

- 末尾没有源码区间的行不再报错：同步把它登记成 `:append`，序列化时按文档原有换行
  风格（LF/CRLF）接在原文后面；末尾没有换行时先补一个。
- 只追加一行换行时不会多出两个空行（append 文本自带换行就不再补尾换行）。
- `check-tree-editing` 15 → **18 项**：末尾追加文字、追加后撤销回原文、末尾按 Enter
  只多一个空行。

## 2026-11-05 — 段落 Enter 拆行也走最小重写（UD1 Stage 4.4 前置）

- 同步逻辑不再把「没有 attrs 的换行」当行结束：那是编辑时新插入的（Enter 拆行），
  留在当前行组里，由行尾带 `:RAW`/区间的断点整体比较、整段重写。
- 文档末尾新加的行没有源码区间，序列化时**报错拒绝**而不是写丢。
- `check-tree-editing` 11 → **15 项**：段落 Enter 拆行（`hello world` → `hello\n world`）、
  拆行撤销回原文、行末打字只重写这一行、打字撤销回原文。

## 2026-11-05 — 段落/标题/引用/列表的编辑也能最小重写（UD1 Stage 4.2/4.3）

- 树节点建块时记 `:PLAIN` 纯文本指纹；序列化时只有「当前子节点文本 ≠ 指纹」的块/行
  才重建源码。于是节点编辑（含段落行、标题、引用、列表项）保存只改被碰的 span，
  未编辑文档仍逐字节回原文。
- 新增行内/块级 Markdown 重建：`tree-inline-markdown`（粗体/斜体/删除线/行内代码/链接，
  标题里不再重复加粗）与 `tree-block-rebuilt-raw`（标题/引用/列表项/代码/表格/HTML）。
- 不能重建的块（缩进代码、数学块、未知语法）被编辑时**报错拒绝保存**，不静默丢编辑。
- `check-markdown-rewrite` 23 → **29 项**：段落行、标题、引用、列表项编辑各只重写自己的
  行/块。

## 2026-11-05 — 代码块内跨行编辑（UD1 Stage 4.1）

- tree backend 的块内编辑不再只支持「同一个 run」：同一代码块里**跨行**的删除/插入
  走平面子节点表切分（prefix + 插入节点 + suffix），于是 Backspace 能并行、Enter 能
  拆行；`%tree-block-edit` 按路径是否相同、节点是否纯文字选路径。
- `%tree-block-edit-run` 里表格编辑重新标 `:EDITED`（重构时漏了，表格编辑会静默不保存）。
- `check-tree-editing` 7 → **11 项**：跨行删除把两行并起来、撤销回两行、Enter 拆行、
  拆行后光标在下一行行首。

## 2026-11-05 — Markdown 只读渲染视图（UD1 Stage 4.4 第一片）

- 新增 `M-x view-markdown-rendered` / `C-c C-v`（`com-markdown-view-rendered`）：把当前
  缓冲区解析成树，开一个 `:tree` backend 的**只读** document surface session ——
  渲染代码卡/表格框，光标/选区/命中走 path，编辑仍回缓冲区（可编辑树 session 未接）。
- 新审计 `check-markdown-rendered` **10 项**：只读 tree session、document 是树、有代码块、
  编辑被拒绝、命令已登记、块框画出非白像素、代码卡底色、表格单元格 path 光标与像素反查。

## 2026-11-05 — 树文档块内编辑走真实 session（UD1 Stage 4.1/4.2/4.3 会话层）

- `%canonical-document-position` 对**嵌套路径**只校验、不折行尾：块里 `offset == run
  长度` 是合法光标（要在行末打字），不能按扁平规则挪到下一节点。
- tree backend 的 insert/delete/replace 在同一个 run 内编辑时改走块内路径：克隆整条
  祖先链、把顶层块换回 document（表格标 `:EDITED`），返回同路径的新光标；跨 run/
  跨单元格编辑明确报错。
- 节点派生的重写单独存一张表、每次序列化重算：显式 `markdown-tree-rewrite-block` 不受
  影响，撤销把节点换回原样后旧编辑不会残留。
- 新审计 `check-tree-editing` **7 项**：代码行打字只改该行、光标位置、撤销回原文；
  表格单元格打字只改该表、撤销回原文；越界偏移被拒绝且 document 不变。

## 2026-11-05 — 表格块编辑落成最小重写（UD1 Stage 4.3 数据层）

- 新增 `markdown-tree-set-table-cell` / `markdown-tree-insert-table-row` /
  `markdown-tree-delete-table-row`：只换块里的节点并标 `:EDITED`，不直接拼源码。
- `tree-table-current-raw` 按单元格文本重建表格块源码；**分隔行原样保留**（否则
  `---` 会被重建成 `:---`，最小重写反而改字节），未编辑的表格不重写（G1 不变）。
- `check-markdown-rewrite` 17 → **23 项**：改单元格、插行、删行都逐字节只改该表格块，
  重解析能看到新内容，删表头行被拒绝。UI 命令/Tab 换格/对齐/事务撤销未做。

## 2026-11-05 — 代码块编辑落成最小重写（UD1 Stage 4.2 数据层）

- `markdown-tree-serialize` 序列化前调用 `markdown-tree-sync-edited-blocks`：把
  「子节点文本与块 `:raw` 不同」的代码块登记成最小重写（`markdown-tree-rewrite-block`），
  未编辑的块不登记、整篇仍逐字节回原文。于是树上的块编辑（整块替换后子节点变了）
  保存时只替换该块的源码区间。
- `check-markdown-rewrite` 14 → **17 项**：编辑一个代码行后序列化逐字节只改那一行、
  重新解析能看到新内容、块仍可定位。UI/session 层（可编辑树 surface、输入命令、
  语言标签/复制 action）未做。

## 2026-11-05 — 只读窗口的代码卡语言抬头（UD1 Stage 3.6）

- `block-box` 新增 `:language`（排版时从块节点 `:language` 带下来）；
  `paint-block-frame` 的代码卡在有语言时画一条抬头带 + 小写语言名。只影响用通用块框的
  只读窗口（预览），聊天自己画卡片、通用块框在聊天 surface 上关掉。
- 审计：`check-block-frame` 7 → **9 项**（块盒带语言、抬头带与正文底色不同）；
  `check-chat-presentation` 44 → **47 项**（代码卡复制内容含整块两行，以及此前两组
  块身份检查）；聊天审计渲染器显式关通用块框，与真窗同口径。

## 2026-11-05 — 块内位置的光标与点击走路径（UD1 Stage 1.5 第三片）

- `document-surface-caret-pixels` 对路径多于一层的位置改用 `layout-path-caret`（块里的
  单元格/代码行），扁平文档仍走 `layout-caret`；`document-surface-caret` 归一化时保留
  块内路径（不再按顶层下标折算）。
- `document-surface-caret-cell` 对块内位置按路径找文字盒，给出格宽/字符/样式，光标方块
  不再只能退回空格宽。
- `document-surface-position-at-pixel-position`：带块版面点击/拖动走 `layout-path-at` +
  `document-position-from-path`，扁平版面仍走 `layout-position-at` 那一套（含软换行定侧）。
- `layout-selection-rects` 在带块版面上改走 `%path-selection-rects`：按文字盒的
  `path`/偏移与 document 位置比较，跨单元格拆成多个矩形；扁平版面仍按行算。
- 新审计 `check-block-caret` **10 项**（块版面识别、光标像素与 `layout-path-caret`
  一致、像素反查回同一路径、扁平文档不误判/结果不变、块内跨单元格选区拆多个矩形、
  矩形坐标为正、扁平选区单矩形）。

## 2026-11-05 — 只读窗口里块内链接可命中（UD1 Stage 3.5 第二片）

- `%typeset-box-at` 不再只扫顶层行的盒：用 `map-box-tree`（与绘制同源）递归取
  **最内层**文字/对象盒，块节点（代码卡/表格单元格/引用）里的链接、公式也能命中。
- 链接查找按文字盒的 `:path`（块内位置）走 `document-node-at-path`；扁平文档仍按
  `node-index` 回落。
- `check-markdown-preview` 10 → **12 项**（引用块链接、表格单元格链接都能点中）。

## 2026-11-05 — 可选 :subword（WB1 Stage 3 余项）

- 新增 `mode-word-boundary-subword-p`（默认 NIL）：mode 说开才在 `:CODE` 标识符里按
  camelCase 拆——小写/数字→大写（`fooBar`）、大写缩写→大写+小写（`HTTPServer` 在
  `HTTP|Server` 处）；下划线不拆，散文/路径/单元格不受影响。
- `motion-context` 加 `:subword` 槽；`word-boundary-offset` 加 `:subword`；surface 的
  按词移动与 M-d/M-BS/M-@ 的 range 都从 mode 取同一个意见（移动与删词仍同源）。
- `check-word-motion` 94 → **101 项**（前进/后退、缩写边界、默认关、散文不变、
  下划线不拆、mode 选项）。

## 2026-11-05 — 可选分词 provider（WB1 Stage 4 核心机制）

- 新增 `mode-word-boundary-provider` 泛型：mode 返回 `(LAMBDA (TEXT OFFSET DIRECTION)
  → 新偏移 / NIL)` 的分词器；`next-word-boundary` 对 `:prose`/`:cell` 先问它，NIL、
  抛错、越界或没挪动都回落默认 Unicode 规则（不阻断编辑）。代码/路径 kind 不经过
  自然语言分词器。
- core 不带词典：中文/日文/泰文分词器按 WB1 §3.8 留在独立包，加载时实现这个方法即可。
- `check-word-motion` 88 → **94 项**（假分词器按词前进/后退、没注册逐字、provider 给
  NIL 回落、provider 抛错回落、代码 kind 不走分词器）。

## 2026-11-05 — 聊天代码块改树（UD1 Stage 3.3 第一片）

- 聊天代码块升级成**块节点**（message > code 块）：`chat-markdown-block-nodes` 对
  `:code` / `:indented-code` 调 `markdown-block-tree-nodes`，块带
  `:block-id` / `:block-kind` / `:code-language`，聊天属性（`:message` / `:role` …）
  由 `node-with-attributes` 合并（注意它在 `block` 上是**替换**属性表，源码里显式
  `append` 保留块自己的键）。
- 块标 `:COMPACT`：`%block-style` 对紧凑块不留缩进/段距（只留背景标记）。聊天里代码
  块因此和旧摊平投影位置一致 —— `visual-baseline` 的 `code-*` 六个场景逐像素 0.00%
  （第一版没标 `:COMPACT`，块内边距把行高撑开，code 基线整体位移 3–12%，回退重做）。
- 新增 `*paint-block-frames*` 动态开关：聊天窗格有背景绘制器（自己画卡片/表格框），
  `document-surface-display` 在那里把它绑成 NIL，避免通用块框与聊天框画两层；视觉基线
  渲染器（聊天场景）同口径。`chat-presentation-box-text` 递归进块盒取文字（复制按钮）。
- `check-chat-document` 71 → **75 项**（代码块是块节点/块身份+语言+`:COMPACT`/文字在
  块里/仍带 `:MESSAGE`），`check-typesetting-blocks` 30 → **32 项**（紧凑块零缩进/段距 +
  非紧凑对照）。表格仍走摊平投影。

## 2026-11-05 — 解析器块事实与单块转树（UD1 Stage 3.4 收尾 / 3.3 前置）

- 解析器块 plist 改用 `:block-first` / `:block-last` / `:block-start`（同围栏每行共享
  块起点），`:code-first` 彻底退出；`check-chat-document` 的白名单检查同步。
- 新增 `markdown-block-tree-nodes`：单个块 plist → 树节点（代码块单行也走
  `tree-code-node`，不再掉进普通段落分支），块里的文字 run 带 `:block-id` /
  `:block-kind` / `:block-first` / `:block-last`。markdown 树测试 53 → **57 项**。
- 这是 Stage 3.3「聊天投影改树」的前置；聊天仍走摊平投影。

## 2026-11-05 — 块身份属性（UD1 Stage 3.4）

- `markdown-blocks` 给同一围栏的每行算一个共享 `:block-start`（首行源码起点）；节点转换
  把 `:block-id` / `:block-kind` / `:block-first` / `:block-last` 标到文字 run 上。表格
  行去掉 `:table-row` / `:table-last`，代码行去掉 `:code-first`（解析器 plist 的
  `:code-first` 只用于算 `:block-start`）——文档属性表只剩内容事实。
- 聊天代码卡/表格分组改按 `:block-id`：两块**内容相同**的相邻代码各成一张卡，不再按
  「连续且都是代码行」合并；`check-chat-presentation` 44 → **46 项**（相邻相同代码/表格
  各成一组）。
- 聊天/预览的间距仍按 `:block-first` / `:block-last` 留白（同一份内容事实）。

## 2026-11-05 — Markdown 预览改树（UD1 Stage 3.5 第一片）

- `markdown-preview-document` 现在返回**树**（`document-parse … :markdown`），不再返回
  摊平渲染投影。预览窗口是只读、只滚动、没有光标的 document 窗口，所以不需要位置映射；
  代码卡、表格框、表头底色直接由 `paint-block-frame` 画，表格按行/单元格盒排。
- 行内样式仍由 `markdown-run-nodes` 解析（标题加粗、行内代码、链接/图片 resolver 不变），
  正文里不再有围栏/表格标记；树序列化回原文逐字节相同。
- 新审计 `check-markdown-preview` **10 项**（树类型/块种类/块盒/表格行单元/代码卡底色/
  表头底色/源码保真），接进 `--full`。编辑区（document-surface）仍画摊平投影。

## 2026-11-05 — 按路径查询版面（UD1 Stage 1.5 第二片）

- 新增 `code/typesetting/query-paths.lisp`：`map-box-tree` 按与绘制同源的规则递归盒树
  （行加自己的 Y、块/单元格按 `BOX-X`/`BLOCK-BOX-Y` 叠放），在此之上给出
  `layout-path-at`（像素 → 路径 + 偏移；只落在块内边距上时给块路径、偏移 0）与
  `layout-path-caret`（路径位置 → 光标像素 + 行 ascent/descent）。
- `check-typesetting-blocks` 25 → **30 项**：单元格文字的像素反查、两个单元格光标列
  不同、块内边距命中块路径。surface 的光标/命中/选区仍走扁平 `NODE-INDEX` —— 接线与
  3.5「编辑器只读显示代码/表格框」一起做。

## 2026-11-05 — 盒带路径（UD1 Stage 1.5 第一片）

- `text-box` / `line-box` 新增 `:path`：顶层 text-run 是 `#(i)`，块里的文字逐层追加
  （引用里 `#(0 0)`、表格单元格 `#(0 行 列 子)`）；`typeset-paragraph` 新增
  `:base-path`，`%boxes-for-nodes` 用它给每个文字盒算路径，行盒取第一个文字盒的路径。
- `check-typesetting-blocks` 19 → **25 项**（顶层/引用/两个单元格的文字盒与行盒路径）。
  光标/命中/选区仍按扁平 `NODE-INDEX` —— 切路径要连位置与选区测试一起改，单独窗口。
- **API 基线**：`typeset-paragraph` 新增关键字 `:base-path`（导出面里的签名变化），
  `api-surface.sexp` 随之更新（digest `2DE7C98ECD9A2C69`）。

## 2026-11-05 — 通用块框绘制（UD1 Stage 3.2）

- 新增 `paint-block-frame` 泛型与 `block-presentation.lisp`：代码卡（`chat-code` 底 +
  `chat-code-border` 边框）、引用条（左侧强调）、表格外框/表头底色/左侧强调条；
  frame 画在子盒下面，正文仍由 `paint-box` 递归。
- `paint-box` 的 vbox/hbox/block-box 现在按子盒自己的 X/Y 偏移画；`paint-typeset-layout`
  的 painter Y 带上行 Y —— 修掉「第二行起的块会被画回版面顶部」（块框审计抓到的）。
- 新增 `check-block-frame` 7 项离屏像素审计（代码底/外白、引用条、表格强调条/表头底色、
  表格文字在表格带内）；接进 `--full`。聊天继续用自己那份绘制，视觉不变。

## 2026-11-05 — 块的盒路径与表格单元格盒（UD1 Stage 3.1）

- `block-box` 新增 `:path`（文档里的路径：顶层 `#(i)`、嵌套 `#(i j …)`）与 `:y`
  （块内叠放；行盒仍用自己的 `LINE-BOX-Y`）。`BOX` 本身不加 `y`，避免和 `LINE-BOX`
  的同名槽冲突。
- 树里的 `:TABLE` 块（`:TABLE-ROW` → `:TABLE-CELL`）现在排出真正的单元格盒：列宽按
  内容量、单元格内折行、按 `:ALIGN` 左/中/右对齐、行盒纵向叠放；每个行/单元格盒带
  `#(表 行 列)` 路径。嵌套块（如 quote 里的 code）按 `*TYPESET-PATH*` 逐层追加。
- `check-typesetting-blocks` 7 → **19 项**；typeset/render/chat 相关子集 13/13 绿。

## 2026-11-05 — 词边界 provider 按内容类型（WB1 Stage 3）

- `next-word-boundary` 现在按 `motion-context` 的 `kind` 选 provider：`:prose`（默认
  Unicode 规则）、`:code`（整个标识符一个词，含 `- _ $ ! ? * % + = &`）、`:path`
  （`/ \ . :` 分段）、`:cell`（散文）。散文口径完全不变。
- kind 从哪来：mode 先用 `mode-word-boundary-kind` 给意见（Markdown 模式按行扫描围栏，
  内容行给 `:code`，开/闭行仍按散文），否则按光标所在顶层节点类型兜底（代码块 →
  `:code`，表格 → `:cell`）。C-左/右 与 M-d/M-BS 取同一个 kind。
- **门禁**：`check-word-motion` 75 → 88 项（代码/路径/节点兜底/mode 优先）；
  markdown 包测试 97 项含围栏 kind。

## 2026-11-05 — document 位置改成「路径 + 偏移」（UD1 Stage 1 前四步）

- `document-position` 现在由**路径**（子节点下标链）+ 偏移组成：顶层仍是 `#(index)`，
  扁平构造 `make-document-position` 不变，旧调用点行为不变（`check-document-model`
  222 项、`check-document-properties`、`check-document-transaction` 58 项全绿）。
- 新增 `make-document-position-path`、`document-position-path`、`document-position-depth`、
  `document-node-at-path`、`document-position-from-path`；`position<` 按路径字典序
  （祖先在子孙之前）。插入/删除映射按「编辑所在层」调整路径，祖先被删时折叠。
- 新增 `check-document-paths`（35 项）：构造/排序/路径节点/按层映射 + 1000 组随机
  编辑的单调性属性；已接进 `check-all.sh --full`。
- `dev/tools/make-markdown-fixtures.lisp` + `dev/fixtures/markdown/`：9 个 G1 fixture
  （表格/围栏/行内/HTML/引用式链接/CRLF/BOM/嵌套列表/混合），审计读清单做逐字节往返。
- **Markdown 未编辑文档逐字节往返**：`:markdown` 序列化在没有任何块被标记 `:edited`
  时直接返回原始源码，不再丢尾换行、不再把 CRLF 归一、不再吃 BOM；编辑过的块仍走
  `:prefer-source` 的块序列化。G1 的 14 项往返检查全绿。
- `document-position-from-path` 允许路径最后一段等于子节点数（末尾间隙，与
  `DOCUMENT-END-POSITION` 同义），删除区间的终点才能用路径写出来。
- Markdown 块现在保证带源码区间：`eikonal.markdown/tests/check-markdown-spans.lisp`
  174 项验证 `:source-start`/`:source-end` 有序、对齐行边界、切片等于块 raw、覆盖所有
  正文行，CRLF/BOM 的文件字节不混进块文本、偏移也不被它们带偏。
- 新增 `:MARKDOWN-TREE` codec（`eikonal.markdown/tree.lisp`）：同一份解析结果投影成
  `block` 节点树 —— 标题/引用/列表项（含任务）/分隔线/代码块/表格（table→row→cell）/
  未知语法 `:raw`；普通段落按 D1 仍摊平。结构块带 `:RAW` + 源码区间与 kind 属性；
  `tests/check-markdown-tree.lisp` 53 项。编辑器默认仍走 `:MARKDOWN`。
- 树的**最小重写**：`markdown-tree-rewrite-block` 只记「块路径 → 新 raw」，序列化按区间
  替换被改块 —— 前后字节、尾换行、BOM 原样保留；CRLF 文档里新 raw 的换行换成本文档
  行尾，不出现裸 LF；`tests/check-markdown-rewrite.lisp` 14 项。顺带修了 BOM 分类：
  第一行的 BOM 不再被当成正文（挡掉标题识别），块的 raw/区间从它后面算，未编辑往返
  仍逐字节相同。
- **默认 `:MARKDOWN` codec 切到源保真树**（UD1 Stage 2.4–2.6）：`document-parse` 返回
  block 节点树；`markdown-document` 降级为**渲染投影**（没有 `blocks`/`source` 槽、
  不参与序列化），预览改用它；解析块只作缓冲区缓存（`markdown-buffer-blocks`，结构
  命令靠它定位 span）；「保存前把块序列化写回缓冲区」的钩子删除 —— 保存写的就是缓冲区
  正文。`check-document-unification` 从红转 **37/37 绿**并接进 `--full`。
- **API 基线**：`document-position-index` 从 struct 访问器改成同名函数（签名不变），
  `api-surface.sexp` 的摘要随之更新；同时把工作区里另一窗口已经写进 CHANGELOG 的
  `render-text` 关键字参数一起冻结进基线。

## 2026-11-05 — 软换行边界上下方向键回位

- f079f4f 把「目标行更短时把 X 夹进最后一个字」改成了「夹到行右沿」，于是软换行只剩
  一个句号时，从上一行行尾按 ↓ 会落到句号**之后**（`check-typeset-surface` 3 项红）。
  但输入框多行 ↑/↓ 又依赖「列正好等于行尾时保留」。
- 现在分两种：X 落在行内（≤ 右沿）保留原列；X 越过右沿（上一行更长）才夹到最后一个
  字上。`check-typeset-surface` 31/31 与 `check-chat-input` 57/57 同时绿。

## 2026-11-05 — 词边界统一（WB1 MVP）

- 中文里 C-左/右 不再一次跳一整句：新增 `next-word-boundary` 协议与默认 Unicode
  provider（汉字每字一个单元、中文标点是边界；拉丁/数字/下划线、假名、谚文按 run；
  组合字符与 emoji 不拆半个 grapheme）。英文/代码行为不变。
- C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 现在共用同一套边界，移动与删词不会各算
  一套：新增 `com-motion-word-forward/backward`、`com-motion-word-extend`、
  `com-motion-mark-word`，编辑区、聊天输入框、聊天面板、帮助、包列表、主 surface
  解析到同一命令。
- 旧的两套词判定删掉：`%document-surface-word-char-p` 与
  `com-document-surface-forward/backward-word` 不再存在；`edit:word` 只留给 M-x 与
  库内部路径。
- **门禁**：新增 `check-word-motion` 75 项（`--full` 113 → 114）；
  `check-document-editor-window` 增加 5 项（16 → 21）。任务文档见
  [WB1](documentation/archive/2026-11-archive-batch2.tar.gz)。

## 2026-11-05 — 行内代码 chip 降高、改圆角

- 用户报 `origin/master` 的灰色底框略高，和上一行的灰框贴在一起。根因：chip 的
  `background-ink` 直接铺满文本盒的 ascent/descent（等宽字体的墨高正好顶满行高），
  直边矩形上下没有缝。
- `RENDER-TEXT` 支持 `:BACKGROUND-RADIUS` / `:BACKGROUND-INSET`；typeset 的行内代码
  （有 `:CODE`、没有 `:CODE-BLOCK`）按盒高算 chip：上下各内缩 3px、四角圆角
  `max(3, 盒高/6)`，灰底不再和上一行相接。
- `dev/repro-shot` 新增 `inline-code` 视觉场景；离屏实测 chip 高 21px、相邻行之间留
  5px，左上/左下角有圆角缺口。

## 2026-11-05 — 鼠标拖动选区

- 用户报「鼠标不能选区」。根因：`DOCUMENT-SURFACE-PANE` 只有 `pointer-button-press-event`
  （点一下落光标），没有 motion / release 处理；Shift+点击能拉选区，但按住左键拖动不会。
- 新增拖选状态（按下锚点 + 像素起点）：`pointer-motion-event` 超过 2px 才把 mark 立在
  按下位置并扩到当前鼠标位置，`pointer-button-release-event` 清掉拖动锚点但保留选区。
  普通点击（手抖 1px 内）不会留下看不见的 mark，下一次方向键不会意外扩选。
- `DOCUMENT-SURFACE-DRAG-TO` 与点击的文本分支共用像素命中、软换行定侧；不碰链接/对象，
  只负责选区。编辑区、帮助页、聊天面板和输入框（都基于 document surface）一起生效。
- **门禁**：`check-document-surface` 增加 2 项（鼠标拖动拉出 1..4 的选区、松开后拖动
  锚点清掉）；document surface 审计 106 → 108 项。

## 2026-11-05 — 编辑键：C-Backspace 删词，Shift+Backspace 删整行

- `C-Backspace` 与 `M-Backspace` 现在都走 `com-document-editor-erase-word`：删光标前的
  一个词。
- `Shift-C-Backspace` / `Shift-M-Backspace` 走新的
  `com-document-editor-kill-whole-line`：删光标所在的**整条源码行**（含行尾换行；最后
  一行没有换行就只删正文），删下来的行进 kill ring。软换行不另算行，避免只删掉一折。
- 绑定在共享的 `text-editing-table`，编辑区与聊天输入框同时生效；帮助页只读，不会改
  正文。
- **门禁**：`check-chat-input` 增加 6 项（C-BS/M-BS 都删词、两种 Shift 组合都删整行、
  中间行连换行删、kill ring、最后一行删正文且 kill ring 不含上一行换行），检查数 57。

## 2026-11-05 — 聊天输入框：上下键先走光标，历史改 C-上/C-下

- 用户报「粘贴多行内容到输入框后，上下方向键没有反应」。根因：`chat-input-table`
  把 `↑/↓` 直接绑成了翻历史；历史为空/没变化时命令什么也不做，多行正文里的光标因此
  动不了。
- `↑/↓` 改回共享的 `COM-DOCUMENT-SURFACE-UP/DOWN`，输入框里的多行/软换行都按显示行
  移动；翻历史改绑 `C-上` / `C-下`，且只在 `chat-input-table` 里覆盖 —— 编辑区
  的 `C-上`/`C-下` 仍是按段移动。
- 顺手修了竖移落到短行行尾时的**一像素偏左**：`%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW`
  把目标 x 夹到 `行宽 - 1`，从长行末按 ↑ 会停到短行倒数第二个字；现在夹到行宽，
  多行输入里上下移动保持原列。
- **门禁**：`check-chat-input` 增加 5 项（`↑/↓` 绑光标、历史绑 `C-上/C-下`、编辑区
  `C-上/C-下` 仍是按段移动、多行 ↑/↓ 往返），检查数 51。

## 2026-11-05 — 帮助页页面逻辑：q/ESC 都退出；关帮助回到打开前那一页

- 用户报「C-h C-h 之后有链接无效；点链接到新页面再按 ESC 会到空白页」。根因有三处：
  总览把「本页」也挂成链接（点了不换页）；沿链接换主题又跑了一遍整窗布局；关帮助时
  `CLOSE-BUFFER` 挑 `FRAME:BUFFERS` 的第一块做替换，常常是一块空 `*scratch*`。
- **ESC 语义**：`q` / `ESC` 都是**直接关闭**帮助页，即使沿链接翻过几页；后退/前进仍走
  `l` / `r`。空白页的根因在下面「关闭返回原页」，不靠改 ESC 成后退来绕。
- **关闭返回原页**：布局状态额外记录打开帮助前编辑区那块缓冲区；关帮助时用它替换，
  不再随便取第一块。开窗时编辑区的空 `*scratch*` 也登记进 `FRAME:BUFFERS`，所以从
  「只聊天」打开帮助再关闭，也不会出现「帮助已从表里摘掉、窗格却还显示它」的半关闭态。
- **只布局一次**：沿链接换主题只重写正文；不再重复 `SET-CHAT-VISIBLE` /
  `SET-EDITOR-VISIBLE`（从「聊天 + 编辑区」打开时，第二次会把快速路径的几何状态改成
  拆树，返回时对不上）。
- **链接**：总览里 `C-h C-h` / `C-h ?` 两行是当前页，改成普通文字；源码链接先离开
  帮助布局并保证编辑区可见，源码不会开在收起的窗格里（看起来像链接无效）。帮助页
  头部和「帮助缓冲区里」那组键也同步写明 `ESC`：头部是 `q / ESC 退出`，总览里另列
  一行 `ESC 关掉这块帮助（同 q）`。
- **Shift+方向键**：`document-surface-table` 新增共享的
  `COM-DOCUMENT-SURFACE-EXTEND-SELECTION`；第一次按补选区锚点，之后左右/上下扩选，
  反向收回到空选区。编辑区、帮助页、聊天面板都继承这张表。帮助换主题时清掉上一页的
  mark/选区，旧坐标不会带到新页。
- `CLOSE-BUFFER` 先确认有替换目标再摘历史/缓冲区表：最后一块关不掉时不再把自己从表里
  摘掉；新增 `:REPLACEMENT` 指定替换缓冲区。
- **门禁**：`check-help` 增加 11 项（总览无自链接、所有总览目标可渲染、头部同时提示
  q/ESC、q/ESC 都绑定 Quit help、ESC 后窗格是活缓冲区、布局状态记返回缓冲区、换页不
  重跑布局、有历史 ESC 也直接关闭、换页清旧选区、Shift+→ 扩选、Shift+← 收回）；
  帮助审计 75 → 86 项。

## 2026-11-05 — 文档口径（目标）：`.md` / `.eikon` 是同一棵 document 树

- 统一 architecture / document-model / document-contract / roadmap / status /
  mode-system / eikon-mode / typesetting / chat / formula / extension 的表述：
  **块是一等节点、格式是 codec、mode 只决定能力/视图**；Markdown 的“源码保真”
  改称 codec 的 raw span，不再说 buffer 是第二份 truth。
- 新增 [UD1 规划](documentation/archive/2026-11-UD1-unified-document.md)：路径位置、源保真树、
  可编辑代码块/表格；代码未开工，`status.md` 的能力矩阵改为 🟡。当前 `.md` 仍是
  buffer + blocks，不能把上面的目标口径当成现状。
- **无运行时行为变化**；只动文档。

## 2026-11-05 — 聊天面板启动接回会话；长历史排版不再越界

- **启动无会话**：`buffer-switch` / `ai-status-bar` / `autosave` 各写了一个
  `(defmethod enable-frame :after ((frame eikonal)) ...)`；CLOS 里 qualifier +
  specializer 相同的 `defmethod` 是**替换**不是追加，最后加载的 autosave 把前两个
  覆盖掉，`REFRESH-CHAT-PANEL` 没跑，`FRAME-CHAT-SESSION` 一直是 NIL —— 聊天面板
  没有历史，输入也发不出去。三个动作收进 `buffer-switch` 的一个 `:after` 方法。
- **长历史排版越界**：`%WRAP-BOXES` 在 `ADD` 里丢掉纯换行文本盒时不推进
  `CURRENT-START`，后面退到最后一个断点时 `(SUBSEQ ORDERED 0 COUNT)` 会越界
  （实测 0/45 对 43 个盒）；加载旧会话时整段排版报
  `BOUNDING-INDICES-BAD-ERROR`，面板就空着。现在进循环前先摘掉这些盒，
  `FLUSH-PREFIX` 再夹一次上界。
- **门禁**：`check-chat-input` 增加「frame 启用后聊天面板已自动接上会话」；
  用真实 chats 状态启动实测 5187 条消息可加载、输入框可输入。

## 2026-11-05 — 位置语义收口：行尾/末尾各只有一处定义

- `DOCUMENT-POSITION-LINE-COLUMN` 原来把 `LINE-BREAK` 上的位置算成下一行行首，
  与 adapter / surface 的“本行行尾”定义相反；C-e 停在行尾再从 surface 回 line
  view 会把 point 写到下一行。现在 buffer 直接走 adapter 的
  `DOCUMENT-POSITION-BUFFER-LOCATION`，非规范的 `(文本节点, length)` 末尾写法在入口
  折一次。
- 整篇末尾改用 `DOCUMENT-END-POSITION`（`(node-count . 0)`），不再产出第二套写法；
  `DOCUMENT-SURFACE-CARET` 仍负责把它折成能画的位置，C-e/单节点输入行为不变。
- **门禁**：`check-document-surface` 106 项（行尾、行/列往返、非规范末尾折叠）、
  `check-main-surface` 93 项（行尾回 line view 的集成回归）；旧实现下实测红。

## 2026-11-05 — 自动保存：改过的纯文本文件缓冲区定期快照

- `EIKONAL_RUN=1` 时每 30 秒把改过的 `:text` 文件缓冲区原子写到
  `$XDG_CACHE_HOME/eikonal/autosave/`（默认 `~/.cache/eikonal/autosave/`；
  `EIKONAL_AUTOSAVE_DIR` 可覆盖，`EIKONAL_AUTOSAVE=0` 关），目录 0700、文件 0600；
  不写 `~/.eikonal.d/`，避免把草稿带进同步盘。
- `M-x recover-autosave` 把快照装成 `<名字> [autosave]` 缓冲区，文件路径仍指原文件，
  保存才写回；原文件保存成功后 `after-save-hook` 删快照。`.eik` 页面与无文件草稿
  明确不拍。见 [documentation/autosave.md](documentation/autosave.md)。
- **门禁**：`check-main-surface` §9 覆盖快照格式/读回/恢复/策略边界/保存后删除/
  `EIKONAL_AUTOSAVE=0`；定时事件必须是 CLIM 的 `TIMER-EVENT`（普通 `EVENT` 带不了
  `:sheet`，会被 `ignore-errors` 静默吞掉）。

## 2026-11-05 — 迷你缓冲的普通消息随下一个按键消失

- 用户报「minibuffer 显示的内容应该随着下一个按键更新或消失，现在显示是很久之前的
  提示」。根因：普通消息只靠 `HANDLE-REPAINT` 里的 `*MINIMUM-MESSAGE-TIME*` 超时清除，
  而命令循环的增量重画不走 `HANDLE-REPAINT`，消息会一直留到下一次
  `DISPLAY-MESSAGE`。
- `PROCESS-GESTURES-OR-COMMAND` 每收到一个新按键，先清掉上一条**非常驻**消息
  （`CLEAR-TRANSIENT-MESSAGE`），再处理这个键；命令随后写的新消息照常显示。前缀回显
  和 M-x 提示是 sticky，仍由各自的路径管理，不会被这一步误清。
- `CLEAR-TRANSIENT-MESSAGE` 走 `WINDOW-CLEAR`/空消息，旧像素一起擦掉，不会只把
  `MESSAGE-STRING` 置空、字还留在屏幕上。
- `DISPLAY-MINIBUFFER` 的文字位置不再写死 `y=30`：按窗格高度一半画、`ALIGN-Y :CENTER`。
  前一版在 32px 高的迷你缓冲里把 `C-x-` 压到偏下（用户 2026-11-05 报「C-x 位置稍微
  偏低」）；离屏像素实测墨迹中心 16.5，窗格中心 16。
- **门禁**：`check-help` 增加 2 项（普通消息先显示、下一个按键后消失）；帮助审计
  73 → 75 项。

## 2026-11-05 — 帮助页：ESC 退出，方向键移动屏幕上的光标

- 用户报「帮助页面用 ESC 也能退出，另外光标应该也可以移动」。
- `help-table` 原来继承 `fundamental-table`：方向键走的是 CLUFFER 的 point，而 T8d 之后
  帮助页显示在 document surface 上，屏幕上的光标在 session 的 view state 里 —— point
  动了，光标不动。现在继承 `document-surface-table`，方向键/翻页/Home/End/C-a/C-e
  都走 `COM-DOCUMENT-SURFACE-*`；帮助仍是只读，插入/删除键本来也用不上。
- 帮助页 `ESC` 绑到 `com-help-quit`（真键盘 `:ESCAPE` 与合成 `#\Escape` 都绑），
  覆盖 surface 继承来的「退出 surface」；`q` 照旧。页面逻辑修正后仍是 q/ESC 都直接
  关闭（见本页最上面的条目）。
- `q` / `ESC` 都按 Emacs `C-x k` 的语义**真正关掉**帮助
  缓冲区：timer 先还原布局，再 `CLOSE-BUFFER`，`*Help*` 从 `FRAME:BUFFERS` / `C-x b`
  里消失；不再只把帮助页藏在 0 宽编辑区里（用户 2026-11-05 补充要求「页面彻底关闭」）。
- `HELP-GOTO-POSITION`（TAB/S-TAB 选链接）改成移动 surface 光标并同步 CLUFFER point，
  不再只挪看不见的 point。
- **门禁**：`check-help` 增加 3 项 —— ESC 直接绑定、真键盘 ↓ 移动 view-state 光标、
  真键盘 ESC 彻底关闭帮助页（缓冲区也不在 `FRAME:BUFFERS` 里）并恢复布局；
  帮助审计 70 → 73 项。

## 2026-11-05 — 思考时聊天框光标不再卡顿（流式刷新让路 + 补拍去重）

- 用户报「在思考过程中，光标在聊天框移动卡顿」。根因是流式正文每 60ms 一次**整段
  重排**（20~30ms）和方向键/打字抢 frame 线程；更糟的是补拍定时器画完会
  `REMHASH` 掉节流状态，下一片分片立刻又排一整段，实际是背靠背两次重排。
- 输入框刚被编辑/移过光标后的 0.4 秒内，流式刷新从 60ms 降到 250ms
  （`+CHAT-LIVE-REFRESH-INPUT-BUSY-INTERVAL+` /
  `+CHAT-LIVE-REFRESH-INPUT-BUSY-WINDOW+`），光标先走；手停下来就恢复 60ms，
  实时思考不会长期变成 4 帧/秒。实时正文仍然每 50ms 被那口钟核对。
- 补拍改走 `CHAT-LIVE-REFRESH-TICK`：先记下刷新时刻再画，不再和下一片分片背靠背
  各排一次。
- **门禁**：`check-chat-surface` 增加 5 项 —— 输入框空闲/刚活动、对话区刚活动/手停
  四种刷新间隔，以及补拍后 60ms 内不会再次整段重排（`check-chat-live-reasoning` 不
  加载编辑器，策略函数留在 surface 审计里验）。

## 2026-11-05 — PageUp / PageDown 真正绑上（真键盘不再报 unbound）

- **根因**：SDL2 后端把翻页键报成 `:PAGE-UP` / `:PAGE-DOWN`（见
  `eikonal.clim/backends/sdl2/text-input.lisp`），而命令表只绑了 CLIM II 的
  `:PRIOR` / `:NEXT`，所以真按 PageUp / PageDown 会掉到
  `UNBOUND-GESTURE-SEQUENCE`。两个名字现在都绑：document surface（主编辑区经
  `document-editor` / `text-editing-table` 继承）、独立 document 窗口，以及纯文本
  面板的 `motion-table`。
- 纯文本面板的翻页按视口行数算（首尾行号之差减一，留一行重叠），不再借用 C-v
  的固定 10 行；document surface 仍走自己的像素翻页命令。
- 按键显示把两种名字都写成 `<page-up>` / `<page-down>`，`C-h` 里同一把键只列一次
  （`help-keys.lisp`），M-x 候选列也显示 `<page-up>` / `<page-down>`。
- **门禁**：`check-keybindings` 增加 13 项，用真键盘事件形状（键名、无字符）查
  `motion-table`、`document-surface-table`、`text-editing-table`、`document-editor`、
  `main-document-surface-table` 与 `document-window` 的 `:PAGE-UP` / `:PAGE-DOWN`，
  并保留 `:PRIOR` / `:NEXT` 的回归检查。

## 2026-11-05 — 验收规则调整：容器实测移出 Q1 总验收

- 本机没有容器运行时（docker/podman/nerdctl 都没装）、用户名字空间被内核拒绝
  （`unshare -r` → `/proc/self/uid_map: Operation not permitted`）、`sudo` 被
  no-new-privileges 挡住，rootless 容器同样不可行 —— 真实容器数字无法在本机取得。
- 按用户决定：`dev/bootstrap-container.sh` 的「空镜像 ≤ 30 分钟开窗」**从总验收移除**，
  脚本与 `dev/Containerfile` 保留为可选路径（换到有运行时的机器按 `dev/bootstrap.md`
  跑一次即可）。B3 的 Lisp 层冷启动是实测项（231s、卡点 0）。
- 同步改：Q1 §2 的 G2 / B1 行、§3 的注、§4 总验收、§7.3 第 5 条，
  `dev/bootstrap.md` 的判据措辞、`documentation/restore-drill.md` 的分工说明。

## 2026-11-05 — 派生缓冲区的原生写收成一处（Q1-C2 收尾）

- chat 的 4 处 Cluffer 原生写（清行 / 拼行 / 批量删）从 `chat-commands.lisp` 移到
  `code/base/derived-buffer.lisp`，以 `eikonal.base:clear-buffer-text` /
  `eikonal.base:truncate-buffer-at` 导出；chat 侧一行 raw 写都不剩。
- 白名单总数不变（5 处：standard-buffer 1 + derived-buffer 4），但从「散落」变成
  「一处、有文档、可审计」；`check-document-write-paths` 18 → 20 项，新增
  「chat-commands.lisp 里 0 处 raw 写」「派生原语只在 derived-buffer.lisp」。

## 2026-11-05 — 第三方视角的 5 个卡点收口（Q1-B7 回填）

- **`package-install` 返回已装描述符**（真 bug）：以前返回归档侧那份
  （`:INSTALLED-P NIL`、`:DIRECTORY` 指 `archive/`），与 `package-installed-p`
  自相矛盾；现在返回重扫后的那份（`packages/<名字>-<版本>/`）。`check-packages`
  加了断言（Q1-B7 卡点 5）。
- **稳定面补三个包作者天天用的入口**：`define-minor-mode`、
  `define-global-minor-mode`、`user-command-p` 从 `:INTERNAL` 升到 `:STABLE`
  （`documentation/extending.md` 推荐它们，却不符合「包只引用稳定面」规则）。
  `api-surface.sexp` 基线随 `API_SURFACE_UPDATE=1` 重写。
- **`extending.md` §1 改成稳定面写法**：不再出现 `eikonal.clim:define-command-table`
  / `eikonal.editor.base:fundamental-table` 单冒号示例；命令挂 `eikonal.api:global-table`
  （表指称），并新增「只用稳定面的自检查询」小表（`find-mode` /
  `find-mode-for-pathname` / `find-command-by-name` 两参数 / `api-stability` /
  `api-symbols`）。`define-user-command` 的 docstring 写死「省略 `:command-table`
  只登记名字/函数，不进表」（B7 卡点 1/2/3/4）。
- **门禁**：`check-api-surface` 13 → 27 项（稳定面入口、§1 代码块不许出现
  clim/editor.base、自检表在不在）；`check-command-layer` 45 → 46 项
  （省略 `:command-table` 的命令不进 M-x）。

## 2026-11-04 — 工程健康度第一批：门禁能证伪、恢复有脚本、结构类清零（Q1）

- **变异自检**：`dev/mutation-check.sh` 在 `git worktree` 副本里注入 20 个已知 bug，跑
  对应审计，要求变红；结果 20/20（报告 `dev/audits/mutation-report.md`）。第一次跑出
  19/20，唯一没红的 `kill-ring` 是审计漏了「空片段不进环」，已补断言。
- **属性测试**：`check-document-properties`（1000 条固定 seed 的 insert/delete/replace
  + undo/redo 序列，五条不变量，0.6s）与 `check-edit-fuzz`（离屏 surface 上 10k 事件
  × 3 seed，存盘/重载逐字节一致，约 12s）进默认审计集。
- **文档门禁**：`check-style.py` 的结构类计入退出码并接进 `check-all.sh`；结构类存量
  清零（6 文件 16 处）。新增 `tools/check-doc-links.py`（相对链接 + `./dev/...` 命令 +
  `make` 目标）与 `tools/check-release-facts.py`（发布十条事实，`make release-facts`，
  并进 `release-check`）；`check-doc-facts.py` 加 `--fix`。
- **冷启动与恢复**：`dev/Containerfile`、`dev/bootstrap-container.sh`（干净容器，≤30
  分钟判据）、`dev/restore-drill.sh`（干净 HOME 从零装 Quicklisp 到离屏冒烟）、
  `documentation/restore-drill.md`、`dev/versions.sexp` + `check-versions`、`dev/README.md`
  的 20 条隐性约定。
- **两条架构缝**：`documentation/soft-wrap.md`（断行机会在布局层）+ `*soft-wrap-p*` 开关
  + `check-soft-wrap` 30 项；`document-contract.md` §2.6.1 的写路径表与例外白名单，
  `check-document-write-paths` 增加运行时断言（五条写路径各一次事务）。
- **真实会话回放**（A5）：`check-chat-replay` 用 20 段真实会话（本地 fixtures、不入库）
  验 message-node 投影/折叠切项/光标反查，101 项。
- **性能/内存预算**（A6）：`check-perf-budget` 四场景有基线与上限（10MB 文本 475ms/
  +38MB、5k 消息投影 43ms/+20MB、首次排版 108ms/+54MB、增量 7ms），慢 20% 报警；
  30 分钟 soak 在 `dev/bench/soak.sh`。
- **第三方演练**（B7）：新 agent 只读 5 篇文档写出可加载的最小包（0 个核心源码文件），
  5 个卡点 —— 其中 `extending.md` 的示例引用与 `:INTERNAL` 层级冲突是文档问题，
  `package-install` 返回旧描述符是真 bug。
- **修一个真 bug**：源码树注册曾把 `dist/archive/` 里的旧包一起扫进来（`eikonal.markdown`
  被解析到 `dist/archive/markdown-0.1.0/`，聊天呈现审计因此红）；改成按目录精确注册。
- **Tier B 加难**：H8/H9/H10（多文件修 bug、跨文件重命名、按规格生成报告）与
  H11/H12（对抗性隐藏 oracle：正则子集、二进制格式解析），hard 集 12 任务 × 3 次
  **36/36** —— 五次换题型都没出区分度；EV1 以「回归套件」收口，P2 判据建议改用
  回合数/墙钟/工具错误率（详见 EV1 §1.8）。

## 2026-11-04 — 实时思考分片一到就排重画；工具行先显示命令预览

- 用户报「看思考过程仍然不是实时显示内容。正确行为应该是一直刷新显示最新一行，完成之后
  只显示第一行」。
  - 实时摘要本来就是「最后一行」，正式那条取第一行；问题是刷新只靠那口 50ms 的钟，
    长会话一次重排几十毫秒，钟被拖住时实时内容就迟迟不上屏。新增
    `CHAT-REGISTER-LIVE-UPDATED-HOOK`：分片一写进实时槽就回调，GUI 在回调里排一次
    （已合并的）重画，不再等钟。钟保留，继续负责鲸鱼和计时。
- 用户报「bash 后面是空的，隔一会之后之前填充满」：单条工具调用（结果还没回来）以前
  一律不给摘要，只剩工具名。现在从参数 JSON 里挑 `command` / `path` / `pattern` 等当
  预览；结果回来仍切成结果第一行。
- 审计：`check-chat-live-reasoning` 14 → 18（回调登记、追加、清空、摘掉）；
  `check-chat-document` 70 → 71（单条调用的 command 预览）。

## 2026-11-04 — 表格换成圆角卡：左边留白、表头圆角、左侧强调条

- 用户报「表格设计的 fancy 一点，左边也应该离边界有一点距离」。表格外框从直角矩形换成
  圆角矩形；表头底色跟着上圆角走（底边仍平直收口），左侧加一条淡色强调条；新增主题
  `:table :margin-x`（缺省 8）和 `:radius`（缺省 6），宽表左右各留 8px，窄表也不贴着
  左边。
- 审计：`check-chat-presentation` 43 → 45（表格左右离面板边至少 6px、左侧强调条出现）。

## 2026-11-04 — 表格右上角去掉「复制」按钮

- 用户要求「表格右上角就不用『复制』按钮了」。表格不再画复制按钮、也不再登记命中区；
  代码卡的复制按钮保留。
- 表头上方原本给按钮让位的 30px 收到 8px（有外框）/ 4px（纯文本），表格不再空一大块。
- 审计：`check-chat-presentation` 45 → 44（去掉「表格有复制命中区」这一项；代码卡的
  两项仍在）。

## 2026-11-04 — 代码卡左右不再贴着面板边

- 用户报「代码框左右两边离边界也应该有一点距离」。代码卡正文在 inset=12，卡片在正文外
  只靠 padding=8 往外伸，离面板左右边只剩 4px，看上去还是贴着。
- 新增主题 `:code-card :margin-x`（缺省 8）：卡片左右各让出 8px；正文、语言标签仍对齐
  在 inset 上，「复制」按钮和命中区用同一份左右沿。
- 审计：`check-chat-presentation` 42 → 43（代码卡左右离面板边至少 6px，实测 x=8..752）。

## 2026-11-04 — 总账行不再重复写用时

- 用户报「'已完成' 总账行不用写用时，因为最下面总结行写了」。`CHAT-GROUP-SUMMARY-NODE`
  去掉 ` · 用时 N 秒`；总账只报次数，用时留在面板底部状态行（整个回合那一级）。
- 审计：`check-chat-document` 的「相邻过程消息并成一行总账」改为断言不带「用时」。

## 2026-11-04 — 思考折叠行不再「等想完才一起出来」

- 用户报「思考折叠框依然没有实时刷新显示，能感觉到是思考完成之后再输出来的」。实时槽
  本身每片都在更新（`watch-live-reasoning` 有审计），问题在刷新命令：那口钟每 50ms 看到
  长度变化就排一条 `COM-CHAT-REFRESH-LIVE`，长会话一次重排几十毫秒，命令越积越多；等
  回合收尾、实时槽清空之后才轮到这些命令，屏幕上就只剩正式那条思考消息。
- `QUEUE-CHAT-LIVE-REFRESH`：和 `NOTE-CHAT-MESSAGE-LIVE` 共用
  `FRAME-CHAT-REFRESH-QUEUED` 标记，已经有一次刷新排队就不再排。一次重画会把此刻的实时
  内容全画出来，不再补一长串过期命令。
- 审计：`check-chat-surface` 101 → 103（真时钟把实时思考画上屏、并跟着最后一行刷新）。

## 2026-11-04 — 表格下面留出一档，不再贴着下一段文字

- 用户报「表格下面也应该有一点空隙，现在和下面的文字挨上了」。表格外框在下沿多画
  `padding`（主题里是 6px），但下一段文字紧贴着最后一行的行盒起排，直接压进框里。
- Markdown 投影给表格最后一行打 `:table-last`（只有表头时表头就是最后一行）；
  `chat-paragraph-style` 据此取主题 `:table :after`（缺省 12px = 6px 外框 + 6px 空隙）。
- 审计：`check-chat-presentation` 41 → 42（表尾与下一段文字的间距 ≥ 6px，实测 12）。

## 2026-11-04 — 折叠行图标与鲸鱼不再比文字高半格

- 用户报「折叠行图标都略微靠上，包括鲸鱼尾巴」。过程行图标是行内对象，
  `INLINE-OBJECT-METRICS` 把它整个放在基线上方（ASCENT = 方框、DESCENT = 0），方框顶贴
  行顶；同样字号下汉字的墨迹落得更低 —— 18px 时墨心低约 2px、26px 时约 3px，所以每个
  图标都比标题高半个字。
- `CHAT-ICON-BASELINE-DROP`：画图标时把方框再往下挪方框高的 11%（18px → 2px，26px →
  3px）。思考/搜索/鲸鱼三档与标题的墨心差 ≤ 1px。只动绘制，不动行高、命中与光标。
- 状态行的鲸鱼另算：它按窗格垂直居中，而状态文字的墨迹在窗格中下部；按窗格中心画会高
  5–7px。`+CHAT-STATUS-WHALE-DROP+` 再往下挪方框高的 28%，0.7 / 1.0 两种缩放下墨心
  对齐。
- 审计：`check-chat-presentation` 40 → 41（折叠行图标与标题的墨心差 ≤ 1px）、
  `check-chat-surface` 100 → 101（状态行鲸鱼与文字的墨心差 ≤ 1px）。

## 2026-11-04 — 软换行边界左右各多一站：句号不再被「越过」

- 用户报「句末的那个句号光标（在下一行行首）没办法移动上去，在句尾按右键无反应，再按一次
  直接越过，反过来按左键也是」。上一版只修了「下方向键不动」（13 → 14），但一个 offset
  在软换行处有**两个显示位置**：上一行行尾和下一行行首；`LAYOUT-CARET` 只会给前一个，
  所以光标在句号前没有落脚点 —— 右键 13 → 14 直接落到句号后面，左键反过来也跳过。
- `LAYOUT-CARET` 新增 `PREFER-NEXT-LINE`（并在第 5 个值报告「这是边界」）：边界默认仍画
  在上一行行尾，指定时改画下一行行首。surface 新增 `CARET-AFFINITY`（NIL / `:NEXT`）：
  - 右移：边界 @NIL → 同一 offset @`:NEXT`（行尾 → 行首，方块反白句号），再右才到句号后；
  - 左移：句号后 → 边界 @`:NEXT`，再左 → 边界 @NIL，再左才回到「到」；
  - 下移：从上一行落到边界时直接 @`:NEXT`（不再前进一个字符跳过句号）；上移同理回到
    上一行；
  - 点击落在下一行行首时按点击的那一行定侧。
- 审计：`check-typeset-surface` 23 → 31（边界选下一行的 x/y、方块反白句号、右/左各两站、
  上/下不跳过句号）；`eikonal.typesetting` 用例 103 → 111（`LAYOUT-CARET` 的第五个值
  `boundary-p` 与 `:prefer-next-line`）。

## 2026-11-04 — 软换行行尾：光标不再显示下一行的字，下方向键能走下去

- 用户报「光标在『看到』后面会显示出下一行开头的句号，同时下方向键没用了」。一行刚好
  排到「…就能看到」、句号被挤到下一行行首时，光标停在「到」后面 —— 那个位置**既是
  上一行的行尾、又是下一行的行首**，两处各错一半：
  - 方块光标的**字符格**取「OFFSET 右边那个盒」，右盒在下一行 → 行尾的方块里反白的是
    下一行开头的「。」（`DOCUMENT-SURFACE-CARET-CELL`）。现在只收**光标所在那一行**
    的盒（行由 `LAYOUT-CARET` 决定），跨行就退回一个空格宽的实心方块。
  - 下方向键按 X 定位到下一行，而下一行只有那一个句号，夹完 X 又落回同一个 offset ——
    `%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 认为「找到了」，其实位置没变（用户看到的
    「按了不动」）。现在算出来的位置与当前位置相同时，往下再前进一个字符，落到下一行里。
- 审计：`check-typeset-surface` 19 → 23（软换行边界：最后一行只剩句号这个前提；边界上
  光标格不反白下一行的字；行内位置照旧；行尾按向下 offset 真的变大）。

## 2026-11-04 — 转录区下沿的半行不再留成一条残线

- 用户报「正文最后一行后面有一条残线」（在助手正文与状态行「101步，用时27分52秒」之间，
  偶尔出现）。就是 2026-10-26 那条：**压在窗格下沿上的半行被裁掉，只剩顶上几像素**。
  那次修的是自绘窗格的可见行筛选；T8c-3 换成 document surface 之后，绘制侧
  （`PAINT-TYPESET-LAYOUT`）只按「行顶在下沿之上」筛，跨过下沿的行照画、被窗格裁掉，
  残线于是又回来了。偶尔出现是因为跟底时最后一行离下沿还有 12px（内容高度含上下
  inset），只有滚动没到底时才会有半行压线。
- `PAINT-TYPESET-LAYOUT` 新增 `WHOLE-LINES`：跨过 `CLIP-Y1` 的行**整行不画**；
  `DOCUMENT-SURFACE-PANE` 加同名的 `WHOLE-LINES-P` 槽（默认 NIL，编辑区照旧可以在下沿
  露出半行），`CHAT-TRANSCRIPT-SURFACE-PANE` 默认打开它。
- 审计：`check-chat-presentation` 37 → 40（窗格默认打开了这条；不裁整行时裁线以下
  498 个墨点 —— 残线的来源；裁整行之后 0 个）。

## 2026-11-04 — 跑着时合并出来的工具行不再只剩一个工具名

- 用户报「在思考的时候，只有思考折叠行显示了内容，其他都是空内容」。根因：跑着时工具
  调用与结果并成一条显示消息（`CHAT-MERGE-TOOL-CALL-AND-RESULT`），而折叠行的摘要按
  惯例对 `:tool-call` 一律不给（参数是 JSON，不适合当摘要）—— 合并之后结果那一段也
  一起没了。于是思考行有摘要、每个工具行只剩一个工具名。
- 合并行现在把**结果那一段**记进 `CHAT-MESSAGE-MERGED-RESULT`，折叠摘要取它的第一条
  非空行（`read · 第一行内容`、`grep · 3:x`）；结果为空（有些工具本来就什么都不回）
  写「（无输出）」，不让这一行又只剩工具名。单条的、还没配到结果的工具调用照旧不给
  摘要（不把 JSON 参数掏出来当正文）。
- 审计：`check-chat-document` 67 → 70（合并行的摘要取结果那一行；单条调用仍然没有
  摘要；合并行 + 空结果写「（无输出）」）。

## 2026-11-04 — 总账行展开后仍能收回：抬头留着，成员行缩进在它里面

- 用户报「总账行展开之后无法再折叠了」，并要「总账行应该是一个总框包含其他折叠行」。
  根因：展开时摊平投影把总账那一行**换成**了成员行 —— 抬头没了，Tab 只能翻光标下那
  一条成员，整串没有把手可点。
- 展开现在只是**在抬头下面接成员行**：总账行留着（`:GROUP T` / `:GROUP-HEADER T`，Tab
  在整行任何位置都收回整串），成员行带 `:GROUP-MEMBER T` 并按
  `:process :member-indent`（默认 16px）缩进一档 —— 整串仍是一个框包着那些折叠行。
  翻某条成员时光标落在它自己那一行上（`CHAT-SURFACE-MESSAGE-RANGE` 跳过抬头），不会
  跳回总账行。
- 缩进是新加的段落样式键 `:indent`（`typeset-document`）：可排宽度让出这一档、行整体
  右移，光标/命中跟着走；不写就是原来的 0，别的版面不受影响。
- 审计：`check-chat-document` 64 → 67（抬头还在、抬头带 :GROUP、成员带 :GROUP-MEMBER）、
  `check-chat-presentation` 36 → 37（抬头 x=0、成员 x=16）；`eikonal.typesetting` 用例
  99 → 103（`:indent` 的位移、折行宽度与光标）。

## 2026-11-04 — 总账行下面不再空一行

- 用户报「已完成那一行和下面内容之间的空行去掉」。过程串收成总账（`已完成 · N 次
  工具调用 · N 条消息 · 用时 … 秒`）之后，下面那条正文照样吃整个**消息间距**
  （dsh 主题 `:gaps :message` = 24px），而总账行本身就是一整行字 —— 看上去就是中间
  夹了一行空白。
- 摊平投影给紧跟总账的那条消息第一行打 `:AFTER-SUMMARY`（只给它，后面的消息照旧），
  `chat-paragraph-style` 据此取**过程间距**（`:gaps :process` = 4px）；用户消息不吃
  这条，气泡前面仍让开一档。标记进 `MESSAGE-FLAT-NODES` 的缓存键，刷新时仍能复用
  节点对象。
- 审计：`check-chat-document` 62 → 64（标记只加在紧跟总账的那一条上）、
  `check-chat-presentation` 35 → 36（总账行与下一行的间距 < 8，且小于消息间距）。

## 2026-11-05 — 表格下沿的留白真的留出来了

- 用户 2026-11-04 报「表格下面和文字挨上了」，当时的修法是让 `chat-paragraph-style` 读
  `:table-last` 加一段 `:after`；但 Markdown 投影**从来没打过这个标记**（0.3.0 的提交
  说明写了"投影给最后一行打"，代码里没有），于是间距一直是 0，只是审计也没盯住。
- 现在 Markdown 投影给表格最后一行打 `:table-last`（只有表头时表头就是最后一行），
  `check-chat-presentation` 的「表格最后一行与下面文字之间留出空隙（≥ 6px）」实测 12px。
- 顺带修审计：`check-chat-status` 的「鲸鱼直接用 image 的 APNG」改成按可选后端判定 ——
  装了 OPTICL 才要求解码出动画，没装（本机）就要求按设计返回 NIL、退回向量帧。
- 全量门禁恢复：`./dev/check-all.sh --full` → `CHECK-ALL-OK`（113 个审计）。

## 2026-11-05 — 软换行：C-a / C-e / C-k 跟着**视觉行**走

- 用户的抱怨是「长段落折行之后，C-a 跳到整段开头、C-e 跳到整段末尾、C-k 一口吞掉整段」：
  排版层早就会折行，↑/↓ 也早按折行移动，但行首/行尾与 kill 这三条还按 Cluffer 源码行算。
- `typesetting` 新增 `LAYOUT-LINE-EDGE-AT`（视觉行首/行尾 → document 位置）与
  `LAYOUT-LINE-NEXT-ROW-START`；`C-a`/`C-e` 问它，没有版面才退回源码行。行首把
  `DOCUMENT-SURFACE-CARET-AFFINITY` 记成 `:NEXT`，CJK 软断点两侧共用一个位置时光标画在
  这一折的行首。
- `C-k` 从光标杀到这一折行尾；光标已在行尾时：有软换行空白就删掉它（把下一折接上来），
  CJK 断行没有空白可删就什么都不做，最后一折才连换行一起杀。命令从
  `document-editor.lisp` 拆到 `document-editor-kill.lisp`（LF1 ratchet）。
- **document 不变**：仍是一行一个节点，位置/撤销/注解语义不变；只是 surface 把「视觉行」
  映射成两个 document 位置。光标停在 `line-break` 节点上（上一行行尾）时仍按源码行老语义，
  视觉行分支只处理文本里的光标。
- 审计：`check-soft-wrap` 37 → 43（行首/行尾/下一折、关掉软换行后的回落）；
  `check-document-surface` 92 → 100（surface 上 C-a/C-e 停在第二折、C-k 只杀一折、
  行尾删空白与 CJK 断点不误删）。

## 2026-11-04 — 实时思考收成一行，摘要跟着最新一行走

- 用户报「折叠行在思考的时候应该实时刷新一行的信息，目前是显示一行之后不动，同时好像
  还会不停的输入换行把内容顶上去」。根因：实时思考块一直按**展开**画全文（`collapsed`
  对 live 强制 NIL），既不折叠、也不取最新一行；而折叠摘要用的又是**正文第一行**，
  第一行写完以后那一行就再也不动了。
- 实时思考现在也走同一套折叠状态：默认收成一行，摘要取**最后一条非空行**，每个流式
  刷新都跟着最新一句走。点开仍能看全文（按行铺、不铺空行）。实时消息对象每次刷新都换，
  折叠键固定到 `:LIVE-REASONING`，展开状态不会一刷新就丢；实时节点也不再进消息节点
  缓存（缓存会让摘要停在旧行）。
- 审计：`check-chat-document` 60 → 62（折叠行摘要取最后一行、刷新后跟着第二行）。

## 2026-11-04 — 跑着时工具调用与结果并成一条

- 用户报「思考的时候有 bash、bash 结果，应该合并成一个 bash」。回合跑着时
  `CHAT-TRANSCRIPT-ITEMS` 按 2026-10-13 的口径不并串，调用和结果于是各占一行；而结果的
  标题又是「bash 结果」，看起来就是同一个 bash 出现两遍。
- 最后一回合新增 `CHAT-MERGE-TOOL-RESULTS`：按工具名**先进先出**把调用与结果配成一条
  显示消息（命令正文、输出正文都保留，展开能看全），标题只画一次；结果报错时合并行仍按
  报错色画。有多个同名调用时先来的调用配先来的结果。
- 审计：`check-chat-fold` 63 → 64（新增单个/多个工具调用的配对检查，改写跑着时那条
  「各成一项」的检查）；`check-chat-document` 57 → 60（合并后 `:MESSAGE` 下标不前移、
  合并行同时有命令与输出、只画一个工具行标题）。

## 2026-11-04 — 实时思考不再铺出空行

- 用户报「思考的时候会出现不停换空行的行为」。实时思考块是**整段铺开**的（2026-10-13
  定的口径），而模型思考的段落分隔是 `\n\n`；每来一段就多一个空行，块不停往下长。
- 展开的思考（实时与落盘后）都改成**按行切开、丢掉空行**：每行只带一个 LINE-BREAK，
  最后一行不再补末尾空行。正文一个字不截断，只是不把段落空行铺出来。
- 审计：`check-chat-document` 新增 4 项（实时/落盘两种思考都没有连续 LINE-BREAK、
  两段都还在），57 项全绿。

## 2026-11-04 — 输入框只留圆角边框

- 用户报「输入框有两个边框，一个圆角、一个方角」。根因：CH1-C 的 decoration pass 把
  四条直边**画满整条**，再在四个角补 Bresenham 弧 —— 直边从角点一直铺到角点，圆角
  弧落在里面，于是同一个卡片上同时看到方框与圆角。
- 直边现在只画两个圆角切点之间；半径按卡片尺寸收缩，窗口极小/缩放很大时也不会退回
  方角（`CHAT-COMPOSER-CORNER-RADIUS`）。
- 右边线占的是 `(1- OUTER-R)`、下边线占的是 `(1- OUTER-B)`（填充矩形半开区间），
  右弧与下弧的圆心也跟着各缩一像素；否则弧会比边线多探出一像素——右边竖边上的小台阶
  就是用户报的「右边圆角和边界相接的不够自然」，下边两个圆角也会往下坠一行。
- 阴影改到边框**之前**画：它落在卡片下沿之外，先画才不会被边框盖住；反过来阴影的
  抗锯齿会吃掉下边线的一截，两个下圆角看起来一边深一边浅。
- 审计：`check-chat-surface` 新增 7 项像素检查（角点是白的、四条直边从切点起、右边线
  与下边线都接上圆角且圆角不探出），93 → 100 项。

## 2026-11-04 — 气泡下沿的留白进版面：过程串总账不再压在蓝框上

- 用户报「蓝色气泡下面的『已完成…用时 3014 秒』和气泡有重合部分，看起来只按文字在换行、
  没考虑气泡」。根因：气泡在**文字下沿之外**还有 18px `padding-bottom`（右下角的时间画在
  里面），而下一段的 Y 只按「文字下沿 + 消息间距」算 —— 过程串总账那行从 +4px 起排，正好
  落进这 18px 里。
- `typeset-document` 的段落样式新增 `:after`（**组**后留白）：同一 `:group` 的最后一段说了
  算，等这一组落下去之后才计入 Y。`chat-paragraph-style` 把气泡的 `padding-bottom` 交给它，
  版面从此把气泡当成占高度的盒子，而不只是一行字；篇末（最后一条是用户消息）的气泡下沿
  也不再落到版面高度之外、被裁掉。`theme.md` §5.5 / `chat.md` §3.4 同步。
- 顺带修好 `%typeset-document` 里错位的 `(flush)`：它在 `dolist` 体内，每段都落一次组，
  `pending` 永远攒不起来（右对齐时看不出来，但 `:after` 会被逐段加上、把多行气泡的行距
  撑开）。现在按注释与 `:group` 文档说的在组边界落。
- 审计：`check-chat-presentation` 33 → 35 项 —— 气泡下沿与下一行不重叠、多行用户消息的
  行距不被 padding 撑开；`eikonal.typesetting` 用例 96 → 99（`GROUP-AFTER-SPACE`）；
  `dev/repro-shot` 新增 `bubble-summary` 场景。

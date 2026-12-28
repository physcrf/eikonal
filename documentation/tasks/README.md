# 任务

> 状态：current；最后核对：2026-12-28。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [CF1 聊天失败面与工具反馈优化](CF1-chat-failure-feedback.md) | in-progress | 2026-12-28 立案并开工：CF1.0 333 failed；CF1.1 source-outline/editor-state（16/0）；CF1.2 page-set-node 页面块（10/0）；CF1.3 命令/按键发现（17/0）；CF1.4 读桥 FIFO/BUSY trace（13/0）；CF1.5 符号/包失败下一步（8/0）；CF1.6 相对源码路径/未打开缓冲（4/0）；CF1.7 RESTART_REQUIRED 工具结果与 pending 清单（14/0）；CF1.8 中断回合黄色恢复说明、副作用工具结果即落盘（8/0）；test 388/0、smoke 25/0。余 CF1.9 服务预检见任务页。 |
| [APP1 顶层 Chat / Editor App](APP1-chat-editor-apps.md) | completed（待效果确认） | 2026-12-27 完成：frame 内 Chat / Editor 各一个单例 app，状态由各自 app 拥有、frame 兼容访问器委托；两类可同时显示，标签/分窗/多会话只在 app 内；三个新探针 52/0，`make test` 388/0、`make smoke` 25/0；真实窗口手试待作者确认。 |
| [ME2 数学编辑的原子/子环境边界](ME2-math-atom-container-boundary.md) | completed（待效果确认） | 2026-12-27 完成单切片：角色表 authority、TEXT/UPRIGHT/LDELIM 包装叶、显式虚拟/已物化 gap、统一塌缩/物化与消费者收口；新探针 56/0，数学/排版/全量无新增失败；真实窗口手试待作者确认，详见任务页 §5。 |
| [TB1 标签页系统](TB1-tab-system.md) | completed（待效果确认） | 2026-12-27 实现 frame 级页面标签表与默认始终显示（一张也显示）的标签条：buffer/tree/builder 页面统一入表、命令/清单/后台自动保存与视图快照；离屏探针通过，作者试用反馈后已改默认策略，待复验。 |
| [RD8 公式编辑刷新性能（重开 RD1.3 未达标项）](RD8-formula-edit-refresh.md) | completed（待效果确认） | 2026-12-25 完成 RD8.0–8.4 核心：公式键入/删除接回局部行带；真实 SDL、虚拟 pending、结构命令/模板/焦点与 presentation 回归探针通过；完整论文基准记录在任务页 §5，规模布局的分配/GC 优化记 roadmap RD9。 |

2026-12-21：此前全部已完成任务（DE1、DE2、DD1、SE1、SE2、MF1、MF2、RD2、RD3、RD4、LQ1）已按规则清理：
任务页从本目录删除、从索引移除；历史见 git 提交历史。
`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录。

当前队列：CF1（design）、APP1、ME2、RD8、TB1（均 completed，待效果确认）。
2026-12-23：REL1、MC1、RD6、CL3、CL2、CL1、MD1、RD5 已确认完成，按规则从本目录
删除并从索引移除；历史见 git 提交历史。

2026-12-25：新建 RD8（design）并登记；公式键入/删除刷新从旧 RD1.3 未达标项重新立案，
详细规划见 [RD8-formula-edit-refresh.md](RD8-formula-edit-refresh.md)。

2026-12-25：审查 RD8 与当前队列；补上连续键入尾帧基准、band 指标、buffer 前端与
公式插删/Tab 入口范围。基线复跑仍红（display 键入 55/67ms、删除 61/166ms）；
`make test` 388 项、NB1 模型/frame、Loom 模型、NB3 UI、`make doc-refs` 通过；未改生产代码。

2026-12-25：NB1、NB2、NB3 已确认完成，按规则从本目录删除任务页、从索引移除；
历史见 git 提交历史。当前队列只剩 RD8。

2026-12-25：RD8 实现与验证完成，标为 completed（待效果确认）；直接/真实 SDL/结构命令
探针通过，完整论文基准见任务页 §5；论文规模布局的分配/GC 后续记 roadmap RD9。

2026-12-25：新建 ME1（design）并登记；数学编辑检查发现 cell 路径/空槽/光标侧/
document gap/缓存 key/source-box 多套口径，规划与切片见
ME1 数学编辑 cell 模型统一。

2026-12-25：审查 ME1；确认现有 cell 本体、canonical gap 已有规则且当前工作树已有
ME1.1/1.2 原型；复跑 typing-engine 53/2、cell-invariant 1904/13、input 455/3、
inline 9/1（input 新增一项来自未提交原型的 BIG 算符格红灯）；未改生产代码。开工前
需作者确认删除意图表、cell/caret 口径并固定基线。

2026-12-25：作者确认 ME1：删除语义选 A、边界按建议，技术口径全部接受，不新增数学
测试门禁；保留工作树原型、修掉 BIG 算符格回归后提交 `5564bb8b`，literal delimiter
测试按新口径更新。复跑 typing-engine 53/2、input 456/2、cell-invariant 1904/13、
inline 9/1；`make test` 388/0。

2026-12-25：ME1 实现与验证完成；主实现 `cda9c134`、探针校准
`4c3b8537`、单格塌缩/gap 收口 `f0ef714f`。数学检查与相关探针全绿（cell-invariant 1926/0）；typesetting 678/0、
`make test` 388/0、RD1/RD8 公式 21/0（p95 16–18ms，band 全命中，full/fallback 0）。
RD8 完整论文探针两遍 6/0（7398 节点 / 2552 公式；no full/fallback）。
`check-cross-block-edit-repaint` 的事务嵌套红灯在 `86914d8f` 同样失败，另行保留。
用户确认直接删除 ME1 任务页，效果后续如有问题再重新开单；历史见 git。

2026-12-27：新建 TB1（design）并登记；参考 Nyxt 的 buffer 模型设计 frame 级标签页系统，
未改生产代码。待作者确认标签条是否进入首批、`C-x C-f` 是否总是新标签、关最后一个标签
是否以 scratch 接替后开工。

2026-12-27：TB1 实现完成；作者确认标签条进入首批（默认 ≥2）、`C-x C-f` 总是新标签
（已打开则切回）、关最后一张以 scratch 接替。新 `tabs.lisp` / `tab-bar.lisp`，页面入口、
清单、`FRAME:BUFFERS` 投影、自动保存、聊天清理与窗口几何已接线；删除旧 buffer-only
命令与 `FRAME-BUFFER-HISTORY`。`make test` 388/0、`make smoke` 25/0；
`check-tabs-frame` 28/0、`check-tab-bar` 23/0、`check-tabs-overlays` 13/0、
`check-tabs-help-full` 6/0。离屏 frame 与合成鼠标/截图通过，真实窗口手试待作者确认；
详见任务页 §5.5。

2026-12-27（复核）：作者实际打开单个文件时看不到标签条，确认希望一张标签也显示。标签条
默认策略改为 `:always`（编辑区可见即显示）；`:auto` 保留 ≥2 的旧行为，`:never` 保留始终
隐藏，`cycle-tab-bar-visibility` 按 always → auto → never 循环。标签条探针增加“一张文件
标签仍显示”的断言与截图；`make test` 388/0、`make smoke` 25/0、`make doc-refs` 0 失败，
`check-tabs-frame` 28/0、`check-tab-bar` 25/0、`check-tabs-overlays` 13/0、
`check-tabs-help-full` 6/0。真实窗口待作者复验。

2026-12-27：新建 ME2（design）并登记；审查删格输入修复后暴露的原子/子环境边界，
发现 TEXT/UPRIGHT 双套叶路径、根/单格塌缩与空槽塌缩 caret 多套口径；规划在单次实现
内收口（节点角色表、包装叶 path、显式 gap、统一塌缩/落 caret helper），未改生产代码。
作者 2026-12-27 已按推荐值确认三项模型选择（TEXT/UPRIGHT 包装叶、gap 仅由删除产生、
literal delimiter 作原子格），暂不开工；详见
[ME2 数学编辑的原子/子环境边界](ME2-math-atom-container-boundary.md)。

2026-12-27：审查 ME2；复跑 cell-invariant 1923/0、cell-delete 12/0、cell-prepend 19/0、
bs-undo 10/0、backspace-caret 10/0、backspace-splice 5/0、symbol-delete-whole 5/0、
glyph 16/0、typing-engine 53/2、formula-input 436/23，`make test` 388/0、doc-refs 0；
三项模型选择与问题描述成立。发现 §3.3 的 `(parent-path,index)` 在剩余格本身是容器时与
已物化序列撞义（`(seq (seq a b) c)` 删 c 后键入 x 当前得 `(seq a x b)`）、§3.1 角色表
不能以 `*node-head-names*` 为枚举源且未列全节点类、§4.1/§4.2 漏 gap 的 caret 绘制/
选区/导航/undo 消费者与“剩余容器格”等探针；已写入任务页 §3/§4/§8，状态仍为 design，
暂不满足开工条件。未改生产代码。

2026-12-27：ME2 实现完成，标为 completed（待效果确认）；节点角色表覆盖全部 math-node
子类，TEXT/UPRIGHT/LDELIM 包装叶与 source path 落地，显式 virtual/materialized gap
（删除/塌缩/物化、EMPTY 填槽、SPACING 过滤）与 gap 生命周期/caret/点击/选区/快照/
undo/粘贴消费者收口，移除旧 insert-before 特判；新 check-math-cell-boundary 56/0，
cell-invariant 1889/0（TEXT/UPRIGHT 字符串参数不再计 cell 路径）、cell-delete 12/0、
caret-selection 24/0、cell-prepend 19/0、bs-undo 10/0、inline backspace 10/0 + 5/0、
arrow-entry 离屏 frame 通过；`make test` 388/0、`make typesetting-test` 6461/0、
`make smoke` 25/0、doc-refs 0；formula-input 436/23、typing-engine 53/2 仍是旧名字
期望。真实窗口手试待作者确认；详见任务页 §5。

2026-12-27：新建 APP1（design）并登记。作者确认 frame 内 Chat 和 Editor 各一个
单例 app（Chat 只能激活一个，Editor 也只能激活一个），**不是**两者互斥；两者可
同时激活/显示，现有并排保留。命名采用 `app`（`frame` 是顶层窗口，`pane` 是 CLIM
组件）；Editor 内部保留 TB1 标签/多分窗，Chat 内部保留多会话。规划 app 对象与
state ownership、app root/chrome、单例强制、焦点/可见性/快捷键行为保持和后续
边界；实施切片 APP1.0–APP1.4、验证矩阵见
[APP1-chat-editor-apps.md](APP1-chat-editor-apps.md)。同日复核撤回初稿里「两者只能
留一个」的互斥方案。生产代码未改。

2026-12-27：APP1 实现完成，标为 completed（待效果确认）。新增 `top-level-apps.lisp`，
frame 只留共享服务与 Chat/Editor 两个 app 引用；Chat/Editor 状态全部收进 app 对象，
旧访问器委托。单例构造约束、可见性独立、focus-memory、app root 接线完成。新探针
`check-app-singleton` 21/0、`check-app-ownership` 17/0、`check-app-behavior` 14/0；
`make test` 388/0、`make smoke` 25/0；既有 tabs/focus 探针通过。真实窗口手试待作者
确认，详见任务页 §9。

2026-12-28：新建 CF1（design）并登记。作者要求查看 eikonal 最近几天的 chat、找出 failed
的地方并把完整规划写进 tasks。按 2026-12-24–12-28 的 12 个 eikonal chat 存档（11 个
非空，2026-12-28 10:29 快照 297 条 `:ERROR-P T`）规划：P0 为 `source-outline` 提示
与 schema 一致性（17）、`page-set-node` 接受页面块（8–10）、命令可调用面与命令/按键
发现（约 10）、编辑器读取桥超时/忙（45）；P1 为符号/包可发现性（62）、缓冲区未打开
（18）、`RESTART_REQUIRED`（19）、会话持久性、子代理/服务预检。生产代码未改；详见
[CF1 聊天失败面与工具反馈优化](CF1-chat-failure-feedback.md)。

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在索引登记。
- 远期、暂不执行的方向记在 [roadmap.md](../roadmap.md)，不要建任务页；确定开工时
  再从路线图转为任务并登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
- 任务效果确认后（或 `dropped`）：从本目录删除任务页、从索引移除，
  不建 `archive/`、不打包；历史查 git 提交历史。

# 任务

> 状态：current；最后核对：2026-12-28。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [ME3 数学输入的光标单值与叶内编辑地址](ME3-math-input-caret-edit-address.md) | completed（待效果确认） | 2026-12-28 开工，2026-12-29 收尾：小组 A/B 症状修复、DEL/壳塌/行高盒/undo 光标、文档边界与叶内算符决策已落地；`formula-edit-state` 的 path/offset/at-start/gap 收成单个 `formula-caret`，undo/redo 与 focus 快照共用；`/` 与 Unicode 关系/算符走叶内 offset 切开（字面符号/关系原子/ASCII 算符节点），叶尾保留旧行为；`=` 间距按 TeX thickmuskip 不动，`expr` 无独立键表。`check-me3-math-input` 28/0、`check-me3-double-caret` 3/0、`check-formula-caret-selection` 24/0、`check-formula-undo` 17/0、`check-formula-cell-delete` 12/0、`check-math-cell-boundary` 56/0、`make test` 388/0、`make doc-refs` 0。 |
| [CR1 条件恢复债务与吞错审计收口](CR1-condition-restart-debt.md) | completed（待效果确认） | 2026-12-28 实现：审计脚本分生产/测试口径；A 组权限/保护路径/证据 fail-closed 或报告，B 组回滚失败收集到 `:failed`/`:partial`，C 组公式与编辑主路径失败上抛/回滚，D 组派生显示报告并重试；生产 `SWALLOWS 849/849 debt=0 unannotated=0`、`TESTS 35/35`，探针 8/10/2/21/24/42 件全绿，`make test` 388/0。 |
| [RG1 自修改注册表的快照与回滚](RG1-registry-state-rollback.md) | completed（待效果确认） | 2026-12-28 实现：selfmod state provider 框架（顺序快照/逆序恢复/失败聚合）+ 7 个真实注册表 provider（mode/hook/file-type/document-format/page/document-object/command-keybinding），repair-attempt 失败时独立恢复并报告 REGISTRY COVERAGE；探针 23/0、既有 repair/self-mod 探针通过、`make test` 388/0。 |
| [PD1 泛型协议与多参数方法发现](PD1-protocol-method-discovery.md) | completed（待效果确认） | 2026-12-28 实现：`lisp-methods` 改为 class-compatible 候选（`specializers`/`class`，eql 为 unknown），补泛型 lambda list/文档/方法组合，新增 17 项 core 协议目录与 `extension-points :protocols`；探针 29/0、`make test` 388/0、`make tool-surface-check` 通过。 |
| [HN1 eikonal.harness 原生 Lisp 演进](HN1-harness-native-lisp.md) | in-progress | 2026-12-28 立案，2026-12-29 完成 HN1.0–HN1.2：新增 `docs/native-contract.md`、冻结 dsh 上游一致性、复跑 audit 与 stats；API 增加 driver/turn/session 入口并补齐 values；eikonal 聊天后端去掉 boot/native 直接依赖。HN1.2 新增 `turn-budget-exhausted`/`continue-turn`、模型/预算 recovery policy、turn wrapper 的 `handler-bind` 与 typed `:turn/recovery` 决策事件；eikonal 用 `compute-restarts` 经提问面板选择 restart，保留自动续跑额度。验证 harness 模块与 eikonal `make test` 388/0、`make smoke` 25/0，新探针 `check-recovery-policy` 14/0、`check-recovery-send` 12/0。HN1.3 完成：runtime-context 对象化、typed event reader 的 cons 回退移除与 handle-event 分派、instruction 的版本/baseline/change/文件/截断/渲染项记录及 skill 文件系统内部记录已对象化；全量 119/119 系统通过，getf outside allowlist 4,382 sites；agent-loop/commands 剩余 getf 属跨 seam 或持久 wire 形状。HN1.4 已完成：minimal 与 standard driver 的行树均已改由服务实例/节点元数据调度（standard driver 的 permission 与 preset 行也完成），两个 driver 的配置视图改用 `defconfig` 生成校验并公开返回 CLOS 配置对象，agent 与 host face 由服务类/节点元数据导出依赖；shell-env、session-log-deepseek、tool-bash、subagent spawn/fork、storage-json、skill-registry、spill-local、tool-skill、tool-present、persona、tool-subagent-control、spill-policy、working-directory、tool-workflow、tool-workflow-sequential、web、credentials-local、storage-domain 与 user-approval、sandbox-policy、sandbox-policy-local、workflow-ptc、bash-sandbox、bash-local、session-projection-cache、web-fetch-http、attachment-local、tool-fs、tool-web、tool-fs-search、tool-bash-persistent、tool-result-pruner、tool-jobs、skill-filesystem、token-meter、system-prompt、tools、fs-local、permission-presets、agent-instructions、tool-subagent、web-search-deepseek、llm-deepseek、session-title、jobs-local、tool-goal、session-persistence-jsonl、tool-subagent-model-selection、subagent、agent-loop、terminal-bash、goal、agent-preset-registry 模块配置已迁到 `defconfig`；并修复配置条件消息不显示字段的问题；节点依赖表已收进服务类/组合元数据；`defharness`/`defpreset` 组合宏已覆盖 minimal、standard host/agent face 与 preset 包装；共享 settings/policy schema 与 loader 动态/reload 树层保留；HN1.5.1 已落地 agent 线程与命令邮箱（runner.lisp、start-turn 提交到 agent 线程、step 边界 pump、docs/agent-thread.md）；HN1.5.2 已把同步 run-turn、取消与 eikonal 流式接入邮箱（:turn-wrapper、agent-runner-cancel、start-turn 事件泵）；HN1.5.3 已让 run-turn 对真实 agent 自动建 runner（eikonal 非流式路径随之进入 agent 线程）；HN1.5.4 已让有 runner 的 agent 跨线程 send/维护任务走邮箱（agent-when-idle 计入待处理命令）；HN1.7 完成原生不变量审计口径并退役 RH3.5 预算棘轮；HN1.6.1–HN1.6.3 完成（原生会话格式设计、`:turn/recovery` 词表修复与 roundtrip 测试、原生 v5 codec / v4→v5 migration / catalog 与 persistence 切换到 v5、dsh v4 显式导入/导出与迁移探针），全量 120/120 系统通过；HN1.5.5 进行中（第二段：one-shot 与 continuable 子 agent 独立 runner、跨线程 steer/interrupt 与线程共享测试夹具已落地；余 subagent registry 并发锁）。 |
| [HA1 eikonal.harness AI 工程化与评测](HA1-harness-ai-engineering.md) | in-progress | 2026-12-28 立案，2026-12-29 作者确认全部建议并完成 HA1.0：A/B 去掉 eikonal 写死的 max-steps 12，双方都不设 step/token 上限、每 prompt 墙钟 300s 对齐，meta 记录权限/预算，报告单列 sandbox；62 条重跑双方 62/62，`no-bash-multi-edit` 双方通过（eikonal 18 步/DSH 31 步），场景 27/27、turn-bench 0 失败。HA1.1 第一段：两个 runner 支持 `AB_REPEATS`/`--repeats`（结果带 `run`/`failure`），`report.py` 支持 pass@1/pass@k/每轮方差/失败分类；`tasks.json` 62→67（新增 long-horizon、ambiguous、failure-recovery、hold-out 与一条 multi-file），新增 `eval/ab/check-tasks.py`；合成结果与参考解验证通过；顺带修复 scenario 夹具的 spawn 服务配置（传 defconfig 对象），scenario 27/27、turn-bench 0 失败。2026-12-30 真实模型 A/B 重跑完成：67 条 × 3 次，双方 201/201、pass@3 100%、方差 0；计费 tokens 266,018/274,130，步数 811/772；新增 report-2026-12-30.md 与工具使用/最大差值两节，修多轮步数累计；HA1.3 以 DeepSeek-only 策略文档（provider-policy.md）+ standard-driver shipped-route 测试收口；HA1.5 以外部 knowledge/工具层方案（knowledge-memory.md）记录收口；HA1.6 第一段落地：host logger 的 sink/threshold/buffer-size 经 standard/minimal driver 配置暴露，日志渲染文本按会话写端规则脱敏；第二段新增 native.metrics 系统：从 durable session 事件派生 tool 延迟、token、turn 与 retry 失败类别记录给可插拔 sink，driver 增加 :metrics-sink 接线；第三段新增原生独有事件 :request/versions 记录 prompt/tool/model 版本标签，metrics 发出 :versions 记录并带到随后的 token 记录；第四段新增 :tool/timing 记录工具体 dispatch→settle 实测时长，metrics 合并为 :body-duration-ms；HA1.6 四项要求（日志/指标 sink、版本标签、延迟/token/失败类别、脱敏）均已落地并收口，OTel 后端按计划留待后续（observability.md）；HA1.2 第一段效率分析落地（efficiency-2026-12-30.md：两侧工具面 present/apply_patch 不同、prompt 725 tokens、20 工具 4,371 tokens、无 compaction、均值 tokens 更低但步数更多）；第二段工具面匹配实验（eikonal 关 present、DSH 关 apply_patch，67×3 双方 201/201，eikonal 746 步/260,218 tokens，DSH 782 步/290,505 tokens；按任务配对步数差从 +0.2 变为 −0.2、计费 tokens −150.7，t≈−4.06）收口 HA1.2；HA1.4 第一段：eikonal 侧流式/取消离屏 GUI 证据落地（dev/probes/check-chat-stream-cancel.lisp 16/16；截图 assets/screenshots/ha14-chat-stream-*.png）；余：HA1.4 的 HN1.5.5 线程安全收口（registry/inbox/pool 并发锁，归 HN1 任务页）。 |
| [IO1 行内对象内部端点的裁剪协议](IO1-inline-object-internal-trim.md) | completed（待效果确认） | 2026-12-28 实现：document 层 `INLINE-OBJECT-SLICE`、唯一 internal resolver 与同事务端点片段收口；同容器/同块跨子容器/跨块删除替换接入，同对象闭合范围 fail-closed；公式字符/复合 slice 与 copy 适配。新探针 22/0、`make test` 388/0、`make smoke` 25/0；真实窗口手试待作者确认，详见任务页 §11。 |
| [CF1 聊天失败面与工具反馈优化](CF1-chat-failure-feedback.md) | completed（待效果确认） | 2026-12-28 CF1.0–CF1.9 实现完成：source-outline/editor-state、page-set-node 页面块、命令/按键发现、读桥 FIFO/BUSY trace、符号/包失败下一步、相对源码路径与未打开缓冲、RESTART_REQUIRED 工具结果、中断回合黄色恢复与副作用结果即落盘、委派服务注入与能力预检；各探针通过（16/10/17/13/8/4/14/8/10 等），`make test` 388/0、`make smoke` 25/0；真实聊天快照与真窗/真模型手试待作者确认。 |
| [APP1 顶层 Chat / Editor App](APP1-chat-editor-apps.md) | completed（待效果确认） | 2026-12-27 完成：frame 内 Chat / Editor 各一个单例 app，状态由各自 app 拥有、frame 兼容访问器委托；两类可同时显示，标签/分窗/多会话只在 app 内；三个新探针 52/0，`make test` 388/0、`make smoke` 25/0；真实窗口手试待作者确认。 |
| [ME2 数学编辑的原子/子环境边界](ME2-math-atom-container-boundary.md) | completed（待效果确认） | 2026-12-27 完成单切片：角色表 authority、TEXT/UPRIGHT/LDELIM 包装叶、显式虚拟/已物化 gap、统一塌缩/物化与消费者收口；新探针 56/0，数学/排版/全量无新增失败；真实窗口手试待作者确认，详见任务页 §5。 |
| [TB1 标签页系统](TB1-tab-system.md) | completed（待效果确认） | 2026-12-27 实现 frame 级页面标签表与默认始终显示（一张也显示）的标签条：buffer/tree/builder 页面统一入表、命令/清单/后台自动保存与视图快照；离屏探针通过，作者试用反馈后已改默认策略，待复验。 |
| [RD8 公式编辑刷新性能（重开 RD1.3 未达标项）](RD8-formula-edit-refresh.md) | completed（待效果确认） | 2026-12-25 完成 RD8.0–8.4 核心：公式键入/删除接回局部行带；真实 SDL、虚拟 pending、结构命令/模板/焦点与 presentation 回归探针通过；完整论文基准记录在任务页 §5，规模布局的分配/GC 优化记 roadmap RD9。 |

2026-12-21：此前全部已完成任务（DE1、DE2、DD1、SE1、SE2、MF1、MF2、RD2、RD3、RD4、LQ1）已按规则清理：
任务页从本目录删除、从索引移除；历史见 git 提交历史。
`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录。

当前队列：IO1、CF1、APP1、ME2、RD8、TB1（均 completed，待效果确认）。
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

2026-12-28：新建 IO1（design）并登记。作者要求把 inline-object internal 端点的跨块删除/
替换协议写进 tasks；主方向定为 document 层唯一的 `INLINE-OBJECT-SLICE`（返回结构化
inline-object 片段 + 可选文本，显式 unsupported），`INLINE-OBJECT-COPY-OBJECT` 保留
kill-ring 契约、内部显式坐标路径退化为切片适配器；范围计划先预检两端，再扩到端点对象
节点边界，用“存活前缀 + 用户替换节点 + 存活后缀”交给现有 plan。字符/复合子式按公式
编辑器删格语义切片，同对象闭合范围另议 `SPLICE`。生产代码未改；详见
[IO1 行内对象内部端点的裁剪协议](IO1-inline-object-internal-trim.md)。

2026-12-28：审查 IO1。复跑 `check-cross-block-delete` 25/0、
`check-cross-block-replace` 5/0；另用一次性离屏 tree 探针确认：同容器 internal
端点不报错但会删整对象或静默无操作，同块跨子容器 internal 端点也会错误收口，
只有跨块入口保留了明确报错；并指出 §4.1“前缀+替换+后缀交给现有 plan”与
`%TREE-DOCUMENT-REPLACE` 的单点插入不兼容，copy 的单对象返回契约也容纳不了多片段
`OBJECTS`。已写入任务页 §1.4/§4.1/§6/§8/§9；状态仍 design，生产代码未改。

2026-12-28：IO1 实现与验证完成，标 completed（待效果确认）。`eikonal.document`
新增 `INLINE-OBJECT-SLICE`/unsupported 与 `document-resolve-internal-range`；
document delete/replace 与 tree 跨容器入口共享同一 staging；公式新增字符/复合
slice 与 copy 适配；同容器、同块跨子容器、跨块 internal 端点删除/替换接入，
同对象闭合范围继续 fail-closed；修正 nested range 的 end-boundary 注解位置映射。
新探针 `check-inline-object-internal-range` 22/0，`make test` 388/0、`make smoke`
25/0、`make test-fast`（document 515/0、typesetting 6465/0、focus 539/0）、
`make doc-refs` 0；真实窗口手试待作者确认。详见
[IO1 行内对象内部端点的裁剪协议](IO1-inline-object-internal-trim.md) §11。

2026-12-28：新建 CR1、RG1、PD1（design）并登记，来源是当天的 Lisp 特性利用审查。
CR1 收口条件/restart 债务与吞错审计：当前工作树审计为
`total=953 approved=832 debt=51 unannotated=70`，与 `error-policy.md` 的旧基线不同，
开工先重跑并分开生产/测试口径；A 组自修改/安全/证据优先，要求安全边界 fail-closed。
RG1 把 selfmod 的定义快照扩到注册表：先做 state provider 与
mode/hook/command/keybinding，再按需扩到 file-type/document/page/object；明确不承诺
类布局热替换、ASDF unload、已打开缓冲区随注册表一起卸载。PD1 修正
`lisp-methods` 把 class 对象传给 `compute-applicable-methods` 的语义错误，改成
class-compatible 候选查询、支持多参数特化器、补泛型契约摘要和一个小型协议目录；
不实现 roadmap EX6 的导出协议。生产代码未改；三页分别见
[CR1 条件恢复债务与吞错审计收口](CR1-condition-restart-debt.md)、
[RG1 自修改注册表的快照与回滚](RG1-registry-state-rollback.md)、
[PD1 泛型协议与多参数方法发现](PD1-protocol-method-discovery.md)。

2026-12-28：新建 HN1（design）并登记，来源是当天对同级 `eikonal.harness` 的 Lisp
特性利用审查。结论：按该仓自定 I1–I7 已到“Lisp 化完成态”，但内部 plist 双表示、
restart 覆盖、同步移植补偿、上游行树/schema 与仅 10 个入口的公开 API 仍偏保真
移植；规划待确认的六项决定与 HN1.0–1.7 切片，先立原生契约，再推进 API 加厚、
condition/restart 控制平面、事件对象迁移、原生组合与配置、执行模型、会话格式和
审计口径。eikonal 侧集成另按相应切片记账；生产代码未改；详见
[HN1 eikonal.harness 原生 Lisp 演进](HN1-harness-native-lisp.md)。

2026-12-28：新建 HA1（design）并登记，来源是同日从 AI 工程师视角对
`eikonal.harness` 的评估。强项是上下文工程、工具协议、会话恢复、安全与评测骨架；
立案时发现 2026-12-15 A/B 的单次失败由 `:max-steps 12` 对 DSH 无上限造成，且样本
小、单次运行、两边都以 `danger-full-access` 跑；因此 HA1 先修 A/B 同口径并在当前
HEAD 重建基线（HA1.0），再扩任务集/重复试验/安全对抗（HA1.1），分析模型侧
token/步数（HA1.2），随后按作者决定处理 provider、并发、长期记忆和遥测。eikonal
侧集成另按切片记账；生产代码未改；详见
[HA1 eikonal.harness AI 工程化与评测](HA1-harness-ai-engineering.md)。

2026-12-28：新建 ME3（design）并登记，来源是作者当天在 `derivations.eikon` 上实测数学
模式输入，一次会话里连报 13 条现象（都留了 bug ticket：双光标、盖字、`=` 两侧光标变矮、
右键打转、BS 残留 hat、DEL 未绑定、undo 跳位、节点后 BS 误删、C-e 不重绘、`-` 插错位、
M-f 吞 `+`、`=`/`t` 多空格）。审查结论是它们不是 13 个独立 bug 而是三个设计根因的投影：
光标是 5 份要手工同步的状态（`path+offset` + gap/gap-side/at-start-p/typing*）、编辑地址是
"焦点格 + 邻居启发式"而不是叶内偏移、光标几何与算符间距按符号特判打补丁。规划 ME3.1/3.2/3.3
三个切片，C-S-BS 删行（document 层）与粗体数学字母（字体映射）另记相邻口径。生产代码未改；
详见 [ME3 数学输入的光标单值与叶内编辑地址](ME3-math-input-caret-edit-address.md)。

2026-12-28：PD1 实现与验证完成，标 completed（待效果确认）。`platform-lisp-methods`
不再把类对象当实例传给 `compute-applicable-methods`，改为 class-compatible 候选查询：
`class` 单参数简写、`specializers` 多参数类名数组（eql 为 unknown），参数数量/类名/
class 与 specializers 冲突都返回结构化错误；输出补泛型 lambda list、文档、方法组合，
方法行用 `:class-compatible` 与原因替代 `:applicable`。新增 17 项显式 core 协议目录
（`extension-points :protocols`，逐项解析/原因），同步工具 schema、agent prompt、
debugging 与 self-modification 文档。新探针 `check-platform-methods` 29/0，
`make test` 388/0、`make tool-surface-check` 通过。真实自开发会话手试待作者确认，详见
[PD1 泛型协议与多参数方法发现](PD1-protocol-method-discovery.md) §5。

2026-12-28：RG1 实现与验证完成，标 completed（待效果确认）。selfmod 新增内存内注册表
state provider（登记顺序快照、逆序恢复、snapshot/restore 失败聚合、缺失 provider 报告），
并注册 7 个真实 provider：mode（含 mode 对象槽位）、hook（全局层）、file-type、
document-format/file-format、page、document-object/inline-resolver、command/keybinding
（含 CLIM 命令表 commands/menu/keystrokes/inherit 链接）。`repair-attempt` 在 live load
前抓快照，红探针或 load 失败时与 source/definition 分开恢复并输出
`REGISTRY COVERAGE` / `REGISTRY PROVIDERS`；`extension-points` 暴露 `:state-providers`。
新探针 `check-registry-state` 24/0、`check-repair-attempt` 21/0、
`check-self-modification` 42/0、`make test` 388/0。真实自开发会话手试待作者确认，详见
[RG1 自修改注册表的快照与回滚](RG1-registry-state-rollback.md) §5。

2026-12-28：CR1 开工并完成 CR1.0/A 组：审计脚本改为生产/测试两组计数
（`SWALLOWS 900/813 debt 33 unannotated 54`，`TESTS 35/35/0/0`）；权限收敛、
保护路径识别、修复证据、provenance 与 worker timeout 失败改为 fail-closed 或明确
报告，测试清理补理由。当时状态为 in-progress，后续 B/C/D 与剩余未标注点见下条。详见
[CR1 条件恢复债务与吞错审计收口](CR1-condition-restart-debt.md) §5。

2026-12-28：CR1 全部收口并标 completed（待效果确认）。B 组把 checkpoint/包目录/
buffer/`revert-last-turn` 的失败收进结果 `:failed` 并把 rollback-status 降为
`:partial`；C 组公式插入/替换/提交/删除与编辑应用的 session 探测改为上抛或事务回滚；
D 组生成块/绘图刷新失败报告并让下一轮 sweep 重试；剩余 54 个生产未标注点逐点补
`swallow-ok` 理由或改报告。最终审计：生产 `SWALLOWS 849/849 debt=0 unannotated=0`、
测试 `TESTS 35/35`；`check-error-policy` 8/0、`check-source-checkpoint` 10/0、
`check-package-checkpoint` 2/0、`check-repair-attempt` 21/0、
`check-registry-state` 24/0、`check-self-modification` 42/0，`make test` 388/0。

2026-12-28：ME3 第二轮收口（仍 in-progress）。已落地 DEL 绑定、accent/wide 空壳
塌缩、M-f、C-e 重绘，以及脚本格光标对齐、undo 光标快照、统一行高盒（去掉算符特判
与两处最小常量、复合格按 script level 取 em）、文本/符号叶首 offset 插入；双光标
场景由新 GUI 探针验证。

2026-12-29：作者确认“叶内算符按 offset 切开叶、插在光标处”；已落地 ASCII 结构算符
（关系在平坦序列拼接、焦点落后缀），并确认 document 边界 Backspace 保持现状（旧票据
不采纳）。`check-me3-math-input` 16/0、`check-me3-double-caret` 3/0、
`check-formula-caret-selection` 24/0、`check-formula-undo` 17/0、
`check-math-cell-boundary` 56/0，`make test` 388/0、`make doc-refs` 0。
余：formula-caret 值类型收口、`/` 与 Unicode 关系的字面路径尚未扩到叶内 offset、
`=` 间距（实测 TeX thickmuskip）、`expr` 键表未找到。

2026-12-29：ME3 收尾并标 completed（待效果确认）。`formula-edit-state` 的
path/offset/gap/at-start 收成单个 `formula-caret` 值，undo/redo 历史项与 focus 快照
共用它；`/` 在叶内 offset 切成字面符号、Unicode 关系字符切成关系原子、`×`/`÷` 按
`*`/FRAC 切叶，叶尾保留旧行为；`=` 间距按 TeX thickmuskip 不动、`expr` 无独立键表。
`check-me3-math-input` 28/0、`check-me3-double-caret` 3/0、
`check-formula-caret-selection` 24/0、`check-formula-undo` 17/0、
`check-formula-cell-delete` 12/0、`check-math-cell-boundary` 56/0，
`make test` 388/0、`make doc-refs` 0。旧有失败未变：`check-formula-typing-engine`
53/2、`check-token-escape` 14/1、`check-formula-input` 末尾 pre-existing
`SIMPLE-ERROR`。

2026-12-29：作者确认 HN1/HA1 全部按建议；HN1.0 完成（`docs/native-contract.md`、
冻结上游一致性、复跑 audit 57/724/166,980 与 stats 768 prod files），HN1 转
in-progress。执行模型定为 agent 线程+命令邮箱，HN1.5 落地。HA1.0 完成：A/B 去掉
eikonal 写死的 `:max-steps 12`，双方都不设 step/token 上限、每 prompt 300s 墙钟
对齐，meta 记录权限/预算、报告单列 sandbox；62 条重跑双方 62/62，
`no-bash-multi-edit` 双方通过（eikonal 18 步/DSH 31 步）；场景 27/27、
turn-bench 0 失败。HA1 转 in-progress，余 HA1.1–HA1.6。

同日 HN1.1 完成：API 增加 `resolve-config`/`boot-tree`/`dispose-tree`/
`resume-agent`/`turn-transcript`/`default-recovery-policy`，api.values 补齐服务名、
条件、请求事件符号与 compaction/subagent 操作；eikonal 聊天后端 asd 去掉
boot/native 直接依赖、改用 api/api.values。API 套件 97 项与 boot 三系统测试通过，
eikonal `make test` 388/0、`make smoke` 25/0、`check-session-owned` 6/0。

同日 HN1.2 完成：harness 在模型请求失败与 turn 预算耗尽上建立可恢复条件，turn
wrapper 按宿主策略执行 restart 并把决定写成 `:turn/recovery` session 事件；
默认无 handler 时行为不变（fail-fast）。eikonal 以 `compute-restarts` 生成真正
restart 选项，经既有提问面板让用户选择，保留 `EIKONAL_BUDGET_CONTINUE` 自动续跑额度。
新增探针 `check-recovery-policy` 14/0、`check-recovery-send` 12/0，eikonal
`make test` 388/0、`make smoke` 25/0、`check-mode-prompt` 65/0。

同日 HN1.3 开始：runtime-context 的 `SystemPromptCommit` / `DecisionInput` 以及
节点、保留快照状态改为对象，driver 改读 accessor；`native.agent-loop` 2,592 项、
全量 harness 119/119 系统通过。event reader 的 `cons` 回退与 `handle-event` 分派
特化待续。

同日 HN1.3 第二段完成：typed event reader 的 `cons` 回退移除，新增
`assistant/attempt` typed event；session projection、event listener 与各事件分析
函数在边界 `decode-event`。全量 harness 119/119 系统通过；余 `handle-event` 分派
与 getf 收口。

同日 HN1.3 的 `handle-event` 分派补齐：`define-event` 为每个事件类生成
`handle-event` 方法，`cons` 入口在 decode 边界 `decode-event`；projection、
runtime-context、goal-round-driver、shell fence 的 listener 改用该入口。全量
harness 119/119 系统通过；余 getf 收口。

同日 HN1.3 的 getf 收口开始：`agent-instructions` 的版本状态、版本更新与
baseline 状态改为对象，change 与渲染项保持 wire plist；`agent-preset-registry/tests`
156 项通过，全量 harness 119/119 系统通过；audit I1 getf 6,131（outside 4,533
sites）。

同日继续对象化 instruction change：新增 `InstructionChange`，change 与版本/
baseline 记录移到 `instructions-records.lisp`；消息源 `:changes` 与渲染输出在
边界编解码。`agent-preset-registry/tests` 156 项、全量 119/119 系统通过；audit
I1 getf 6,103（outside 4,505 sites）。

同日对象化 instruction 文件与截断记录：新增 `InstructionFile`、
`LoadedInstructionFile`、`InstructionTruncation`，发现/探测/加载/渲染返回对象；
并修复 unavailable scope 在可见状态已移除时穿透到 nil 文件的问题。全量 harness
119/119 系统通过（`terminal-bash` 一次偶发失败后单跑通过）；audit I1 getf 6,046
（outside 4,448 sites）。

同日对象化 skill-filesystem 内部记录：root、directory entry、locator、原始文本、
解析文档与已解析 skill 记录改为类，`parse-frontmatter` 公开 plist 不变；两套 skill
测试与全量 119/119 系统通过；audit I1 getf 6,009（outside 4,411 sites）。

同日完成 HN1.3 收尾：新增 `InstructionRenderItem` 与 `InstructionBaselineSet`，
公开渲染结果保持 plist 信封；全量 119/119 系统通过；audit I1 getf 5,996
（outside 4,398 sites）。HN1.3 标记完成，下一步 HN1.4。

同日开始 HN1.4：minimal driver 行树去掉 `:inject`，节点构造器把依赖写到服务实例
元数据，loader 对缺失依赖置 pending 并重试；host 与 minimal 测试补用例。全量
119/119 系统通过；audit I1 getf 不变（5,996 / outside 4,398）。

同日两个 driver 的配置视图迁到 `defconfig`：minimal/standard 的配置 struct 换成
CLOS 类与 deftype 约束，`resolve-config` 构造视图即校验，手写检查与 closed-set
依赖删除；公开返回值仍是组合 plist。全量 119/119 系统通过；audit I1 getf 5,977
（outside 4,379 sites）。

同日 standard driver host face 首批行迁移：agent、sandbox-policy、llm-retry、
tools、tool-executor-native、llm-deepseek、agent-loop 去掉 `:inject`，依赖写到
服务实例元数据；standard driver 测试补断言。全量 119/119 系统通过；audit I1 getf
不变（5,977 / outside 4,379）。

同日 standard driver host face 其余行迁移完成（`permission` 因服务构造期校验依赖
暂留 `:inject`）；standard driver 测试断言其余 host 行均无 `:inject`。全量 119/119
系统通过；audit I1 getf 不变（5,977 / outside 4,379）。

同日 standard driver agent face 迁移：新增节点依赖表，agent rows 去掉 `:inject`，
preset 行依赖由该表推导；standard driver 测试补 agent rows 与 preset union 断言。
全量 119/119 系统通过；audit I1 getf 5,980（outside 4,382 sites）。

同日 standard driver host face 最后一条 `permission` 行去掉 `:inject`：
`permission-preset-service` 的构造期校验移到 `ACTIVATE`；`native.commands` 与
`boot.standard-driver` 均通过，全量 119/119 系统通过；audit I1 getf 不变
（5,980 / outside 4,382）。

同日 standard driver 的 preset 行也去掉计算注入：`agent-preset-integration-service`
构造器把 `agent-presets` 与 agent face 依赖并集写入服务实例；standard driver
host/agent/preset 行树均无 `:inject`。全量 119/119 系统通过；audit I1 getf 不变。

同日 shell-env 模块配置迁到 `defconfig`：服务只接受 `shell-env-config` 对象，
standard driver 在组合层由行 plist 构造；测试补非法类型/未知字段断言。全量
119/119 系统通过；audit I1 getf 5,979（outside 4,381 sites）。

同日 session-log-deepseek 配置迁到 `defconfig`：`enabled` 布尔字段由生成类校验，
服务与 apply 读配置对象；测试改为默认值、显式关闭与组合构造时非法类型拒绝。
全量 119/119 系统通过；audit I1 getf 5,978（outside 4,380 sites）。

同日 tool-bash 配置迁到 `defconfig`：`enable-run-in-background` 由生成类校验，
服务与 `register-bash`/`bash-tool` 读配置对象，删除 presence 回退；测试改为默认值、
显式关闭与非法类型拒绝。全量 119/119 系统通过；audit I1 getf 5,977（outside
4,379 sites）。

同日 subagent spawn/fork 的 `provider-name` 配置迁到 `defconfig`：服务与 apply
函数读配置对象，删除 schema 校验函数；测试改为默认值、显式名称与非法类型拒绝。
全量 119/119 系统通过；audit I1 getf 5,975（outside 4,377 sites）。

同日 storage-json 的必填 `root` 配置迁到 `defconfig`：服务读配置对象，删除 schema
校验函数，storage 与 session-projection fixture 改为传配置对象。全量 119/119
系统通过；audit I1 getf 5,974（outside 4,376 sites）。

同日 skill-registry 的缓存上限配置迁到 `defconfig`：服务读配置对象，正数检查
保留；skill testkit 与 driver 节点构造对象，测试 fixture 改传对象。全量 119/119
系统通过；audit I1 getf 5,973（outside 4,375 sites）。

同日 spill-local 的 `root` 与 `cleanup-period-days` 配置迁到 `defconfig`：服务读
配置对象，加载夹具在配置边界构造对象；非法清理天数在构造配置时拒绝。全量
119/119 系统通过；audit I1 getf 5,971（outside 4,373 sites）。

同日 tool-skill 的 catalog 长度配置迁到 `defconfig`：服务读配置对象，正整数且
不低三的自定义检查保留；driver 节点与测试 mount helper 构造对象。全量 119/119
系统通过；audit I1 getf 5,969（outside 4,371 sites）。

同日 tool-present 的 `max-files` 配置迁到 `defconfig`：服务读配置对象，正整数
自定义检查保留；driver 节点与测试 helper 构造对象。全量 119/119 系统通过；
audit I1 getf 5,968（outside 4,370 sites）。

同日 persona 的四字段配置迁到 `defconfig`：服务与 register 读配置对象，
runtime-context 默认改由配置决定；并移除遗留的 `PERSONA prompts=...` 调试输出。
全量 119/119 系统通过；audit I1 getf 5,964（outside 4,366 sites）。

同日 tool-subagent-control 的控制工具名与 list_agents 工具名迁到 `defconfig`：
apply 函数缺省构造默认配置，driver 与 subagent testkit 构造配置对象。全量 119/119
系统通过；audit I1 getf 5,958（outside 4,360 sites）。

同日 spill-policy 的 `max-inline-tokens` 配置迁到 `defconfig`：服务读配置对象，
非负整数自定义检查保留；driver 节点与测试 helper 构造对象。全量 119/119 系统
通过；audit I1 getf 5,957（outside 4,359 sites）。

同日 working-directory 的 `default-directory` 配置迁到 `defconfig`，相对路径改由
专用 `working-directory-not-absolute-error` 拒绝；driver 节点与多个测试/scenario
夹具构造配置对象。全量 119/119 系统通过；audit I1 getf 5,955（outside 4,357 sites）。

同日 tool-workflow 的 `tool-name`/`max-result-chars` 配置迁到 `defconfig`；顺带修复
配置条件经 `make-condition` 建出时报告默认消息的问题，消息恢复为带小写字段名。
全量 119/119 系统通过；audit I1 getf 5,950（outside 4,352 sites）。

同日 web runtime 的两个 provider pin 配置迁到 `defconfig`；driver 节点、web
testkit 与测试 helper 构造配置对象。全量 119/119 系统通过；audit I1 getf 5,948
（outside 4,350 sites）。

同日 credentials-local 的 `path`/`dsh-home` 配置迁到 `defconfig`；服务与
resolve-spec 读配置对象，driver 节点与 credentials 夹具构造对象。全量 119/119
系统通过；audit I1 getf 5,946（outside 4,348 sites）。

同日 storage-domain 的 `backend`/`routes` 配置迁到 `defconfig`；facility 改读配置
对象，测试 helper 调整默认值与显式配置的拼接顺序以保持显式配置优先。全量 119/119
系统通过；audit I1 getf 5,944（outside 4,346 sites）。

同日 tool-workflow-sequential 的 `tool-name`/`provider` 配置迁到 `defconfig`，
并补该配置类的默认值与空字符串拒绝断言。全量 119/119 系统通过；audit I1 getf
5,940（outside 4,342 sites）。

同日 user-approval 的 `policy` 配置迁到 `defconfig`；permission-presets 改经
`approval-config-policy` 读取审批默认策略，driver 节点与测试/scenario 夹具构造
配置对象。全量 119/119 系统通过；audit I1 getf 5,938（outside 4,340 sites）。

同日 sandbox-policy 的 `mode`/`workspace-root`/`extra-roots` 配置迁到 `defconfig`；
standard/minimal driver 节点与 sandbox-policy testkit 构造配置对象。全量 119/119
系统通过；audit I1 getf 5,933（outside 4,335 sites）。eikonal 侧 `make test`
388/0、`make smoke` 25/0 通过，聊天后端与离屏 GUI 冒烟仍正常。

同日修复聊天输入报错：eikonal 在交给树前把 `:extra-roots` 折成 vector，之后又把
该 config 交回 `open-session`；standard-driver 的 `absolute-root-list` 现同时接受
list 或 vector，并补对应测试；eikonal `make test` 388/0、`make smoke` 25/0 通过。

同日 workflow-ptc 的 `provider`/`max-total-agents`/`max-items-per-call` 配置迁到
`defconfig`；服务、child runner 与 execute-plan 读配置对象，driver/test 夹具构造
对象。全量 119/119 系统通过；audit I1 getf 5,927（outside 4,329 sites）。

同日 sandbox-policy-local 的 `runner-command`/`runner-failure-signatures`/
`probe-timeout-ms` 配置迁到 `defconfig`；服务读配置对象，driver 与 sandbox-local
夹具构造对象。全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke`
25/0 通过；audit I1 getf 5,924（outside 4,326 sites）。

同日 bash-sandbox 执行器的六个配置字段迁到 `defconfig`；服务与 resolve 读配置
对象，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,924（outside 4,326 sites）。

同日 session-projection-cache 的 `write-every-events`/`write-interval-ms` 迁到
`defconfig`；activation 读配置对象，driver 与测试夹具构造对象。全量 119/119
系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf
5,922（outside 4,324 sites）。

同日 web-fetch-http 的八个配置字段迁到 `defconfig`；`%resolve-limits` 读配置
对象并保留数值断言消息，driver 与测试夹具构造对象。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,914
（outside 4,316 sites）。

同日 attachment-local 的十个配置字段迁到 `defconfig`；服务 resolve 读配置对象并
保留并发范围断言，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,903（outside 4,305
sites）。

同日 tool-fs 的九个配置字段迁到 `defconfig`；注册 resolve 读配置对象，agent
driver、测试夹具与 scenario 构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,903（outside 4,305 sites）。

同日 tool-web 的八个配置字段迁到 `defconfig`；注册读配置对象并保留正整数断言，
agent driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,901（outside 4,303 sites）。

同日 tool-fs-search 的九个配置字段迁到 `defconfig`；注册 resolve 读配置对象，
agent driver 与测试夹具构造对象；必填布尔值的测试改由 maker 断言。全量 119/119
系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf
5,901（outside 4,303 sites）。

同日 tool-bash-persistent 的四个配置字段迁到 `defconfig`；resolve 读配置对象、
validate 保留断言，minimal driver 与测试夹具构造对象。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,897
（outside 4,299 sites）。

同日 tool-result-pruner 的三个预算字段迁到 `defconfig`；resolve 读配置对象并保留
跨字段预算断言，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,894（outside 4,296
sites）。

同日 tool-jobs 的五个配置字段迁到 `defconfig`；resolve 读配置对象并保留 bounds
与跨字段 issues，agent driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,889（outside 4,291
sites）。

同日 skill-filesystem 的六个配置字段迁到 `defconfig`；resolve 读配置对象并保留
presence 语义，agent driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,889（outside 4,291
sites）。

同日 token-meter 的空配置迁成零字段 `defconfig`；未知键由 defconfig 拒绝，
host/agent driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,889（outside 4,291 sites）。

同日 system-prompt 的五个配置字段迁到 `defconfig`；resolve 读配置对象并返回构造
plist，driver、testkit 与直接构造测试构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,889（outside 4,291
sites）。

同日 tools 的 retry 配置字段迁到 `defconfig`；组合层包装保留已移除字段错误，
registry 读配置对象，driver/testkit/夹具构造对象。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,888
（outside 4,290 sites）。

同日 fs-local 的 `cwd`/`diff-basis-max-bytes` 字段迁到 `defconfig`；fs-sandbox 复用
同一配置对象与 resolver，driver/测试/scenario 构造对象。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,886（outside
4,288 sites）。

同日 permission-presets 的预设表与默认预设迁到 `defconfig`；preset 表由本包谓词
校验，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,890（outside 4,292 sites）。

同日 agent-instructions 的六个配置字段迁到 `defconfig`；resolve-service 读配置
对象再转内部 plist，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,890（outside 4,292
sites）。

同日 tool-subagent 的九个配置字段迁到 `defconfig`；resolve 转现有入口的 plist，
driver 与 subagent testkit 构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,894（outside 4,296 sites）。

同日 web-search-deepseek 的八个配置字段迁到 `defconfig`；resolve 转 provider
选项投影的 plist，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,894（outside 4,296
sites）。

同日 bash-local 的六个配置字段迁到 `defconfig`，并新增 `config-schema->schema` 把类型化
字段投影成 settings 需要的原生 schema；resolve 返回 plist，夹具构造对象。全量
119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf
5,894（outside 4,296 sites）。

同日 `defconfig` 增加字段级 `:schema` 原生投影并生成 `<name>-native-schema`；
llm-deepseek 的 21 个字段迁到 `defconfig`，生成的 schema 服务 settings 与激活期
校验，resolve 读配置对象转出的 plist。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,894（outside 4,296 sites）。

同日 session-title 的基础服务与 first-prompt 提供者配置迁到 `defconfig`；两个
resolver 仍收 plist，driver 与测试夹具构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,894（outside 4,296
sites）。

同日 jobs-local 配置从 `defconfig-view` 迁到 `defconfig`；resolve 保留正整数检查，
driver 与夹具构造对象。全量 119/119 系统通过；eikonal `make test` 388/0、`make
smoke` 25/0 通过；audit I1 getf 5,893（outside 4,295 sites）。

同日 tool-goal 配置迁到 `defconfig`；resolve 保留正整数检查与错误文案，driver 与
夹具构造对象。全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke`
25/0 通过；audit I1 getf 5,893（outside 4,295 sites）。

同日 session-persistence-jsonl 的 root/compression 配置迁到 `defconfig`；服务读配置
对象并保留直接 root/compression initargs，driver 与夹具构造对象。全量 119/119 系统
通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,891
（outside 4,295 sites）。

同日 tool-subagent 的模型选择偏好配置迁到 `defconfig`，settings section 改用生成的
原生 schema；driver 与 subagent testkit 构造对象。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,891（outside 4,295
sites）。

同日 subagent 的 max-depth/max-active-subagents 配置迁到 `defconfig`，settings
section 改用生成的 native schema；driver 与 subagent testkit 构造对象。全量
119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1
getf 5,891（outside 4,295 sites）。

同日 agent-loop 的 parallelism/agents/timeout 配置迁到 `defconfig`；settings
section 仍使用用户可改字段的子集 schema，driver 与夹具构造对象。全量 119/119 系统
通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1 getf 5,891
（outside 4,295 sites）。

同日 terminal-bash 的 15 个配置字段迁到 `defconfig`；check/resolve/validate 保留，
driver 与夹具构造对象。全量 119/119 系统通过；eikonal `make test` 388/0、`make
smoke` 25/0 通过；audit I1 getf 5,891（outside 4,295 sites）。

同日 goal 的 default-max-goal-rounds 配置迁到 `defconfig`；resolve 保留正整数检查
与错误码，driver 与 testkit 构造对象。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,891（outside 4,295 sites）。

同日 agent-preset-registry 的 service/preset/default-model 三个配置面迁到
`defconfig`，settings 子集 schema 保留；driver 与 default-model 夹具构造对象。全量
119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；audit I1
getf 5,891（outside 4,295 sites）。

同日 HN1.4 把 agent 节点依赖表收进服务类/组合元数据：`define-service` 新增
`:requires`（类定义加载时求值的服务名列表）与 `service-dependency-names`，18 个
agent 服务类声明依赖；standard driver 用 `define-agent-node` 记录节点→服务类，
删除 `+agent-node-dependencies+` 表，节点与 preset 依赖改由服务类元数据推导，
tool-result-pruner 的元数据方法放在 compaction-basic 包建立后。reference 重新
生成；全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；
audit I1 getf 5,891（outside 4,295 sites）。

同日 HN1.4 把 host face 节点依赖收进服务类元数据：35 个 host 节点构造器改为从
服务类 `:requires` 读取依赖，33 个 `define-service` 类声明依赖，两个 `defclass`
服务补元数据方法；standard driver 增加 `service-class-dependencies`，测试断言
根上下文服务实例依赖与类元数据一致；`native.commands` 补
`session-persistence` 系统依赖。全量 119/119 系统通过；eikonal `make test`
388/0、`make smoke` 25/0 通过；audit I1 getf 5,891（outside 4,295 sites）。

同日 HN1.4 完成公开配置对象边界：两个 driver 的 `resolve-config` 返回带
`composition` 槽的 CLOS 配置对象，新增 `config-option`/`configuration-option`
访问器；`boot.turn`、`boot-tree` 与 eikonal 改用配置对象读取字段和组合项，
eikonal 委派行在解析前并入 `:config-overrides`，extra-roots 归一化移回驱动。
全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0 通过；
标准树探针 10/0；audit I1 getf 5,890（outside 4,293 sites）。

同日 HN1.4 组合宏：`native.host` 新增 `defharness`（`:bind`/`:row`/`:group`，
宏展开期校验 id、构造器、选项与 group），minimal 的 `%tree-rows` 与 standard 的
`agent-rows` 迁移到宏，删除 `native-todo-row` 与标准 `group` 辅助函数；audit I5
driver rows 改计两个 driver 的服务包行（91）。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；标准树探针 10/0；audit I1 getf 5,890
（outside 4,293 sites）。

同日 HN1.4 host face 组合宏：`defharness` 的 `:row` 支持多服务构造器列表；
standard 的 55 个 host 行迁到宏，行 id、构造器与注释与旧实现一致；`row` 只剩
preset 包装使用。全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke`
25/0 通过；标准树探针 10/0；audit I1 getf 5,890（outside 4,293 sites）。

同日 HN1.4 preset 组合宏：standard-driver 新增并导出 `defpreset`（`:id`/
`:plugins`/`:persona-config`，可选 `:row-id`/`:name`/`:description`/`:order`），
生成 preset 行、persona 行与 plugin 向量；`preset-rows` 迁移到宏，删除 `row`
辅助函数。全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0
通过；标准树探针 10/0；audit I1 getf 5,890（outside 4,293 sites）。

同日 HN1.4 完成：minimal 与 standard 的上游行树已由 `defharness`/`defpreset`
源码级组合宏生成，依赖来自服务类元数据；两个 driver 的 `resolve-config` 返回
CLOS 配置对象，模块配置已迁到 `defconfig`；共享 settings/policy schema 与 loader
动态/reload 树层保留。全量 119/119 系统通过；定向 tools/delivery/minimal/
standard-driver/host 11/11；eikonal `make test` 388/0、`make smoke` 25/0 通过；
标准树探针 10/0；audit I1 getf 5,890（outside 4,293 sites）。下一步 HN1.5/HN1.6。

同日 HN1.5.1：`native/agent-loop` 新增 runner（每 agent 一线程一 FIFO 邮箱，
`:call`/`:steer`/`:inject`，ticket 等待与超时），`%turn` 在 step 边界 pump 输入
命令，`start-turn` 改为提交到 agent 线程，agent 销毁时停止 runner；新增
`docs/agent-thread.md` 并于契约/索引登记。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0 通过；标准树探针 10/0；audit I1 getf 5,890
（outside 4,293 sites）。

同日 HN1.5.2：`run-turn` 在 agent 有 runner 时提交到 agent 线程；`agent-cancel`
跨线程先立即 abort，再经邮箱丢弃排队命令并在 agent 线程清理 inbox；`run-turn`/
`start-turn` 新增 `:turn-wrapper`，宿主 handler-bind 随回合进 agent 线程。eikonal
流式改用 `start-turn`，`session/event` 回调在 agent 线程投影行；审批重试与用户
提问回答器通过 `approval-retry-turn-wrapper` 带到 agent 线程。全量 119/119 系统
通过；eikonal `make test` 388/0、`make smoke` 25/0、标准树探针 10/0、
`check-recovery-send` 12/0；`check-approval-surface` 25/1 仍是既有 `repair-verify`
覆盖缺口；audit I1 getf 5,890（outside 4,293 sites）。

同日 HN1.5.3：`run-turn` 对真实 agent 自动 `ensure-agent-runner` 后提交（在 runner
线程仍 inline），非 agent 参数仍在调用线程失败；recovery-turn host-handler 用例迁
到 `:turn-wrapper`，新增 auto-runner 用例。全量 119/119 系统通过；eikonal
`make test` 388/0、`make smoke` 25/0、标准树探针 10/0；`check-gtempo-persona` 10/0、
`check-agent-context-budget` 8/0；audit I1 getf 5,890（outside 4,293 sites）。
subagent 子 agent 独立 runner 待 HN1.5.4。

同日 HN1.5.4：有 runner 的 agent 的 `agent-send`/`followup`/`steer`/`inject` 与
`agent-run-maintenance` 从别的线程走邮箱（`:send` 输入命令；空闲唤醒仍等回合结束，
忙时排队立即返回），`agent-when-idle` 计入待处理命令。subagent 子 agent 独立 runner
试做后回退（同步投递/结算契约及其测试依赖），列为 HN1.5.5。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0、标准树探针 10/0、
`check-recovery-send` 12/0；audit I1 getf 5,890（outside 4,293 sites）。

同日 HN1.7：`tools/audit-native.py` 增加原生观察面（I2 restart/决策、I4
defconfig、I5 defharness/defpreset、API boundary、reload/live），修正 api 导出
计数（25），退役 RH3.5 的 audit-budget 棘轮、nightly 改只报告；
`docs/native-architecture.md` §1.2 与 `docs/PORT-DIFF.md` 头记录新口径
（PORT-DIFF/模块头不再是每次变更的对齐约束）。本切片只改工具与文档；审计
I1 getf 5,890（outside 4,293 sites），reload tests=8、smoke-reload=present、
eikonal 越界依赖 0。

同日 HN1.6.1：新增 `docs/session-format.md`（原生会话格式 = 版本化 JSONL，首个
原生版本 v5；dsh v0–v4 迁移链只做导入）；修复 `+known-session-event-types+` 漏掉
`:turn/recovery` 导致带恢复决策的会话读不回的问题；补 native.session 词表不变量、
session-format restore、persistence roundtrip 三个测试。全量 119/119 系统通过；
eikonal `make test` 388/0、`make smoke` 25/0、标准树探针 10/0；audit I1 getf
5,890（outside 4,293 sites），I2 `:turn/recovery` 站点=2；stats 171,507 prod lines。

同日 HN1.6.2：`+session-format-version+` 升到 5；新增原生 v4→v5 edge、v5 codec 与
v5 头/artifact/relationship 校验（与 v4 共用实现，delivery 归属按代参数化）；
catalog 组合 v0–v5 codec 与 v0→v5 链；persistence 写 v5，v4 日志读入后发布 v5
successor。测试更新 v0–v4 fixture 的当前版本期望，新增 v5 校验、v4→v5 迁移与
persistence roundtrip 用例。全量 119/119 系统通过；eikonal `make test` 388/0、
`make smoke` 25/0、标准树探针 10/0；audit 57 systems / 730 files / 169,697 lines，
I1 getf 5,894（outside 4,297 sites / 697 files）；stats 774 prod files /
171,783 prod lines / getf 5,961 / plist 2,282 / json-object-field 283。

同日 HN1.6.3：在 persistence-jsonl 的 JSONL 文本层新增显式 dsh 导入/导出
（`import-dsh-session` / `export-dsh-session`），v5 artifact 可导出为 dsh v4 并
报告/标记原生独有事件（`action-space/selected`、`turn/checkpoint`、
`turn/recovery`）；`:native-events :refuse` 拒绝并报告；dsh v4 词表取自
`@deepseek-ai/dsh-session` 0.4.0-rc.1（66 项）。导入保持严格，未移植的 dsh 事件
仍拒绝。新增迁移探针 `tools/check-dsh-exchange.lisp`（13/0）。全量 119/119 系统
通过；eikonal `make test` 388/0、`make smoke` 25/0、标准树探针 10/0；audit 57
systems / 731 files / 170,058 lines，I1 getf 5,908（outside 4,311 sites / 698
files）；stats 775 prod files / 172,144 prod lines / getf 5,975 / plist 2,285 /
json-object-field 283。

同日 HN1.5.5（第一段）：one-shot 子 agent 发布后建立独立 runner，其回合在 runner
线程执行（父线程仍同步等待结果），父回合的 turn 预算经子消息的 turn options
传播（recovery handler 不跨线程继承），subagent 系统依赖 `native.agent-loop`；
新增测试断言模型调用线程等于子 agent 的 runner 线程、父 max-steps 预算会阻止子回合。
continuable 子 agent 仍无独立 runner，其 settlement/通知时序与测试契约的异步改造
列为余项。全量 119/119 系统通过；eikonal `make test` 388/0、`make smoke` 25/0、
标准树探针 10/0；audit 57 systems / 731 files / 170,083 lines，I1 getf 5,909
（outside 4,312 sites / 698 files）；stats 775 prod files / 172,169 prod lines /
getf 5,976 / plist 2,286 / json-object-field 283。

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

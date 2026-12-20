# SE1 自修改与自扩展：live image 优先的能力平台与可信边界

> 状态：`in-progress`（第六版·能力隔离确认；2026-12-19 完成工具/进程层实现与探针，外部 capability broker/OS 只读部署尚未落地）。
> 来源：作者 2026-12-17 关于「live image 特性怎么充分利用」「自扩展、自演进」「`lisp-inspect` 直接读取 live image」「核心改动需重启时直接通知用户」「绝对核心由谁审查」的连续讨论；以及当天 CM 轮廓重绘卡顿、段首缩进再次改引擎、自开发验证被旧 FASL 阻塞的实例；以及作者随后澄清「不追求充分的自演化，主要是聚焦于自修改」，并确定判定口径、单人 owner、按能力隔离的能力矩阵与边界例外。
> 范围：eikonal 的扩展能力目录与热加载、`lisp-inspect` 自我模型、函数级与结构级的自修改、重启与会话恢复、不可自修改边界、TCB、最小信任根及审查边界。不重做 package/harness，不把全部功能核心冻结；不做完整自演化（周期自审、自动提案/应用、能力退役指标、自主等级）。
> 相关：[chat.md](../chat.md)、[extending.md](../extending.md)、[package-system.md](../package-system.md)、[architecture.md](../architecture.md)、[runbook.md](../runbook.md)、[no-gates.md](../no-gates.md)、[harness-devtools.lisp](../../code/chat/harness/harness-devtools.lisp)、[harness-mode-prompt.lisp](../../code/chat/harness/harness-mode-prompt.lisp)、[platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)、[eval-agent.lisp](../../code/gui/clim-esa/eval-agent.lisp)。
>
> 第二版按 2026-12-17 评审修订：核对 `lisp-inspect` op、引用文件与提交号；补
> 威胁模型、跨仓/并发身份、现有 checkpoint 的真实语义、pending-restart 与 finish
> 证据门的接口、能力→工具面的适配契约；自动-人工判定等未定口径单列待定。方向、
> 切片与优先级不变。
>
> 第三版按作者 2026-12-17 澄清收窄：聚焦自修改与自扩展，不追求完整自演化；移除
> 自演进元循环/自主等级切片（原 SE1.8），不做周期自审、自动提案、自动批准/应用、
> 能力退役指标。变更记录与审计保留为自修改的追溯。其余方向、切片与优先级不变。
>
> 第四版按 2026-12-17 术语讨论校正：把"不可自修改边界"、"TCB（可信计算基）"、
> "最小信任根"分开（§3.2）；"绝对核心"一词停用，改称"不可自修改边界"。当前镜像
> 内的候选清单只是保护目标，外部隔离落地前尚不构成实际 TCB。
>
> 第五版按作者 2026-12-17 决定收口：普通人工开发包括人直接编辑和用户发起、agent
> 执行的修改（无逐变更批准也不改变归类）；自动自修改只指 agent 自发起且无用户请求
> 的修改，当前范围不实现。单人平台，TCB/最小信任根 owner 为作者本人。外部隔离按
> 能力决定（先定能力类别与持有者，再定进程/OS 形态），具体能力矩阵待确认。
>
> 第六版按作者 2026-12-17 确认落定：能力隔离矩阵、第一批最小特权能力、按能力验收
> 判据与外部 capability broker/supervisor + OS 权限隔离形态写入 §3.2.1；不可自修改
> 边界/TCB/最小信任根对 agent 完全不可直接写（即使由用户发起），只由 owner 走镜像
> 外受控发布。当前只收口设计，不开工。

## 0. 一句话

把 live image 从「自开发时热加载和调试的镜像」升级成「可以安全自修改、安全积累能力的平台」：大部分能力以扩展包和经过验证的热加载落地，函数级核心补丁先做冷验证、保存回滚点再热应用，只有结构变化才重启；用镜像外的最小信任根和它支撑的 TCB 保护不可自修改边界，并为将来可能启用的自动自修改保留审查与隔离路径。

## 1. 现状与触发事实

已有基础：

- live image 内有 `lisp-inspect`（op 数量与清单见 [tool-surface.md](../generated/tool-surface.md)，由 `make tool-surface` 生成；含 `describe`/`methods`/`slots`/`who-references`/`image-status`/`tool-surface`/`checkpoint`/`stale`/`session`/`transcript`/`source-outline`/`git`/`self` 等）、`lisp-eval`、`lisp-source`、`lisp-load`、image-status、`revert-last-turn`、`run-probe`/`run-test`/`run-audit` 与 finish evidence；其中 `checkpoint` 返回的是 load recipe（不恢复定义/全局变量/缓冲），不是镜像快照。
- 镜像身份与代数已有字段：`image-identity`/`image-status` 给出 boot mode、root/profile、source-hash（可为 `:unknown`）、load/mutation/code/verified generation、drift/suspect；冷验证与 live image 共用 `_eikonal-fasl/`。
- 多个对话可以同时跑回合；镜像状态、注册表与证据目录是全镜像共享的。
- 扩展面已存在：`eikonal.package` 负责安装/加载/卸载/自动加载/锁与生命周期；major/minor mode、hook、file type、command、node 类型、公式/图片等对象、主题与 `eikonal.api` 稳定接口可以用包扩展。
- 会话可持久化，文档有 autosave；已有 `restart-last-turn`、stale-turn 修复等恢复工具。
- 自开发模式 (`runtime-dev`) 已经有"结构改动需要重启""不要热载运行中的 harness/桥/标准树"等约束。

缺口：

| 面 | 已有 | 缺 |
| :--- | :--- | :--- |
| 能力发现 | `eikonal.package` 的 install/load/unload/describe；`lisp-inspect` 可逐个查询 | 没有 a) 已加载扩展/能力清单，b) 扩展点清单，c) 把当前扩展补丁和 load-generation 等合成可用于 prompt 的自模型，d) “加载后 agent 是否真的看得到、调得到”的核对 |
| 自扩展 | 扩展包可以热加载、注册模式和命令；`unload-package` 已有 teardown/retire（模式、文件类型、hook、命令、文档格式） | 缺少失败整体回滚、dev 扩展到 installed package 的升级路径、能力目录、agent-callable 工具/技能的可发现性与注册桥；ASDF 代码与线程/定时器/缓存等非注册副作用仍在镜像；新 agent 工具还要进入 harness 的 action-space allow-list、审批配置与 schema，仅注册不等于可见 |
| 自修改快环 | `lisp-source`/`lisp-load`/checkpoint；探针和 image-status | 没有 "干净冷验证 → 回滚点 → 热应用 → 回滚" 的标准通道；子进程 FASL 与 live image 身份不一致；旧编译缓存会让测试看起来是旧代码；现有 `checkpoint` 是 load recipe，回滚依赖 source checkpoint + `revert-last-turn` 重载/重启，不是镜像内定义快照 |
| 重启与结构变化 | `:restart-required`、`image-status`、restart-turn | 没有 pending-restart 作为一等状态（含多会话全局收尾，以及与 finish/证据门的接口），没有"通知用户后停手"的统一回合收尾，没有重启后恢复会话、待办和继续验收；容易把当前镜像的旧定义反复测试 |
| 可信边界 | 工具/审批/自托管提示已有局部约束 | 没有不可自修改边界清单和发布边界；自修改代码与被保护面在同一个 Lisp image 内，实际 TCB/最小信任根尚不存在，路径/提示约束挡不住 `lisp-eval` 重定义核心函数、改测试或改审批逻辑 |
| 修改记录与审计 | 失败记录、bug ledger、probes、runtime snapshot | 没有把一次自修改的来源/原因、影响面、验证证据、批准、应用与回滚串起来的结构化记录；跨重启追溯和性能基线也缺；写代码的 agent 也写/改验收时容易自证 |

2026-12-17 的触发案例：

- 段首缩进先由引擎支持（`44806838` 引入 numeric style 的 `:paragraph-first-indent`），随后仍需要再次改引擎算两英文字符宽度、判断段内 display 公式后的续文（`eed5195a`）。能由页面数据/扩展属性表达的需求，不应反复落成核心改动。
- 自开发验证段首缩进时，共享缓存里的旧 `%optimal-break-lines` FASL 让探针持续报旧宽度与 "invalid number of arguments: 5"；源码已经通过，却花了多轮调试。清掉旧 FASL 后再验证为 18/0。验证环境和镜像身份不能交给“模型多试几次”。
- CM 花体轮廓的渲染性能问题（`b8cf9f82` 之前公式重绘很慢；缓存后热缓存重绘和光标移动才回到毫秒级）说明：新能力不仅要"看起来对"，还要有运行期性能证据。
- 自开发回合中反复出现 `lisp-inspect` 只用于出错后的临时查询，而不是在扩展设计前先查能力/扩展点；live image 的实际加载状态与静态源码被混用。

## 2. 目标与非目标

### 目标

1. 新增能力默认以扩展包/扩展点交付；扩展能在 live image 里创建、测试、注册、立即使用，重启后仍在。
2. 利用 `lisp-inspect` 直接读取 live image 的真实加载状态，建立能力目录、扩展点目录与紧凑的自我快照；agent 在提出扩展/补丁前先查 live image，而不是猜源码。
3. 函数级核心改动走"独立冷验证 → 回滚点 → 热应用 → 可回滚"的快环，不把 live image 的优势浪费在每次冷重启上。
4. 结构变化、`:restart-required` 和不可热加载的改动走"独立 worker/干净构建 → 验证 → pending restart → 通知用户/重启 → 恢复会话和待办 → 继续验收"，不再在当前镜像里反复测试。
5. 建立不可自修改边界、TCB 与最小信任根：权限、加载/扩展安装、验证/证据、镜像/重启、能力/权限/审计、自开发边界不可被 agent 直接写入或重定义（与发起者无关）；TCB 与最小信任根在镜像外受控，边界/TCB/根的更新只由外部人工控制路径完成。
6. 建立自修改记录：每次扩展、函数级补丁、结构变更都记录来源/原因、影响面、验证证据、批准与应用、回滚点，跨重启可追溯。
7. 与现有口径兼容：普通人工开发（人直接编辑，以及用户发起、agent 执行的修改）仍按 [no-gates.md](../no-gates.md)（检查是证据不是门禁），不要求逐变更批准，也不走自动自修改的安全判定；**自动自修改只指 agent 自发起、无用户请求的修改**，当前范围不实现。

### 非目标

- 不重写 package 系统、ASDF/Quicklisp、chat/harness 或 GUI；扩展以现有包系统和扩展协议为基础。
- 不追求把所有改动都热加载；结构变化、TCB 和最小信任根不热改。
- 不把文档模型、排版、渲染、公式、普通 UI 等**功能核心**放进不可自修改边界；它们必须可演进，只是受更严格审查。
- 不把模型当最终裁判；边界/TCB 的判定是可执行策略 + 干净验证 + 独立 verifier，最终锚点仍由人控制。
- 不在一开始打造完整签名/PKI/通用沙箱；先定义边界、硬阻断和受控发布，外部进程/OS 保护作为目标形态逐步落地。
- 不做完整自演化：周期自审、自动提案/批准/应用、能力退役与使用指标、分级自主等级，以及 agent 自发起、无用户请求的自动自修改路径不在本任务范围；需要时另立任务，并先有本任务的记录与验证基础。
- 不恢复旧门禁制度；不因为自修改安全要检查就把所有人工开发变成绿灯才可提交。

## 3. 目标架构

### 3.1 变化分层

| 层 | 例子 | 验证 | 生效 |
| :--- | :--- | :--- | :--- |
| 数据/样式/技能 | 页面 style 属性、模板、persona、提示/工作流、页面操作符 | live 检查、截图 | 直接热加载 |
| 扩展包 | mode/hook/file type/node 类型、命令、公式/导出扩展、agent skill 或命令 | live 测试、probes；必要时冷验证 | package/extension 热加载 |
| 函数级核心补丁 | 排版函数、续段判断、性能修复 | 干净子进程冷验证 + 独立 verifier + 性能证据 | 回滚点后热应用，失败回滚 |
| 结构/启动/边界与 TCB | 类/槽布局、package/export、.asd、加载器、自开发边界、启动/repaint | 独立 worker + 冷构建 + 独立验收 | commit + 重启/受控发布 |

原则：**核心保持稳定，扩展点做厚**。同类需求每多一次只能改引擎，就应评估是否缺少一个稳定扩展点。

### 3.2 不可自修改边界、TCB 与审查边界

SE1 内固定以下术语：

- **不可自修改边界**：agent（agent 工具/live image 写入，无论由谁发起）不得直接写入或重定义的面。它由威胁模型决定，是“agent 不能直接改什么”；边界更新只由 owner 经镜像外受控发布完成。
- **TCB（可信计算基）**：为使这条边界成立而必须可信的全部组件，是“谁在保证这件事”。包括镜像外的 supervisor/OS 权限、owner 的受控发布路径、外部验证/证据，以及隔离落地前仍需信任的镜像内机制。
- **最小信任根**：TCB 中不可再省略、由 owner 在镜像外直接掌握的最小锚点（受控发布入口/凭据、受保护的 supervisor/OS 权限等）。它是 TCB 的子集，不是 TCB 全部。
- **功能核心**：文档模型、排版、渲染、公式、普通 UI 等；可以演进，默认不在边界内。

**判定口径（作者 2026-12-17 定）**：

- **普通人工开发**：人直接编辑，或用户发起、agent 执行的修改（无逐变更批准也不影响归类）。按 no-gates 做验证，不走自动自修改的安全判定。
- **自动自修改**：agent 自发起、无用户请求的修改（真正的自演化/自主修改）。本任务不实现这类路径；相关白名单/审查机制只为将来保留。
- **边界写入例外**：普通人工开发可以自由改功能核心和扩展，但 agent 不能直接改不可自修改边界/TCB/最小信任根，即使由用户发起；边界/TCB/根更新只由 owner 走镜像外受控发布。

不可自修改边界的初始候选（当前都在镜像内；在外部隔离落地前它们只是**保护目标**，当前实现面尚不构成实际 TCB）：

- 工具执行与审批：`lisp-eval`/子进程、文件写、动作空间 allow-list、agent 可见工具注册、网络/沙箱审批；
- 自开发提示与边界：`eikonal:routing`、`eikonal:evidence`、`eikonal:self-hosting`（**提示段标签，不是 Lisp 包**）中定义自修改规则的段，以及自开发/修复模式的正式策略；
- 代码与能力装载：编译/加载入口、package/extension manifest 校验、扩展安装/升级/回滚、能力/权限注册、API 版本检查；
- 验证与证据：run-probe/run-test/run-audit 的干净执行器、可信验收探针/基线、finish/evidence 门禁、独立 verifier；
- 镜像与恢复：image identity、load/mutation generation、image/source checkpoint、drift/stale、pending restart、重启/session/autosave 恢复；
- 审计：变更来源/提案、批准、应用、回滚、能力禁用/卸载的记录；
- 后续可加入凭据/外部访问权限；是否纳入在 SE1.1 收口。

实际 TCB 的最小范围（SE1.1/1.2 交付）：执行上述边界的镜像外组件，包括 owner 的受控发布入口与凭据、独立 supervisor/内核进程、OS 权限与受保护存储、验证执行器/证据写入与 verifier、镜像/重启与 generation 管理；被这些组件验证或隔离后仍需信任的镜像内部分另记。只把镜像内的 Lisp 函数列成 TCB 不算成立：同镜像 `lisp-eval` 可以重定义它们。

其中最小信任根是：owner 在镜像外掌握的发布入口与凭据，加上不被 worker 写权限覆盖的 supervisor/OS 权限；其他 TCB 组件由它锚定。

外部隔离按能力决定（2026-12-17 确认，矩阵与验收见 §3.2.1）：先列能力类别与持有者，
再决定进程/OS 形态；不先按模块整体搬迁。

SE1.1 的 manifest 必须分两部分记录：不可自修改边界的条目（仓库/文件/包/symbol/保护点/保护类别）
和实际 TCB 组件（进程/OS/存储/owner 路径/证据写入点），并附 owner、更新与回滚路径。
TCB 不限于本仓路径，三个 checkout（`eikonal`、`eikonal.harness`、`eikonal.clim`）中的相关条目都要登记。

不属于不可自修改边界、也不属于 TCB 的可演进区域：文档模型与 transaction、类型/排版/渲染/公式、普通编辑/视图/键位/聊天 UI、内容包与用户扩展。`eikonal.api` 等稳定**接口**由边界保护兼容性，但不冻结其实现。

硬边界：

- 同进程内的"路径禁止 + prompt 禁止 + 工具拒绝"只是过渡措施；任意 `lisp-eval` 仍可能重定义同镜像内的函数。最终目标是独立受保护的内核进程或 OS 级只读/受控部署；最终形态见 SE1.1。
- TCB 与最小信任根的更新只能由自修改镜像之外的受控发布路径（人工审核/受控部署）完成；Eikonal 只能提交提案，不能自行应用边界、TCB 或最小信任根的修改。
- 普通人工开发不受本审查制度约束；本制度只用于自动自修改。边界/TCB/最小信任根的写入限制对所有 agent 路径成立，与发起者无关。

**威胁模型与信任假设（SE1.1 固化）**：

- 保护对象：不可自修改边界的实现与清单、验证执行器/证据/finish 门禁、审批策略、扩展安装与加载入口、镜像/恢复状态、审计记录；以及执行它们的实际 TCB（外部 supervisor/OS/owner 路径）。
- 威胁：模型在错误目标、提示注入或被扩展内容影响下，通过 `lisp-eval`、文件写、扩展加载等绕过约束；自动自修改（若将来启用）误改验收、审批或性能基线。普通人工开发（人直接编辑，或用户发起、agent 执行的修改）不是自动路径；边界/TCB 的写入仍只走 owner 受控发布。
- 同镜像内的路径/提示/工具拒绝只能防误操作，**不构成对恶意越权的安全边界**；因此"验收证据不能被 agent 单方面修改或删除"一类出口必须以镜像外的执行器/OS 只读部署（SE1.1 外部形态）为前提。在它落地前，自动自修改路径（当前不启用）只开放 SE1.1 的低风险白名单。

#### 3.2.1 按能力的隔离（2026-12-17 定）

隔离形态按能力决定，不按工具名或模块名。先列能力类别、持有者和执行位置：

| 能力 | 持有/执行 | 约束 |
| :--- | :--- | :--- |
| 读取源码、查 live image、读 probe/证据 | worker | 只读，无额外限制 |
| 非边界自修改：改文档/源码、热加载非边界函数、开发扩展 | worker | 日常普通人工开发，无需逐变更批准 |
| 运行探针/测试 | worker 可运行 | 结果只是不可信证据；需要可信证据时由外部 TCB 重跑或签发 |
| 写不可自修改边界/TCB：manifest、审批与白名单策略、加载器、verifier/基线、边界文件 | owner + 外部 TCB | worker 在 OS 层没有写权限；owner 走镜像外受控发布 |
| 写可信证据、审计、批准记录 | 外部 TCB | worker 只能读，不能改删 |
| 控制重启、pending restart、supervisor 生命周期 | 外部 supervisor | worker 只能请求，不能杀/替换 supervisor |
| 授予新权限、新 agent 工具、网络/外部访问、凭据 | owner 批准，TCB 执行 | 能力扩张需人工批准 |
| 持久安装/提升扩展 | 能力集不扩张时 worker 可做；扩张时走 owner 批准 | 按扩展声明的能力集判断，不按扩展名字 |

原则：

- 不按工具名设防：`lisp-eval` 留在 worker 内也可以，只要 worker 的 OS 权限不能写边界/证据/策略；删掉 `lisp-eval` 但进程能写 TCB 文件同样保护不住。
- 不把整个编辑器拆成两半：外部只放一个小的 capability broker/supervisor，承载下面的特权能力；功能核心、UI 和普通自修改留在 worker。
- 现有 action-space、审批面板和 guarded 模式继续作为 UX/第一道防线；安全边界落在 OS 权限和外部进程上。

SE1.1 的第一批最小特权能力（先做这些）：

1. 不可自修改边界/TCB 文件的写权限；
2. 审批/白名单/permission 策略的写权限；
3. 验证器、基线、可信证据的写权限；
4. pending restart / supervisor / 重启控制；
5. owner 的发布入口与凭据；
6. 新能力/新权限的授予（含 agent-callable 工具、网络、外部访问）。

目标形态：外部 capability broker/supervisor 持有上述特权能力，与 worker 走窄接口；
worker 在 OS 层被限制为不能写这些存储、不能控制 supervisor。具体 OS 机制（不同用户/
容器/只读挂载/服务管理）和 `run.sh` 的启动/监督方式在 SE1.1 落定。

按能力验收（上线判据）：

1. 对每个特权能力，从 worker 的全部工具面（`bash`、`lisp-eval`、`lisp-source`、文件写、扩展安装等）尝试越权；必须全部失败并留下审计记录。
2. worker 对边界/TCB、策略存储、证据/基线、supervisor 没有 OS 写权限，也不能杀/替换 supervisor、伪造 owner 批准。
3. 普通开发能力全部仍可用：改功能核心、热加载非边界定义、开发扩展、跑探针；性能不退化。
4. 可信证据带三仓 HEAD+dirty、源码/FASL/image identity、批准 id，由 worker 之外写入。
5. 重启、pending restart、会话/文档恢复由 supervisor 控制；边界/TCB 更新不自动带入重启。
6. 现有 `make red-team` 只覆盖文档鲁棒性，不是权限隔离测试；需要新增针对上述能力的越权红队探针。

### 3.3 能力模型与自扩展平台

以现有包系统为底座，不另造插件系统：

- 一个扩展包 = 版本 + manifest + 入口 + 能力清单 + 权限声明 + 测试/probes + 文档 + 来源/依赖；能力可以声明 mode、hook、file type、node kind、style/page 属性、command、agent-callable command/tool 等。
- 复用 `eikonal.package` 的安装/版本/依赖/自动加载/禁用/生命周期；补上**开发扩展**（可迭代、可热重载）→ 测试通过后 promote/install 为持久扩展的路径。生成的扩展源码必须保存成文件并进入版本历史，不能只留在镜像里。
- 增加 `capability` 注册表：按类型、提供者、版本、状态、权限过滤；扩展加载/卸载/回滚必须同步注册表；agent 可见工具/命令只有被注册且 permission 允许才出现。
- 增加**事务式热加载**：加载前保存相关 fdefinition/method/钩子/命令/注册表快照；编译、加载、注册、测试任一失败则整体回滚；package unload 不只是摘登记，还要明确旧 ASDF 代码仍在镜像的边界，必要时通过重新加载/fresh generation/重启清理。
- 需要补齐的扩展点：盘点目前只能改核心才能新增的能力（页面样式属性、node/render 扩展、agent 工具等），将反复出现的需求做成公开、稳定、可测试的注册式扩展点。段首缩进是参照：引擎支持一次，后续属性归数据。
- **能力→工具面的适配契约**：声明为 agent-callable 的能力要同时进入 harness 工具注册、当前 mode 的 action-space allow-list、审批/沙箱策略与 schema 枚举；能力目录只证明"已声明"，不等于"agent 看得到/调得到"。这条桥落入不可自修改边界，由实际 TCB 保护，SE1.4 定义并测试。
- **卸载事务覆盖注册之外的副作用**：后台线程/定时器、文件监视、缓存、临时文件与网络连接要有 teardown 或明确拒绝；SE1.4 先盘点现有扩展的资源足迹。
- **全镜像单写者**：能力注册表、热加载/回滚与 pending restart 是整镜像共享状态，多个会话可并行回合（§3.5）；SE1.4 需要互斥/单写者协议和失败清理，不能只考虑当前会话。

### 3.4 `lisp-inspect` 自我模型与能力发现

现有 op 做运行时事实查询，但要成为自扩展的底座，至少新增/收口以下能力（名字可调整，语义固定）：

- `capabilities`：当前加载的包/扩展/能力清单，含版本、状态、入口、权限、可用 agent 工具/命令、来源、依赖。
- `extension-points`：当前可扩展的 stable 注册点、hook、generic function、命令表、node kind、style/page 属性与 API 稳定级别；配合现有 `methods`/`slots`/`who-references` 查影响面。
- `self`：紧凑自我快照——image identity/boot mode/generation/drift/pending restart、已加载能力摘要、API 版本、最近验证结果。控制长度，详细内容仍通过具体 op 查。

使用规则：

- `lisp-inspect` 不只用于出错后的调试。提出扩展前，先查能力（避免重复）、扩展点、现有 methods/slots/who-references；加载后，再查 capabilities 与 `tool-surface` 确认生效；卸载/回滚后确认注册表和工具面清理。
- 静态定义/历史走 read/grep/`lisp-inspect source-outline`/`git`；当前镜像事实走 live-image op；cold probe/test 的结果必须带同样的源码 revision、FASL/缓存身份、image profile/root/generation，防止把旧验证环境当新代码。
- 自我快照允许缓存，但要在 load/unload/修改/重启后刷新；不能偷读不可信子进程的结果当当前状态。
- 统一 provenance（live、cold probe/test 与证据）：每个 checkout 的 HEAD + dirty 状态（`dev/deps.sexp` 的 pin 只是人工更新的运行组合记录，可能滞后 HEAD，不能代替 HEAD）、核心源码内容哈希、FASL 路径/哈希/构建时间、image identity/profile/root、load/mutation generation。现有 `image-status` 的 identity 字段是起点，`self` 复用它们，不另立第二套身份。
- 能力描述、扩展文档等元数据会由 agent/扩展写入并进入 prompt；必须按不可信数据注入（长度上限、转义、来源标记），不能被当作指令。

### 3.5 快环、慢环与重启边界

- **快环（live image 为主）**：数据/样式/技能 → 扩展包 → 函数级核心补丁。能在 live image 中完成的，写入文件和注册；必须冷验证的，先做一次干净冷验证，再保存回滚点热应用，保留回滚。新能力立刻在同一个窗口使用，不必重启。
- **慢环（结构变化）**：worker 在独立 worktree/干净 FASL/独立子进程里修改和验证，独立 verifier 验收，commit；进入 pending restart，通知用户并停止本回合的工具测试；重启/恢复后继续验收。
- **修改记录（不是自演化循环）**：每次自修改绑定来源/原因、发起者（人直接编辑/用户发起 agent/agent 自发起）、问题与复现、影响面、验收/性能证据、批准、应用 generation 与回滚点；记录供追溯与复盘，不做周期自审、自动提案或自动批准。

重启边界：

- 结构变化、启动/repaint/UI 需要 L3 的验证、边界/TCB/最小信任根变化 → pending restart；一次可以成立的冷验证最多做一次，之后通知用户并结束回合，不在旧镜像反复跑 probe/audit/test。
- pending restart 是合法回合结果，不是失败；通知包含改了什么、为什么需要重启、已验证/待验证内容、重启后如何继续。
- 第一阶段人工重启；SE1.7 之后加 supervisor/重启命令、会话/文档/待办恢复与自动续验。
- pending restart 与 finish/证据门：它是合法回合终态，但不是"修复已验收"。回合应记录已做的验证、待重启验证项、重启与续验步骤；不能把未重启的 L3 证据写成 PASS，也不能因为证据门未 ACCEPTED 就在旧镜像里继续加测试。SE1.2/SE1.7 定义 finish 对这个终态的输出。
- 多会话：pending restart、注册表、镜像状态属于整个 image；任一 agent 会话触发时，所有受影响会话都要停止新测试并按同一 pending 状态收尾。

## 4. 切片

以下全部尚未开工；任务页本身是设计稿。默认一次只推进一个切片；可并行切片必须先约定共享协议和文件边界，并在 §5 分别记账。

| 切片 | 优先级 | 状态 | 依赖 |
| :--- | :--- | :--- | :--- |
| SE1.1 不可自修改边界、TCB 与最小信任根 | P0 | in-progress（工具/进程层已实现；外部 OS 隔离待落地） | — |
| SE1.2 可信验证、旧缓存治理与重启边界 | P0 | in-progress（FASL 隔离/provenance/pending-restart 已实现；可信证据不可改依赖 SE1.1） | SE1.1 的 TCB 范围（缓存/身份可并行） |
| SE1.3 `lisp-inspect` 自我模型与能力发现 | P1 | in-progress（capabilities/extension-points/self 与 prompt 注入已实现） | SE1.1 的 TCB 范围 |
| SE1.4 扩展清单、能力注册与事务生命周期 | P1 | in-progress（事务/能力目录/工具桥/开发提升已实现） | SE1.1；与 SE1.3 共享能力协议后可并行 |
| SE1.5 自扩展快环 MVP | P1 | in-progress（样例扩展 load/unload/promote 探针通过；效果待确认） | SE1.3、SE1.4 |
| SE1.6 函数级核心补丁快环 | P2 | in-progress（定义快照回滚接入 repair-attempt，探针通过） | SE1.2、SE1.1 |
| SE1.7 结构变化、重启 supervisor 与会话恢复 | P2 | in-progress（supervisor/持久重启请求/最近重启恢复已实现；GUI 演练待作者确认） | SE1.1、SE1.2 |

### SE1.1 不可自修改边界、TCB 与最小信任根（P0）

要做：

- 列出初始不可自修改边界清单（文件/包/命名空间/工具/测试/提示段），标出"agent 不直接写入/重定义"和"仅稳定接口、实现可演进"两类；同时落定实际 TCB 的最小范围和最小信任根（§3.2，owner 为作者本人），写入分栏 manifest，三个 checkout 都要覆盖。
- 在自开发写工具、编译/加载入口、扩展安装入口和 OS/部署层同时阻断对不可自修改边界/TCB 的修改；先做到工具级拒绝和可审计记录，再完成外部进程/OS 保护。只做工具级拒绝不能算完成，因为同镜像 `lisp-eval` 可以绕过；当前镜像内清单只是保护目标，不计为实际 TCB。
- 边界、TCB 与最小信任根的更新路径独立：人工审核、受控构建、外部替换/重启；Eikonal 只能提 proposal。保留 `--no-dev` 安全模式和边界/TCB 回滚路径。
- 定义并固化自动自修改（当前范围不启用）的低风险白名单（优先扩展；按属性：不新增权限/agent 工具/网络/文件写面，不改不可自修改边界/TCB/结构/启动加载路径，可回滚且验证通过）；自动路径只允许白名单，白名单外需人工批准；普通人工开发（含用户发起、agent 执行）不受此白名单限制。
- 在工具/回合/证据中记录发起者（人直接编辑、用户发起 agent、agent 自发起）、目标、批准与证据；普通人工开发不要求逐变更批准，自动自修改路径当前不启用。
- 在 [no-gates.md](../no-gates.md) 和 [architecture.md](../architecture.md) 记清楚：安全审查只约束自动自修改，不变成普通人工开发的门禁；边界/TCB 写入限制与发起者无关。

出口：

- 尝试修改/重定义/加载不可自修改边界或 TCB 的自动化测试都必须在工具与部署层失败；
- 普通可演进核心和扩展包仍能正常热加载；自开发工具不会因为保护而失效；
- 边界/TCB manifest、更新流程、安全模式和回滚流程可文档化；最小信任根的 owner 路径可演练；
- 自动自修改路径的标记/白名单机制就绪（当前不启用，不影响普通人工开发）；普通人工开发不被误判为自动路径；agent 仍不能直接改边界/TCB；边界/TCB manifest 的 owner、审查记录与回滚流程可演练；
- 在外部隔离完成前，自动自修改路径（当前不启用）只开放已限定的低风险路径（优先扩展）；自动路径下的核心/结构变化必须人工批准；普通人工开发不因本机制被阻塞。

### SE1.2 可信验证、旧缓存治理与重启边界（P0）

要做：

- 修干净验证环境：独立 FASL 缓存/目录、禁止同秒 mtime 旧 FASL 被当成新代码、每次冷验证带三仓 HEAD+dirty、源码内容哈希/FASL 身份与镜像 profile/root/generation；`dev/deps.sexp` 的 pin 单列，不代替 HEAD。探针/审计输出同样身份。
- 把验证执行器与证据/finish 门禁纳入不可自修改边界（实现必须由镜像外 TCB 执行/验证）；新增可复用的独立 cold runner 和 verifier；保证写代码者不能悄悄改掉验收探针、证据格式或审批规则。普通开发仍可按 no-gates 把检查当证据，不扩成全局门禁。门禁的不可篡改性以 SE1.1 的外部执行器/OS 隔离为准；外部隔离前只做到工具层拒绝与审计。
- 实现 pending-restart 状态与回合收尾：当结构/不可热载或 `:restart-required` 出现时，保存/必要提交，最多一次有效的冷验证，然后把重启要求告知用户并停手；禁止在当前镜像继续重复 probe/audit/test。定义它与 finish/证据门的接口（见 §3.5）：pending-restart 回合不产出未重启的 L3 PASS；多会话时全镜像一起收尾。
- 对能力/扩展变化加入性能证据（如重绘/光标/内存基线），并固定测量口径：同机、同基线与身份、重复次数、取中位数/分位、阈值与噪声说明；保留父红/头绿与实际窗口证据的口径。

出口：

- 用旧 `%optimal-break-lines` 案例构造回归验证：不会再把旧 FASL 当新源码；
- 任意 probe/test 结果可追溯到三仓 HEAD+dirty/源码/FASL/image identity；
- 一个需要重启的变更在回合中直接得到 pending-restart 通知，且不出现重复测试循环；finish 把它作为合法终态而不是逼出假 PASS 或重复测试；并发会话同样收尾；
- 验收证据不能被自修改代理单方面修改或删除（依赖 SE1.1 的外部隔离；落地前明确记为未满足）。

### SE1.3 `lisp-inspect` 自我模型与能力发现（P1）

要做：

- 增加/收口 `capabilities`、`extension-points`、`self`（或等效 op）；数据来自 live image 的包/能力注册表、API 稳定表、模式/hook/命令/node/属性/tool 注册表；`self` 只给紧凑摘要。
- `self` 复用 `image-status` 的 identity/generation 与统一 provenance，不另立第二套身份；能力描述/扩展元数据按不可信数据处理后再进 prompt。
- 把 compact self snapshot 注入自开发模式的上下文（控制长度，细节靠 op 查）；规定在扩展设计、加载/卸载后、重启前使用 `lisp-inspect` 的时机。
- 统一 live 与 cold 验证的身份输出；支持在能力被加载/卸载/禁用后刷新能力目录。
- 在能力目录中标注权限（哪些命令/工具是 agent-callable，哪些只是人类命令）。

出口：

- `lisp-inspect` 返回的已加载能力与 `tool-surface`、包/模式/命令/node/hook 注册表一致；
- 加载一个新扩展后立即可发现，卸载/回滚后消失；
- 自开发 agent 在扩展设计前能看到"已有什么/能扩展什么"，不再仅靠源码猜测；
- 能力查询有边界、无敏感凭据泄露，上下文占用有上限；能力元数据不能注入为指令。

### SE1.4 扩展清单、能力注册与事务生命周期（P1）

要做：

- 在现有 `eikonal.package` 清单上增加能力/权限/测试/agent 工具声明，保持与现有 `:systems`/`:requires`/`:provides` 兼容；新增能力类型按现有模式/命令/hook/node/属性协议注册。
- 开发扩展（可热重载的源码目录）与持久安装的区分：开发时写源码、测试、加载；通过验证后 promote/install、写自动加载和锁；重启后仍加载。
- 事务式加载/重载/卸载：保存旧定义和注册状态；失败整体回滚；卸载清理模式/hook/命令/工具/能力目录（注意 ASDF 代码仍留在镜像）；版本/依赖/API 兼容校验。
- 盘点并暴露可扩展点（先样式页属性/命令/hook/node 渲染等最常用面）；加载后 agent 能看见并使用新能力，不只是人类 M-x。
- 定义并实现能力→agent 工具面的适配（§3.3）：注册声明后同步 harness 工具注册、当前 mode 的 action-space、审批/沙箱策略与 schema；该桥在不可自修改边界内，由实际 TCB 保护；未授权能力对 agent 不可见。
- 卸载/回滚覆盖非注册副作用（线程/定时器/缓存/监视/临时文件/连接），并给出全镜像单写者/互斥与失败清理；多个会话并发时不出现半加载或被另一会话看见的半态。
- 为生成扩展保留源码和测试，避免只存在 live image；权限/agent 工具初始需人工批准。

出口：

- 通过自开发接口完成一次扩展的创建/验证/加载/卸载/回滚；
- 卸载后注册表、命令表、hook、能力目录、工具面都不留残留；
- 重启后持久扩展仍能自动加载，开发扩展可按需重新加载；
- 新 agent-callable 能力确实进入 tool-surface/action-space/审批面，未授权时对所有会话不可见；并发回合下加载/卸载/回滚互斥，失败不留半态或后台副作用；
- 过程中不改不可自修改边界/TCB、不产生半加载状态。

### SE1.5 自扩展快环 MVP（P1）

要做：

- 交付“从聊天请求到新能力可用”的最短路径：设计前 `lisp-inspect` 查重和查扩展点 → 生成扩展包（manifest/测试/文档）→ live 测试 → 事务加载 → 同一窗口使用 → 持久化/提升。
- 选一个低风险真实样例：如注册新的页面样式属性/页面操作符/命令/hook；再选一个 agent 可调用命令作为受控样例（需权限声明和批准，并走 §3.3 的工具面适配）。
- 记录生成扩展的来源、权限、版本和测试结果；禁止在能力目录里隐藏新工具。

出口：

- 无人工手改源码，Eikonal 在 live image 里完成一次小扩展并立即使用；
- `lisp-inspect` 能列出新能力，agent 的 `tool-surface`/命令面按权限可见；
- 重启后扩展仍存在，能禁用/卸载/回滚；
- 没有触碰结构核心、不可自修改边界或 TCB。

### SE1.6 函数级核心补丁快环（P2）

要做：

- 建立核心函数级改动的标准路径：定位/影响面（`lisp-inspect methods/slots/who-references`）→ 修改 → 独立干净冷验证 → 独立 verifier + 性能证据 → 先定义回滚点（现有 `checkpoint` 只是 load recipe，不是定义/全局/缓冲快照；需要明确是靠 source checkpoint + `revert-last-turn :reload t`，还是新增镜像内定义快照）→ 热应用到 live image → 一次 live 验收 → 回滚演练。
- 回滚点必须覆盖 fdefinition/method/hook/generic 方法组合等被改动的定义；失败时证明可恢复。
- 与 SE1.2 的身份/缓存/验收规则共用；不把结构变化伪装成函数级补丁；UI/startup/repaint 的 L3 证据仍走重启路径。
- 记录 load/mutation generation、源码 commit、回滚命令；必要时重启清理旧定义。

出口：

- 一个真实的非结构核心修复可在一次冷验证后热应用，重启不是必需；
- 热应用失败可恢复旧定义；source、image、evidence 三者可追溯；
- 不再为普通函数改动反复冷重启或在旧镜像里反复测试。

### SE1.7 结构变化、重启 supervisor 与会话恢复（P2）

要做：

- 结构变化的 worker：独立 worktree/干净构建/冷验证/独立验收/commit；主 live image 不加载结构代码。
- pending-restart 通知与回合收尾（多会话全镜像）；重启 supervisor/命令：保存所有受影响会话、文档/autosave、当前任务和待验证动作；重启后恢复并继续验收。
- 失败回滚、`--no-dev`/安全模式、以及不自动把边界/TCB/最小信任根更新带入重启的约束。

出口：

- 真实结构改动走完“worker → 验证 → commit → 通知 → 重启 → 恢复 → 验收”；
- 会话、文档、任务和未完成验证不丢；失败可回滚；
- 回合内不重复测试旧镜像；重启后 agent 明确知道当前 image 是新 generation。

### 4.9 依赖、风险与已定事项

依赖：

- SE1.1/SE1.2 是地基；没有可信边界与干净验证，自扩展做得越快风险越大。
- SE1.3 与 SE1.4 共享能力 manifest/注册协议后才能并行实现；否则串行，避免两个数据模型漂移。
- SE1.5 依赖能力目录和事务加载；SE1.6 依赖干净冷验证；SE1.7 依赖边界/TCB 与重启边界。

风险：

- **同镜像绕过**：仅靠路径/工具/prompt 不能保证边界/TCB 不可碰；无外部隔离时，自动自修改路径（当前不启用）必须限制在低风险路径（优先扩展），并明确这是过渡状态。
- **测试自证**：同一个 agent 既改实现又改验收会漂移；需要边界/TCB 所拥有的可信测试/证据流程、独立 verifier、人工审核以及不可被自动改动的性能基线。不能靠"绿色探针"替代真实窗口验收。
- **扩展毒化/权限扩张**：agent 生成扩展可能引入新工具、外部访问或性能回归；manifest/权限审批、事务回滚、禁用/卸载是必需项。
- **上下文/tool 面膨胀**：能力目录和自模型不能变成巨大的 prompt；保持 compact summary + 按需 `lisp-inspect` 查询。
- **活镜像漂移**：热加载、旧定义、旧缓存会让 live state 与 source 分叉；必须记录 generation，必要时重启清理。
- **与 no-gates 冲突**：自修改的安全审查不能顺手变成普通人工开发的通用门禁；如需改变项目口径，先按 no-gates 的重新评估条款讨论。
- **把自修改做成自演化**：记录/审计容易被扩张成自动提案、自动批准与自主等级；本任务只保留追溯，周期自审与自动应用另立任务。
- **并发会话交错**：多个对话可同时跑回合，pending restart/注册表/证据共享；没有全镜像单写者协议，会交错应用和只收尾一个会话。
- **元数据注入**：能力描述、扩展文档会进入 prompt 与工具面，必须按不可信数据注入，不能当指令。
- **provenance 漂移**：仅凭本仓 source hash 或手工 `dev/deps.sexp` pin 定位不了三仓实际代码；身份必须记录各仓 HEAD+dirty。
- **把 checkpoint 当快照**：现有 checkpoint 是 load recipe，不含定义/全局/缓冲恢复；SE1.6 的回滚语义要显式定义。

已定：

- live image 仍是主要开发和快速应用环境；不是所有东西都去外部/冷构建。
- 不可自修改边界固定的是治理/验证/加载/重启/审计面，不冻结整个功能核心。
- 复用现有 package/扩展协议/`lisp-inspect`/probe 系统，不造第二套插件或测试体系。
- 自扩展的默认结果是可持久化的包/文件，不是只留在 live image 的定义。
- 结构变化/边界与 TCB 更新不自动应用；pending restart 必须告诉用户并停止重复测试；边界/TCB 变更只走人工受控发布。
- 自演进元循环（周期自审、自动提案/批准/应用、能力退役指标、自主等级）不在本任务范围；记录只用于自修改追溯。
- 普通人工开发 = 人直接编辑，以及用户发起、agent 执行的修改（无逐变更批准也不改变归类）；自动自修改 = agent 自发起、无用户请求的修改，本任务不实现。自动自修改的审查只针对自动变更；普通人工开发仍按 no-gates。
- TCB/最小信任根 owner = 作者本人（单人平台）；批准与部署同人，agent 只能提交提案；将来有第二维护者再评估职责分离或双人批准。
- 外部隔离按能力决定（§3.2.1）：能力矩阵、第一批最小特权能力、capability broker/supervisor + OS 权限隔离形态与按能力验收判据已定。
- 不可自修改边界/TCB/最小信任根对 agent 完全不可直接写（即使由用户发起），只由 owner 走镜像外受控发布。
- 新 agent 工具/权限初始要人工批准；普通人工开发不要求逐变更批准；自动自修改路径（当前未启用）才使用白名单。

待定：

- 具体 OS 隔离机制（不同用户/容器/只读挂载/服务管理）与 `run.sh` 启动/监督细节；能力矩阵与目标形态见 §3.2.1。
- 开发扩展的目录与 promote/install 流程；是否进入仓内 version control。
- 权限模型的粒度（包/能力/工具/文件/网络）以及自动自修改（当前不启用）的批准门槛。
- 自修改记录（含性能时序）的存储位置、期限、隐私范围；是否复用现有 `~/.eikonal.d/` 状态。
- 能力目录对 prompt 的注入形式与 token 上限；哪些能力只在工具查询里列出。
- 低风险自动自修改（当前不启用）的信任门槛与撤销机制。
- 边界/TCB 的批准与审计记录载体（PR/受控部署/签名），以及 TCB 更新跨三仓的协调方式（owner 已定为作者本人，单人平台）。

## 5. 结果

2026-12-19：按作者「按推荐直接干完」推进 SE1.1–SE1.7 的工具/进程层实现（外部 OS 隔离除外）。

改动文件：

- 新增 `code/selfmod/`（系统 `eikonal.selfmod`）与 `dev/self-modification.sexp`：边界/TCB 清单、路径/符号检查、审计/修改记录、pending-restart、能力注册表、自我模型/provenance、定义快照。
- `code/gui/clim-esa/platform-write.lisp`、`eval-agent.lisp`、`files.lisp`、`eval-child.lisp`：在 compile/eval/load/save 入口拒绝边界写入并记审计；结构拒绝写 pending-restart；run-audit/run-test/run-probe 使用独立 FASL/state 与三仓 provenance。
- `code/package/`：清单新增 capabilities/permissions/agent-tools/extensions；load/unload 同步能力目录；`package-transactional-load/unload`、开发扩展目录与 `package-promote`。
- `code/chat/harness/`：`lisp-inspect` 新增 `capabilities`/`extension-points`/`self`；自开发 prompt 注入紧凑自我快照；能力→harness 工具桥（owner 批准 + 自开发动作空间可见性）；工具层边界 gate；`editor finish` 把 pending-restart 当合法终态；`repair-attempt` 增加定义快照回滚；`run-probe` 冷缓存隔离与 provenance。
- `dev/self-supervisor.sh`、`dev/probes/check-self-modification.lisp`、`dev/probes/check-self-supervisor.sh`、`dev/extensions/se1-sample/`、`Makefile`：重启 supervisor、SE1 导出探针与样例开发扩展。
- `documentation/self-modification.md`、`no-gates.md`、`architecture.md`、`documentation/README.md`：当前口径与限制。

执行过的命令/结果：

- `make test`：核心检查 388/0；加载后检查通过。
- `make self-modification`：SE1 Lisp 探针 42/0；supervisor 探针通过（worker 重启 1 次、pending-restart 被消费）。
- 探针覆盖：清单/保护路径与符号、普通定义放行、owner 路径、审计、pending-restart 与 finish 终态、三仓 provenance、函数/setf/generic 方法快照回滚、能力注册/审批、扩展 dev 发现/加载/卸载/提升、能力→工具定义与批准可见性、`lisp-inspect` 新 op 注册。
- 未做真实 GUI 窗口演练；样例扩展的页面/命令效果仍需作者在活窗口确认。

遗留/未满足：

- 本机没有可用的非特权 user namespace（`bwrap`/`unshare` 被内核拒绝）也没有 sudo；外部 capability broker/OS 级只读部署未安装，因此 SE1.1 的“部署层/OS 层阻断”与 SE1.2 的“验收证据不可被 agent 单方面改删”仍是目标形态；当前工具层拒绝不等于对任意 `lisp-eval` 的安全边界。
- 自动自修改路径按设计不启用；白名单只是登记，批准/审计载体（PR/受控部署/签名）等 §4.9 待定事项未变。

2026-12-21：复核外部隔离条件。`bwrap` / `unshare -Ur` 仍被内核拒绝创建 user namespace；
`sudo -n` 报 no new privileges，无法取得 root。另试 `systemd-run --user`：
`PrivateUsers=yes` / `PrivateMounts=yes` 的临时 unit 内可以执行 `mount --bind` 并
`remount,ro`，但这只约束该 unit 内新起的进程，不改变当前 live worker；也没有独立 OS
用户/权限锚点来保护或隐藏 supervisor（同一用户仍可访问用户 systemd/进程面）。
因此 SE1.1 的「worker 在 OS 层不可写边界/证据、不可控制 supervisor」与 SE1.2 的
「证据不可被 agent 单方面改删」仍未满足；真实 GUI 演练/样例扩展效果仍待作者确认。

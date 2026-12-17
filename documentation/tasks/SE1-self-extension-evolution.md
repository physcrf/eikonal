# SE1 自扩展与自演进：live image 优先的能力平台与最小信任根

> 状态：`design`（未开工，2026-12-17）。
> 来源：作者 2026-12-17 关于「live image 特性怎么充分利用」「自扩展、自演进」「`lisp-inspect` 直接读取 live image」「核心改动需重启时直接通知用户」「绝对核心由谁审查」的连续讨论；以及当天 CM 轮廓重绘卡顿、段首缩进再次改引擎、自开发验证被旧 FASL 阻塞的实例。
> 范围：eikonal 的扩展能力目录与热加载、`lisp-inspect` 自我模型、函数级与结构级自演进、重启与会话恢复、最小信任根（TCB）及审查边界。不重做 package/harness，不把全部功能核心冻结。
> 相关：[chat.md](../chat.md)、[extending.md](../extending.md)、[package-system.md](../package-system.md)、[architecture.md](../architecture.md)、[runbook.md](../runbook.md)、[no-gates.md](../no-gates.md)、[harness-devtools.lisp](../../code/chat/harness/harness-devtools.lisp)、[harness-mode-prompt.lisp](../../code/chat/harness/harness-mode-prompt.lisp)、[platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)、[eval-agent.lisp](../../code/gui/clim-esa/eval-agent.lisp)。

## 0. 一句话

把 live image 从「自开发时热加载和调试的镜像」升级成「可以安全积累能力的平台」：大部分能力以扩展包和经过验证的热加载落地，函数级核心补丁先做冷验证再 checkpoint 热应用，只有结构变化才重启；用一层自修改代码永远碰不到的最小信任根来审查和隔离所有自动变更。

## 1. 现状与触发事实

已有基础：

- live image 内有 `lisp-inspect`（当前 19 个只读 op，含 `describe`/`methods`/`slots`/`who-references`/`image-status`/`tool-surface`/`checkpoint`/`stale`/`session`/`transcript`/`source-outline`/`git`）、`lisp-eval`、`lisp-source`、`lisp-load`、`image-status`、checkpoint、`revert-last-turn`、`run-probe`/`run-test`/`run-audit` 与 finish evidence。
- 扩展面已存在：`eikonal.package` 负责安装/加载/卸载/自动加载/锁与生命周期；major/minor mode、hook、file type、command、node 类型、公式/图片等对象、主题与 `eikonal.api` 稳定接口可以用包扩展。
- 会话可持久化，文档有 autosave；已有 `restart-last-turn`、stale-turn 修复等恢复工具。
- 自开发模式 (`runtime-dev`) 已经有"结构改动需要重启""不要热载运行中的 harness/桥/标准树"等约束。

缺口：

| 面 | 已有 | 缺 |
| :--- | :--- | :--- |
| 能力发现 | `eikonal.package` 的 install/load/unload/describe；`lisp-inspect` 可逐个查询 | 没有 a) 已加载扩展/能力清单，b) 扩展点清单，c) 把当前扩展补丁和 load-generation 等合成可用于 prompt 的自模型，d) “加载后 agent 是否真的看得到、调得到”的核对 |
| 自扩展 | 扩展包可以热加载、注册模式和命令 | 缺少事务式热加载/回滚、dev 扩展到 installed package 的升级路径、能力目录、agent-callable 工具/技能的可发现性；package unload 只摘注册，ASDF 代码仍在镜像 |
| 自演进快环 | `lisp-source`/`lisp-load`/checkpoint；探针和 image-status | 没有 "干净冷验证 → checkpoint → 热应用 → 回滚" 的标准通道；子进程 FASL 与 live image 身份不一致；旧编译缓存会让测试看起来是旧代码 |
| 重启与结构变化 | `:restart-required`、`image-status`、restart-turn | 没有 pending-restart 作为一等状态，没有"通知用户后停手"的统一回合收尾，没有重启后恢复会话、待办和继续验收；容易把当前镜像的旧定义反复测试 |
| 信任根 | 工具/审批/自托管提示已有局部约束 | 没有绝对核心清单和发布边界；自开发代码与 TCB 在同一个 Lisp image 内，路径/提示约束挡不住 `lisp-eval` 重定义核心函数、改测试或改审批逻辑 |
| 自演进元循环 | 失败记录、bug ledger、probes、runtime snapshot | 没有结构化信号/提案/影响的统一账本；没有独立 verifier、分级自主和性能基线；写代码的 agent 也写/改验收时容易自证 |

2026-12-17 的触发案例：

- 段首缩进先由引擎支持（`44806838` 引入 numeric style 的 `:paragraph-first-indent`），随后仍需要再次改引擎算两英文字符宽度、判断段内 display 公式后的续文（`eed5195a`）。能由页面数据/扩展属性表达的需求，不应反复落成核心改动。
- 自开发验证段首缩进时，共享缓存里的旧 `%optimal-break-lines` FASL 让探针持续报旧宽度与 "invalid number of arguments: 5"；源码已经通过，却花了多轮调试。清掉旧 FASL 后再验证为 18/0。验证环境和镜像身份不能交给“模型多试几次”。
- CM 花体轮廓的渲染性能问题（`b8cf9f82` 之前公式重绘很慢；缓存后热缓存重绘和光标移动才回到毫秒级）说明：新能力不仅要"看起来对"，还要有运行期性能证据。
- 自开发回合中反复出现 `lisp-inspect` 只用于出错后的临时查询，而不是在扩展设计前先查能力/扩展点；live image 的实际加载状态与静态源码被混用。

## 2. 目标与非目标

### 目标

1. 新增能力默认以扩展包/扩展点交付；扩展能在 live image 里创建、测试、注册、立即使用，重启后仍在。
2. 利用 `lisp-inspect` 直接读取 live image 的真实加载状态，建立能力目录、扩展点目录与紧凑的自我快照；agent 在提出扩展/补丁前先查 live image，而不是猜源码。
3. 函数级核心改动走"独立冷验证 → checkpoint → 热应用 → 可回滚"的快环，不把 live image 的优势浪费在每次冷重启上。
4. 结构变化、`:restart-required` 和不可热加载的改动走"独立 worker/干净构建 → 验证 → pending restart → 通知用户/重启 → 恢复会话和待办 → 继续验收"，不再在当前镜像里反复测试。
5. 建立最小绝对核心（TCB）：权限、加载/扩展安装、验证/证据、镜像/重启、能力/权限/审计、自开发边界不可被自修改或自扩展触碰；核心更新只由外部人工控制路径完成。
6. 建立自演进元循环：信号 → 提案 → 影响与测试 → 独立验证 → 分级批准 → 应用 → 账本/淘汰；自主等级逐步提高。
7. 与现有口径兼容：普通人工开发仍按 [no-gates.md](../no-gates.md)（检查是证据不是门禁）；**只有自动自修改/自演进的申请**才走核心的安全判定。

### 非目标

- 不重写 package 系统、ASDF/Quicklisp、chat/harness 或 GUI；扩展以现有包系统和扩展协议为基础。
- 不追求把所有改动都热加载；结构变化和 TCB 不热改。
- 不把文档模型、排版、渲染、公式、普通 UI 等**功能核心**全部冻结进 TCB；它们必须可演进，只是受更严格审查。
- 不把模型当最终裁判；TCB 的判定是可执行策略 + 干净验证 + 独立 verifier，最终安全边界仍由人控制。
- 不在一开始打造完整签名/PKI/通用沙箱；先定义边界、硬阻断和受控发布，外部进程/OS 保护作为目标形态逐步落地。
- 不恢复旧门禁制度；不因为自演进安全要检查就把所有人工开发变成绿灯才可提交。

## 3. 目标架构

### 3.1 变化分层

| 层 | 例子 | 验证 | 生效 |
| :--- | :--- | :--- | :--- |
| 数据/样式/技能 | 页面 style 属性、模板、persona、提示/工作流、页面操作符 | live 检查、截图 | 直接热加载 |
| 扩展包 | mode/hook/file type/node 类型、命令、公式/导出扩展、agent skill 或命令 | live 测试、probes；必要时冷验证 | package/extension 热加载 |
| 函数级核心补丁 | 排版函数、续段判断、性能修复 | 干净子进程冷验证 + 独立 verifier + 性能证据 | checkpoint 后热应用，失败回滚 |
| 结构/启动/TCB | 类/槽布局、package/export、.asd、加载器、自开发边界、启动/repaint | 独立 worker + 冷构建 + 独立验收 | commit + 重启/受控发布 |

原则：**核心保持稳定，扩展点做厚**。同类需求每多一次只能改引擎，就应评估是否缺少一个稳定扩展点。

### 3.2 绝对核心（TCB）与审查边界

TCB 应是可审计的小内核，不是整个 eikonal。初始候选清单：

- 工具执行与审批：`lisp-eval`/子进程、文件写、动作空间 allow-list、agent 可见工具注册、网络/沙箱审批；
- 自开发提示与边界：`eikonal:routing`、`eikonal:evidence`、`eikonal:self-hosting` 中定义自修改规则的段，以及自开发/修复模式的正式策略；
- 代码与能力装载：编译/加载入口、package/extension manifest 校验、扩展安装/升级/回滚、能力/权限注册、API 版本检查；
- 验证与证据：run-probe/run-test/run-audit 的干净执行器、可信验收探针/基线、finish/evidence 门禁、独立 verifier；
- 镜像与恢复：image identity、load/mutation generation、checkpoint、drift/stale、pending restart、重启/session/autosave 恢复；
- 审计：变更提案、批准、应用、回滚、能力退役的记录；
- 后续可加入凭据/外部访问权限；是否纳入在 SE1.1 收口。

不属于 TCB 的可演进区域：文档模型与 transaction、类型/排版/渲染/公式、普通编辑/视图/键位/聊天 UI、内容包与用户扩展。`eikonal.api` 等稳定**接口**由 TCB 保护兼容性，但不冻结其实现。

硬边界：

- 同进程内的"路径禁止 + prompt 禁止 + 工具拒绝"只是过渡措施；任意 `lisp-eval` 仍可能重定义同镜像内的函数。最终目标是独立受保护的内核进程或 OS 级只读/受控部署；最终形态见 SE1.1。
- TCB 更新只能由自修改镜像之外的受控发布路径（人工审核/受控部署）完成；Eikonal 只能提交提案，不能自行应用 TCB 修改。
- 普通人工开发不受本审查制度约束；本制度只用于自动自修改/自演进提案。

### 3.3 能力模型与自扩展平台

以现有包系统为底座，不另造插件系统：

- 一个扩展包 = 版本 + manifest + 入口 + 能力清单 + 权限声明 + 测试/probes + 文档 + 来源/依赖；能力可以声明 mode、hook、file type、node kind、style/page 属性、command、agent-callable command/tool 等。
- 复用 `eikonal.package` 的安装/版本/依赖/自动加载/禁用/生命周期；补上**开发扩展**（可迭代、可热重载）→ 测试通过后 promote/install 为持久扩展的路径。生成的扩展源码必须保存成文件并进入版本历史，不能只留在镜像里。
- 增加 `capability` 注册表：按类型、提供者、版本、状态、权限过滤；扩展加载/卸载/回滚必须同步注册表；agent 可见工具/命令只有被注册且 permission 允许才出现。
- 增加**事务式热加载**：加载前保存相关 fdefinition/method/钩子/命令/注册表快照；编译、加载、注册、测试任一失败则整体回滚；package unload 不只是摘登记，还要明确旧 ASDF 代码仍在镜像的边界，必要时通过重新加载/fresh generation/重启清理。
- 需要补齐的扩展点：盘点目前只能改核心才能新增的能力（页面样式属性、node/render 扩展、agent 工具等），将反复出现的需求做成公开、稳定、可测试的注册式扩展点。段首缩进是参照：引擎支持一次，后续属性归数据。

### 3.4 `lisp-inspect` 自我模型与能力发现

现有 op 做运行时事实查询，但要成为自扩展的底座，至少新增/收口以下能力（名字可调整，语义固定）：

- `capabilities`：当前加载的包/扩展/能力清单，含版本、状态、入口、权限、可用 agent 工具/命令、来源、依赖。
- `extension-points`：当前可扩展的 stable 注册点、hook、generic function、命令表、node kind、style/page 属性与 API 稳定级别；配合现有 `methods`/`slots`/`who-references` 查影响面。
- `self`：紧凑自我快照——image identity/boot mode/generation/drift/pending restart、已加载能力摘要、API 版本、最近验证结果。控制长度，详细内容仍通过具体 op 查。

使用规则：

- `lisp-inspect` 不只用于出错后的调试。提出扩展前，先查能力（避免重复）、扩展点、现有 methods/slots/who-references；加载后，再查 capabilities 与 `tool-surface` 确认生效；卸载/回滚后确认注册表和工具面清理。
- 静态定义/历史走 read/grep/`lisp-inspect source-outline`/`git`；当前镜像事实走 live-image op；cold probe/test 的结果必须带同样的源码 revision、FASL/缓存身份、image profile/root/generation，防止把旧验证环境当新代码。
- 自我快照允许缓存，但要在 load/unload/修改/重启后刷新；不能偷读不可信子进程的结果当当前状态。

### 3.5 三种循环与重启边界

- **快环（live image 为主）**：数据/样式/技能 → 扩展包 → 函数级核心补丁。能在 live image 中完成的，写入文件和注册；必须冷验证的，先做一次干净冷验证，再 checkpoint 热应用，保留回滚。新能力立刻在同一个窗口使用，不必重启。
- **慢环（结构变化）**：worker 在独立 worktree/干净 FASL/独立子进程里修改和验证，独立 verifier 验收，commit；进入 pending restart，通知用户并停止本回合的工具测试；重启/恢复后继续验收。
- **元循环（自演进）**：从信号（失败、卡顿、用户纠正、probe 失败、使用/未使用能力）生成提案；绑定问题、复现、影响面、验收测试、性能基线、风险和回滚；经对应审查后应用；在演进账本记录结果。周期自审可在后续加，不与用户触发任务混为一个黑箱。

重启边界：

- 结构变化、启动/repaint/UI 需要 L3 的验证、TCB 变化 → pending restart；一次可以成立的冷验证最多做一次，之后通知用户并结束回合，不在旧镜像反复跑 probe/audit/test。
- pending restart 是合法回合结果，不是失败；通知包含改了什么、为什么需要重启、已验证/待验证内容、重启后如何继续。
- 第一阶段人工重启；SE1.7 之后加 supervisor/重启命令、会话/文档/待办恢复与自动续验。

## 4. 切片

以下全部尚未开工；任务页本身是设计稿。默认一次只推进一个切片；可并行切片必须先约定共享协议和文件边界，并在 §5 分别记账。

| 切片 | 优先级 | 状态 | 依赖 |
| :--- | :--- | :--- | :--- |
| SE1.1 绝对核心（TCB）与自修改边界 | P0 | 未开工 | — |
| SE1.2 可信验证、旧缓存治理与重启边界 | P0 | 未开工 | — |
| SE1.3 `lisp-inspect` 自我模型与能力发现 | P1 | 未开工 | SE1.1 的 TCB 范围 |
| SE1.4 扩展清单、能力注册与事务生命周期 | P1 | 未开工 | SE1.1；与 SE1.3 共享能力协议后可并行 |
| SE1.5 自扩展快环 MVP | P1 | 未开工 | SE1.3、SE1.4 |
| SE1.6 函数级核心补丁快环 | P2 | 未开工 | SE1.2、SE1.1 |
| SE1.7 结构变化、重启 supervisor 与会话恢复 | P2 | 未开工 | SE1.1、SE1.2 |
| SE1.8 自演进元循环与自主等级 | P3 | 未开工 | SE1.2、SE1.5、SE1.6；结构路径需 SE1.7 |

### SE1.1 绝对核心（TCB）与自修改边界（P0）

要做：

- 列出初始 TCB 清单（文件/包/命名空间/工具/测试/提示段），标出"自修改与自扩展永远不碰"和"仅稳定接口、实现可演进"两类。
- 在自开发写工具、编译/加载入口、扩展安装入口和 OS/部署层同时阻断 TCB 修改；先做到工具级拒绝和可审计记录，再完成外部进程/OS 保护。只做工具级拒绝不能算完成，因为同镜像 `lisp-eval` 可以绕过。
- TCB 更新路径独立：人工审核、受控构建、外部替换/重启；Eikonal 只能提 proposal。保留 `--no-dev` 安全模式和 TCB 回滚路径。
- 在 [no-gates.md](../no-gates.md) 和 [architecture.md](../architecture.md) 记清楚：安全审查只约束自动自修改/自演进，不变成普通人工开发的门禁。

出口：

- 尝试修改/重定义/加载 TCB 的自动化测试都必须在工具与部署层失败；
- 普通可演进核心和扩展包仍能正常热加载；自开发工具不会因为保护而失效；
- TCB 清单、更新流程、安全模式和回滚流程可用文档化；
- 在外部隔离完成前，自动自演进只开放已限定的低风险扩展路径；核心/结构变化必须人工批准。

### SE1.2 可信验证、旧缓存治理与重启边界（P0）

要做：

- 修干净验证环境：独立 FASL 缓存/目录、禁止同秒 mtime 旧 FASL 被当成新代码、每次冷验证带源码 revision/FASL/image identity；探针/审计输出同样身份。
- 把验证执行器与证据/finish 门禁纳入 TCB；新增可复用的独立 cold runner 和 verifier；保证写代码者不能悄悄改掉验收探针、证据格式或审批规则。普通开发仍可按 no-gates 把检查当证据，不扩成全局门禁。
- 实现 pending-restart 状态与回合收尾：当结构/不可热载或 `:restart-required` 出现时，保存/必要提交，最多一次有效的冷验证，然后把重启要求告知用户并停手；禁止在当前镜像继续重复 probe/audit/test。
- 对能力/扩展变化加入性能证据（如重绘/光标/内存基线）并保留父红/头绿与实际窗口证据的口径。

出口：

- 用旧 `%optimal-break-lines` 案例构造回归验证：不会再把旧 FASL 当新源码；
- 任意 probe/test 结果可追溯到源码/FASL/image identity；
- 一个需要重启的变更在回合中直接得到 pending-restart 通知，且不出现重复测试循环；
- 验收证据不能被自演进代理单方面修改或删除。

### SE1.3 `lisp-inspect` 自我模型与能力发现（P1）

要做：

- 增加/收口 `capabilities`、`extension-points`、`self`（或等效 op）；数据来自 live image 的包/能力注册表、API 稳定表、模式/hook/命令/node/属性/tool 注册表；`self` 只给紧凑摘要。
- 把 compact self snapshot 注入自开发模式的上下文（控制长度，细节靠 op 查）；规定在扩展设计、加载/卸载后、重启前使用 `lisp-inspect` 的时机。
- 统一 live 与 cold 验证的身份输出；支持在能力被加载/卸载/禁用后刷新能力目录。
- 在能力目录中标注权限（哪些命令/工具是 agent-callable，哪些只是人类命令）。

出口：

- `lisp-inspect` 返回的已加载能力与 `tool-surface`、包/模式/命令/node/hook 注册表一致；
- 加载一个新扩展后立即可发现，卸载/回滚后消失；
- 自开发 agent 在扩展设计前能看到"已有什么/能扩展什么"，不再仅靠源码猜测；
- 能力查询有边界、无敏感凭据泄露，上下文占用有上限。

### SE1.4 扩展清单、能力注册与事务生命周期（P1）

要做：

- 在现有 `eikonal.package` 清单上增加能力/权限/测试/agent 工具声明，保持与现有 `:systems`/`:requires`/`:provides` 兼容；新增能力类型按现有模式/命令/hook/node/属性协议注册。
- 开发扩展（可热重载的源码目录）与持久安装的区分：开发时写源码、测试、加载；通过验证后 promote/install、写自动加载和锁；重启后仍加载。
- 事务式加载/重载/卸载：保存旧定义和注册状态；失败整体回滚；卸载清理模式/hook/命令/工具/能力目录（注意 ASDF 代码仍留在镜像）；版本/依赖/API 兼容校验。
- 盘点并暴露可扩展点（先样式页属性/命令/hook/node 渲染等最常用面）；加载后 agent 能看见并使用新能力，不只是人类 M-x。
- 为生成扩展保留源码和测试，避免只存在 live image；权限/agent 工具初始需人工批准。

出口：

- 通过自开发接口完成一次扩展的创建/验证/加载/卸载/回滚；
- 卸载后注册表、命令表、hook、能力目录、工具面都不留残留；
- 重启后持久扩展仍能自动加载，开发扩展可按需重新加载；
- 过程中不改 TCB、不产生半加载状态。

### SE1.5 自扩展快环 MVP（P1）

要做：

- 交付“从聊天请求到新能力可用”的最短路径：设计前 `lisp-inspect` 查重和查扩展点 → 生成扩展包（manifest/测试/文档）→ live 测试 → 事务加载 → 同一窗口使用 → 持久化/提升。
- 选一个低风险真实样例：如注册新的页面样式属性/页面操作符/命令/hook；再选一个 agent 可调用命令作为受控样例（需权限声明和批准）。
- 记录生成扩展的来源、权限、版本和测试结果；禁止在能力目录里隐藏新工具。

出口：

- 无人工手改源码，Eikonal 在 live image 里完成一次小扩展并立即使用；
- `lisp-inspect` 能列出新能力，agent 的 `tool-surface`/命令面按权限可见；
- 重启后扩展仍存在，能禁用/卸载/回滚；
- 没有触碰结构核心或 TCB。

### SE1.6 函数级核心补丁快环（P2）

要做：

- 建立核心函数级改动的标准路径：定位/影响面（`lisp-inspect methods/slots/who-references`）→ 修改 → 独立干净冷验证 → 独立 verifier + 性能证据 → checkpoint → 热应用到 live image → 一次 live 验收 → 保留回滚点。
- 与 SE1.2 的身份/缓存/验收规则共用；不把结构变化伪装成函数级补丁；UI/startup/repaint 的 L3 证据仍走重启路径。
- 记录 load/mutation generation、源码 commit、回滚命令；必要时重启清理旧定义。

出口：

- 一个真实的非结构核心修复可在一次冷验证后热应用，重启不是必需；
- 热应用失败可恢复旧定义；source、image、evidence 三者可追溯；
- 不再为普通函数改动反复冷重启或在旧镜像里反复测试。

### SE1.7 结构变化、重启 supervisor 与会话恢复（P2）

要做：

- 结构变化的 worker：独立 worktree/干净构建/冷验证/独立验收/commit；主 live image 不加载结构代码。
- pending-restart 通知与回合收尾；重启 supervisor/命令：保存会话、文档/autosave、当前演进任务和待验证动作；重启后恢复并继续验收。
- 失败回滚、`--no-dev`/安全模式、以及不自动把 TCB 更新带入重启的约束。

出口：

- 真实结构改动走完“worker → 验证 → commit → 通知 → 重启 → 恢复 → 验收”；
- 会话、文档、任务和未完成验证不丢；失败可回滚；
- 回合内不重复测试旧镜像；重启后 agent 明确知道当前 image 是新 generation。

### SE1.8 自演进元循环与自主等级（P3）

要做：

- 信号采集：错误/inbox、崩溃、用户纠正、慢路径/性能探针、probe 失败、能力使用/未使用、扩展错误；形成持久、结构化、可追溯的演进账本，与普通 bug ledger 区分。
- 提案格式：问题、复现、影响面、预期、验收/性能测试、权限变化、风险、回滚；必须由独立 verifier 验证，写代码的 agent 不能是唯一裁判。
- 分级自主：先用户发起、自动实现低风险扩展，核心函数/结构/新权限按 SE1.1/1.2 的审查层级；后续才允许低风险扩展更新自动应用、周期自审、自动提案。
- 能力退役/清理与指标：能力使用、time-to-capability、回滚率、性能回归、自开发验证失败原因；定期复盘并回填本页。

出口：

- 至少一条真实信号完成“提案 → 实现 → 验证 → 批准/应用 → 账本/回滚”；
- 低风险扩展可在测试/权限校验通过后自动处理，核心/结构/TCB 仍需相应等级批准；
- 能力目录/自模型/账本跨重启保留，后续 image 能继续上一轮演进；
- 错误、性能回归和失败提案可被发现、回滚和淘汰，而不是越叠越多。

### 4.9 依赖、风险与已定事项

依赖：

- SE1.1/SE1.2 是地基；没有可信边界与干净验证，自扩展做得越快风险越大。
- SE1.3 与 SE1.4 共享能力 manifest/注册协议后才能并行实现；否则串行，避免两个数据模型漂移。
- SE1.5 依赖能力目录和事务加载；SE1.6 依赖干净冷验证；SE1.7 依赖 TCB/重启边界；SE1.8 最后接入前两者的产出。

风险：

- **同镜像绕过**：仅靠路径/工具/prompt 不能保证 TCB 不可碰；无外部隔离时，必须把自动自演进限制在低风险扩展，并明确这是过渡状态。
- **测试自证**：同一个 agent 既改实现又改验收会漂移；需要 TCB 所有的可信测试/证据流程、独立 verifier、人工审核以及不可被自动改动的性能基线。不能靠"绿色探针"替代真实窗口验收。
- **扩展毒化/权限扩张**：agent 生成扩展可能引入新工具、外部访问或性能回归；manifest/权限审批、事务回滚、禁用/卸载、能力退役是必需项。
- **上下文/tool 面膨胀**：能力目录和自模型不能变成巨大的 prompt；保持 compact summary + 按需 `lisp-inspect` 查询。
- **活镜像漂移**：热加载、旧定义、旧缓存会让 live state 与 source 分叉；必须记录 generation，必要时重启清理。
- **与 no-gates 冲突**：自演进的安全审查不能顺手变成普通人工开发的通用门禁；如需改变项目口径，先按 no-gates 的重新评估条款讨论。

已定：

- live image 仍是主要开发和快速应用环境；不是所有东西都去外部/冷构建。
- 绝对核心冻结的是治理/验证/加载/重启/审计边界，不冻结整个功能核心。
- 复用现有 package/扩展协议/`lisp-inspect`/probe 系统，不造第二套插件或测试体系。
- 自扩展的默认结果是可持久化的包/文件，不是只留在 live image 的定义。
- 结构变化/TCB 更新不自动应用；pending restart 必须告诉用户并停止重复测试；TCB 变更只走人工受控发布。
- 新 agent 工具/权限初始要人工批准；低风险自动应用留到有方案、量化和回滚记录之后。
- 自动自修改的审查只针对自动变更；普通人工开发仍按 no-gates。

待定：

- TCB 的最终进程/OS 形态（独立 SBCL 小镜像、外部 supervisor，或其他受保护进程），以及 `run.sh` 如何启动/监督它。
- 开发扩展的目录与 promote/install 流程；是否进入仓内 version control。
- 权限模型的粒度（包/能力/工具/文件/网络）以及自动批准门槛。
- 演进账本和性能时序的存储位置、期限、隐私范围；是否复用现有 `~/.eikonal.d/` 状态。
- 能力目录对 prompt 的注入形式与 token 上限；哪些能力只在工具查询里列出。
- 低风险扩展自动更新的信任门槛与撤销机制。

## 5. 结果

尚未开工；本页目前是设计稿。执行时按切片写回：改了哪些文件、执行过的命令、探针/截图/数字、失败与遗留；不把中间数字散落到本索引或别处。

# 当前状态

> 状态：current；最后核对：2026-12-08（IS1.0–1.6 完成，真实窗口工具回合
> 43/0；NL1.0–1.7 完成；D 接受、V 完成；验证口径不变）。
> 2026-12-03：验证口径定为**不设门禁**（[no-gates.md](no-gates.md)）：本地检查
> 是按需探针，不阻断提交/发布，也不当验收证据。
> 同日：**收敛路线图** [roadmap.md](roadmap.md) 登记（A–I 九条线、唯一验收场景、
> 波次与依赖；任务清单拆到 [tasks/](tasks/README.md)）；范围冻结已于 2026-12-06
> 解除，新功能/包/系统按 tasks 队列开窗。
> 2026-12-01：条件/系统图收口——`eikonal.core` → `eikonal.conditions`（系统图
> 最底层），`with-noted-errors` 从 `typesetting.clim` 下沉，`redisplay-frame-pane`
> 成为 L2 错误边界；`make error-policy` 棘轮（模型层 0、GUI 750 基线；2026-12-07 已删）与
> `make systems` + [systems.md](systems.md)（系统图由生成器写）落地。
> 同日归档 LD1 调试/打磨（`debug-report`、scenario DSL、自省/strict/live restart、
> metrics）；2026-11-30：LR2–LR18 / BF1 / CR1 / GF1 收口 + GT1 拆批处理门禁。
> `make test` = 核心数据完整性断言 + 纯层套件；`make smoke` 跑离屏窗口。测试条数以
> 命令输出为准，不在本文抄写。最后核对是**文档**的日期，不等于 `make test` 的
> 运行日期。
> **本文是状态的唯一事实源**：能力矩阵、已知缺口、当前验证结果只在这里维护；
> 逐日验证记录在 [history/2026-11-verification-log.md](history/2026-12-history-frozen.tar.gz)，
> 2026-11-27 及以前的收口细节见 [CHANGELOG.md](../CHANGELOG.md)、
> [releases/README.md](releases/README.md) 与 [archive/README.md](archive/README.md)。
> 代码基线：最近发布 tag `v1.0.0`（核心 `1.0.0`；六个同级包同版；`eikonal.project`
> 保留 `0.1.0`）。运行时 API/分层的数字以 [api-stability.md](api-stability.md) 与
> `dev/checks/check-api-surface.lisp` 为准，本文不抄。
> 当前 HEAD 已发布 1.0.0；发布说明见 [releases/1.0.0.md](releases/1.0.0.md)。
> 缺口以本文 §3 为准；0.2.0 计划、T8 与迁移期文档已归档。

> **计数原则（G7/E1）**：**版本、包清单、系统/文件/文档数、API 数字统一读
> [manifest.sexp](manifest.sexp)**（`make manifest` 生成；不核对）；系统图细节见 [systems.md](systems.md) 与
> [project-index.sexp](project-index.sexp)（`make systems` / `make index` 生成）；
> API 分层解释见 [api-stability.md](api-stability.md)。测试条数以 `make test`
> 输出为准。本文只写能力与缺口，不把生成物里的数字再手抄一遍。

## 0. 一句话（1.0.0）

**1.0.0 已发布**（2026-12-07）：PF1 页面格式（preamble + definitions + pagedata）、
KN1 手势描述器、CM1 光标移动单位、V0/V1 视觉证据、V2a/V2c 错误策略与 V3 三仓 pin
一起收口；核心与六个同级包统一 1.0.0，运行时 API 32。发布说明见
[releases/1.0.0.md](releases/1.0.0.md)，变更摘要见 [CHANGELOG.md](../CHANGELOG.md)。

- 版本：核心（含内置主题、`eikonal.typesetting`、`eikonal.utilities.print-items`）
  `1.0.0`；六个同级包清单 `1.0.0`（link、smex 已并入 core，image 自 MG1 起并入
  eikonal.eikon）；运行时 API 32（导出 80 / stable 67 / experimental 5 / internal 8）；
  GUI/命令面在 `eikonal.editor.api`。
- 验证：2026-11-30 GT1 起不再有批处理门禁；`make test` / `make smoke` 的条数与时
  耗以当时输出为准（本文不再抄写）。旧 151 项审计与「8 条核心审计」
  只作为 2026-11 的历史记录，命令已删除。
- MI1（2026-11-23）：部分结构/自动配对/标识符/M-f/M-s、Delete 方向、Shift 扩选与 Esc；
  500 节点击键 p95 约 3–6ms（门槛 16ms）。当时新增的 `formula-partial-input` /
  `formula-caret-selection` / `formula-typing-perf` 已随 2026-11-23 门禁收缩退役；
  公式行为仍由 `eikonal.math` 包侧测试与 `document-model`/`document-paths` 覆盖。
- CP1/CP2（2026-11-23）：新增 `eikonal.presentation` 节点 → presentation 脊柱
  （handle/kind/可见盒 record，CLIM-free）与 accept（点击/键盘路径/Esc/候选高亮）；
  structured text 细分 list-item/code-block/quote/link，落地标题升降、列表缩进、块移动、
  代码语言、表格行列/排序、link-open，并修 Markdown 属性编辑/围栏代码的写回。
  `check-presentation` 48 项、`check-structured-presentation` 31 项（均手动）；
  Markdown 测试 50 项；quick/full 均 `CHECK-ALL-OK`。G6 起 `.md` 有
  source/document 两种模式（非规范默认 source，canonical 直接 document），
  document 写回走 canonical。CP2b 已补 heading/list-item
  折叠（view-state + layout 跳过 + 光标自动展开 + `C-c TAB`），`check-block-fold` 12 项。
  CP3 P0/P1 也已落地：公式 source box 投影成 `math-formula`/`formula-subexpression`
  presentation，子式/算子点击与键盘 accept、`formula-describe`/`formula-copy`、
  wrap/replace（含 undo）可用；`check-formula-presentation` 25 项。归档见
  [archive/2026-11-CP1-clim-presentation.md](archive/2026-11-archive-batch5.tar.gz)、
  [archive/2026-11-CP2-structured-text.md](archive/2026-11-archive-batch5.tar.gz)、
  [archive/2026-11-CP2b-block-fold.md](archive/2026-11-archive-batch5.tar.gz)。
- UD2（2026-11-22）：`check-document-shape`（32 项）仍在核心探针；旧
  `check-eikon-roundtrip` 已退役（包侧 codec 测试保留）；`code/gui` 里 `tree-document`
  的命中 69 → 35（剩下是开窗/存盘/投影边界）；`write-document-to-stream` 的页面投影
  与 eikon 的 codec 现在同一个实现。
- 启动：warm 源码 **7.5s**（selected 档；显式 `EIKONAL_PACKAGE_AUTO_LOAD=all` 会额外加载本目录全部运行时包，启动更久）、
  `--core` **3.5s**；`--core` 过预检（core 恢复 + `image-status`
  - clim mtime），过期/损坏回退源码（见 [ST1](archive/2026-11-archive-batch3.tar.gz)）。
- 包测试与边界：2026-11-14 时 `check-package-repos.sh` 全过；2026-11-23 起跨仓
  `check-package-api-boundary` 退役，`make packages` 不再检查 `::`（测试里仍有 7 处
  `eikonal.*.base::` 作为已知债）。
- CL1 细节见 [CL1 原文（batch2 包内）](archive/2026-11-archive-batch2.tar.gz)；
  0.2.0/拆包等历史见 [CHANGELOG.md](../CHANGELOG.md) 与 [archive/README.md](archive/README.md)。

### 0.1 工作台视角（摘要）

按 [architecture.md §1.0](architecture.md) 的个人工作室定位，当前能力按层看是这样；
**只是摘要，能力事实仍以 §2 为准**。表中没有「生态/第三方」一档：出现第二个用户之前
不做这些，也不作为验收口径。

| 层 | 已有 | 缺口（个人工作流；[2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz) 已降级为排序参考） |
| :--- | :--- | :--- |
| 命令层 | 用户/内部命令可见性迁移完成；命令元数据（`:safety` / `:undo-group` / `:approval` / `:agent-callable`）与 `call-command` 公共入口随 0.3.1 收口；M-x 与帮助只列用户命令 | 无（0.3.1 已收口）；白名单扩容按需 |
| 自省 | `C-h` 全套 + `help-data`；agent 侧平台工具与 help 同源（五档 2/3/13/21/7：新增 `runtime-dev-lite`；后端默认 `editor-act`，`run.sh` 2026-11-21 起开自开发回路，2026-12-05 起默认 `runtime-dev` 21 个、`--lite` 回 7 个）；失败结果带结构化 backtrace/restarts，`inspect` 覆盖 buffer/decoration/message，`:restart` 可调用（A2），API 15 | 写闸代码默认关、`run.sh` 2026-11-21 起默认开（自开发回路，`--no-dev` 关）；live 写逐次审批，可授会话级 grant（LV1，关会话/撤销即失效）；`lisp-eval`（eval/batch）自 2026-11-24、`lisp-load`（load-* 与 compile-file）自 2026-11-26 起免审批，`lisp-compile` 仍需审批（`lisp-source-replace-form` 等 session key 见下）；AS1 起 `lisp-eval` 按对话隔离 eval session（`lisp-inspect {op:"session"/"transcript"}` 只读、`lisp-source {op:"session-reset"}` 清 package/history）；SF1 起 `lisp-inspect {op:"source-outline"/"source-form"}` 只读、`lisp-source {op:"replace-form"}` 按 revision 整块替换（dry-run、一个事务一个 undo 组）；SP1 起 package/transcript 按会话落盘（0600），重启懒读回，`lisp-source {op:"session-replay"}` 显式重放成功条目（默认最近 20，dry-run 可选，过写闸，不自动重放定义）；IM2 起 `lisp-inspect {op:"checkpoint"}` 给当前代数、最近 64 次装载与冷启动重建配方（`:truncated` 标记），`eval` 的 `:replay-session` 在 workspace child 里先重放对话成功条目；默认 `editor-act` 的 `editor-act {op:"edit"}` 直接改当前页面（缓冲区或 tree document 的单行 run）；宿主运行时写随 `run.sh` 默认开；命令可调用性读命令元数据（41 个用户命令声明 `:agent-callable`：39 个 `:yes` + 2 个 `:conditional`，2026-12-04 扫描；旧 14 条契约断言已退役），无核心白名单 |
| 会话 | 每目录/文件一条 AI 会话；同工作区多条对话用 `C-x l` 切换（落盘按工作区分层）；eval session 的 package/transcript 跨进程快照（SP1）；child 可重放会话（IM2）；harness 为可选同进程后端 | 权限与审批收口；评测：tool-level suite 21 项（AE1，`make agent-eval`，不进 `make test`），model-level 未做（无凭据/预算） |
| 包与扩展 | 清单/版本/依赖/安装、`eikonal.api` 分层、六个包 | LSP；个人包文档与索引 |
| 应用 | typeset、chat、dired、eikon（含图片子系统）、hyperlink（link 已入 core） | 0.2.0 已收口；后续按 §3 缺口 |

2026-11-20：窗口标题固定回 `Eikonal`（不再带 git hash）；默认包加载改为
`EIKONAL_PACKAGE_AUTO_LOAD=all`（本目录全部运行时包；2026-12-04 起默认改回 `:selected`）；tree 页面并入
「当前页面」（聊天正文、M-x `save-buffer` / `write-file`、`C-x C-q`、平台 page-root/
条件），`SESSION-EDIT :INSERT-NODES` 补上只读门，代码块行首回车光标与带注解粘贴的
注解位置/撤销收口；单审计全绿，未跑全量门禁，详见 [CHANGELOG.md](../CHANGELOG.md)。
块内编辑已保留注解/对象并重映射 offset（`check-block-run-attrs` 9 项）；剩余的是
`editor-buffers` 等 buffer-only 入口。

## 1. 验证（按需探针，不是门禁）

**本仓不设门禁（2026-12-03，见 [no-gates.md](no-gates.md)）。** 下面的数字是
探针结果，不是交付证据；绿不说明功能对，红不阻塞提交。验收靠作者在活窗口里的
真实使用，以及坏了以后能不能看见、能不能退回。

2026-11-30（LD1）：调试/打磨工具已落地——`debug-report`（condition/restarts/
backtrace/input-trace/document/evals 合并，≤8KB）、`lisp-debug-report`、
`lisp-methods` / `lisp-who-references|binds|sets` / `lisp-slots` / `lisp-state`、
`dev/repro/scenario.lisp` + runner（5 个日期场景）、`run.sh --strict`（默认关）、
命令边界 `:retry/:continue/:skip/:abort`、`make metrics|metrics-compare|polish|
profile|cover|snap-diff`。协议见 [debugging.md](debugging.md)。

2026-12-06（U0/U1/U2）：**image 自证**——`IMAGE-IDENTITY` 是 eval/load/source/
run-test/child 结果共用的出处（boot mode、image id、root、profile、load/mutation
generation、drift、suspect、core 状态）；`lisp-compile` 与定义类 eval 现在 bump
mutation，不再假装 generation 0；timeout/cancel/半装置 sticky suspect。
`revert-last-turn` 恢复源码后明确返回 `:reload-required` / `:reloaded` /
`:restart-required`（`:reload t` 先预检再重装，结构改动整体拒绝），不再只说
"回滚了 N 个文件"。`lisp-checkpoint` 标成 `:kind :load-recipe`。验证：
`check-image-drift` 45/0、`check-image-revert` 18/0、`check-image-repro` 15/0、
`check-source-checkpoint` 6/0、`check-source-checkpoint-buffer` 7/0、
`check-package-checkpoint` 2/0；真窗口人工试用未跑。
U4 同日落地：动作空间在 pre-execute 按真实工具名校验 + visible⊆allowed 子集断言，
`EIKONAL_AGENT_TRUST=guarded` 把 `lisp-eval` 路由到 child、live load 每次审批；
`check-action-space-closed` 38/0。
U3 同日落地：live image 一把递归写锁（session → image → bookkeeping），frame 最多
等 1s、worker 5s，超时可重试 `IMAGE_BUSY`；`check-image-write-lock` 15/0，
8 线程 × 20 次 defun 无交错（p50/p95 5ms）。U5 同日落地：`image-status` 拆
`:core-stale-p` / `:image-drift` / `:files-stale`，core 缺失不再报 fresh，
`lisp-stale` 用内容哈希并记录 system 组件；`check-image-stale` 18/0。
2026-12-08（IS1.0）：**image 写事务**——load-file / load-system / compile /
compile-load / eval / run-test / revert 都落一条 change（结果带 `:change`），
`platform-note-image-*` 只允许事务层写；单一 `code-generation` 与
`verified-generation`（run-test 绿后 verified=当前代，再 load/定义即 unverified），
`image-status` 报 `:code-generation` / `:verified-generation` / `:unverified-p` /
`:last-change`。结构改动仍整体拒绝且不记代数。验证：`check-image-transaction`
46/0（含 run-test 382/0）、`make test` 382/0；GP1 包拆分后红掉的
`check-image-{drift,stale,write-lock}` 修旧包名后 45/0、17/0、15/0，
`check-image-revert` 18/0。同日 IS1.1：单 reader（`read-source-unit` /
`validate-source-unit` / `eval-source-unit`）只读一次、按 form 记 `in-package`；
`doc:` 局部昵称文件可 load（真实事故文件 15 forms、generation 1），
`check-image-transaction` 43/0、`check-image-semantics` 14/0、`make test` 382/0。
同日 IS1.2/IS1.3：`scan-eval-effect` 把 `lisp-eval` 里的字面 `(load ...)` /
`(compile-file ...)` / `(load-system ...)` 记成真实 load（非字面 target 置
suspect，quote/定义体不误记），`run-test` 成功才 verified、失败不验证；
`check-image-transaction` 61/0、`make test` 382/0。同日 IS1.4：source checkpoint
记 form/package/before/after/代数，revert 用 meta 区分「只有 eval 定义」的回合
（`:restart-required`），成功与 `:reload-required` 清 verified；重装走 single
reader，结构改动整体拒绝；`check-image-transaction` 73/0、
`check-image-revert` 18/0、`make test` 382/0。同日 IS1.5：唯一根谓词
`image-source-root-p`（root ∪ workspace ∪ `EIKONAL_DEV_ROOTS`）接进
load-file/load-form/compile/compile-load，工具描述与 persona 同步为
`replace-form load:true → run-test → image-status → revert` 的自开发配方；
`check-image-transaction` 80/0、`make test` 382/0。同日 IS1.6：headless 自开发
探针（load → checkpoint → load form → run-test → revert）43/0；bootstrap 忽略
`.tmp-*` 副本、GP1 遗留的 frame-editor-edit/read 等 base 符号补包名。真实窗口
回合的 frame edit 交接超时已修（eikonal.clim `333bd24`：wakeup 事件 +
stream-input-wait drain frame 命令队列）；`check-image-self-dev-round` 离屏真实
frame **43/0**（run-test 383/0、image-status verified、revert :reloaded、
defclass :restart-required），eikonal.clim 自测 2193/0。
U6 同日落地：`lisp-session-replay` 按 entry package 重放，包消失跳过，返回
`:ok`/`:partial` + `:diverged`/`:truncated`；`check-replay-package` 16/0。
S0 同日落地：`dev/traces/run.lisp` + 三条可重放轨迹（块内光标、dired、chats），
15/0；不新增 make 目标，`check-cursor-motion` 23/0。S1 同日落地：
`dev/error-sites.sexp` 静态分类（943 站点，677 noted-error），轨迹收尾打印
未归类 noted error，4 处 `swallow-ok`；`check-error-classification` 10/0。
S2 同日落地：motion 两内核 + typeset 段流拆分（主函数 240→171 / 234→76 行），
`make test` 与 16 场景 0 像素差。S3 同日落地：AGENTS 手抄测试数字删除、
重复 `#:mode-lighter` 修掉、协议/模型文档声明单一规范源；`make docs`（当时）通过。
S4 同日落地：storage spike（COW/gap/piece）结论不换存储，瓶颈仍是盒克隆/GC；
未加 hot-path 声明。S5 同日落地：`check-compatibility.py` 一条命令并排打印
三份 checkout 的 head/describe/dirty、ASDF 版本、quicklisp dist 与基线差；
只报告不判定。S 线 S0–S5 全部落地。T1 同日落地（部分）：design token +
聊天/状态栏/文档比例替换，smoke 5/5、16 场景出图；四文件字面量指标未达，
T1 随后收口（四文件 13→0）。T2/T5/T3a 同日落地：文档 1.50/1.30/1.15 与聊天
1.15/1.08 两级 ramp；`dev/visual-belt.sh` 30.5s、5 次 0/16 差异；HiDPI
审计写入 `documentation/hidpi.md`；T3b 第一切片随后由作者批准落地，原生
1.5x/2x 渲染 deferred。T2 补：`EIKONAL_FONT_PROFILE=fix|prose` 字体角色入口（默认 fix；prose 正文/
聊天比例字体、代码/UI 不变）；聊天代码卡按 comment/string/keyword 三色
（`check-code-colors` 4/0；`check-heading-ramp` 8/0（文档 1.50/1.30/1.15，聊天
1.15/1.08）），T5 基线随之更新。T3b 第一切片（原生 1.5x/2x 渲染 deferred，作者接受未验证）；作者批准后，`eikonal.clim` 加 `EIKONAL_HIDPI=1` opt-in
`:allow-highdpi` 与 framebuffer scale 探针；默认 1x 不变，原生渲染仍待做。
T4 收口（六个真实站点 + 单条/整表复制）：
`code/base/user-error.lisp` + 六个已知面接入；inbox 合并 user errors、显示
S1 分类，状态栏“错误 N”可点击，`copy-error-inbox` 复制整张表；
`check-user-errors` 34/0；`M-x user-error-drill` 可把六个 face 的 seed
填进 inbox；`check-user-error-sites` 覆盖 theme/chat/image/eval/autosave/package
六个真实失败路径（9/0）；`copy-user-error` 单条复制（`check-user-errors`
39/0），1800 次错误模拟 inbox 50 条、0–1ms。T 线按作者 2026-12-07 接受标记
completed（T3b 原生渲染 deferred）。2026-12-07 三方评审复核：T5 的
`visual-belt` 用 `--max-ratio 1.0`，diff 恒过；文档场景用 chat 段落样式、暗色场景
无主题底色，16 张 0 差异不作为视觉证据；V0 修复见
[V](archive/2026-12-archive-batch4.tar.gz)。autosave/package 后来也改成真实失败路径（见上），六个 face 全部真实；
真窗口点击由作者按代码+探针证据接受，未实际点击。T0 同日落地：`repro-shot`
修好，16 个场景出 PNG（T0 的 10 个固定场景 + 原 6），`make visuals` /
`visuals-diff` / `visuals-baseline`；连续两次渲染 0 像素差。U7 同日落地：
`dev/core-status.sh` 在 shell 侧按内容哈希判 core，headless 启动
1.63s（`--source` 6.57s），不再恢复一次 core 预检；GUI core 20s spike 正常开窗但
未接进 run.sh。U8 同日收口：DEFGENERIC/DEFCONSTANT/DECLAIM 的结构改动
`:restart-required`（带 reason），`lisp-load`/compile-file 放宽到工作区，死代码
删除；`check-image-semantics` 14/0。U 线 U0–U8 全部落地。详见
[U](archive/2026-12-archive-batch3.tar.gz) §8。

2026-12-01（AS1）：镜像内 agent 的 **eval session + 只读 transcript**——`lisp-eval` /
`eval-batch` 按对话（`chat:<chat-session-id>`）持久 package，`(in-package ...)`
保留到同对话的下一次调用；`lisp-session` / `lisp-transcript` 读会话，
`lisp-session-reset` 清 package/history（transcript 保留 reset 标记；**不是**
image 回滚）。手动探针 `dev/probes/check-agent-session.lisp` 16/16；
`make test` 380 条核心检查 + 28/197 纯层全绿，`make smoke` 5/5。详见
[archive/2026-12-AS1-agent-session.md](archive/2026-12-archive-batch.tar.gz)。


2026-11-30（GT1）起没有批处理门禁：**4 条核心数据完整性检查 + 两个纯层套件**，全在
一个 SBCL 进程里跑。探针判据是「数据会不会坏 / 契约会不会断」，不再用检查条数、文档计数
或门禁报告当交付证据。

```sh
make test                               # 4 条核心检查 + document/typesetting 纯层（约 6s；条数以输出为准）
make test-fast                          # 只跑纯层（秒级）
make smoke                              # 可选：offscreen 开/编辑/撤销/存盘
make index                              # 可选：重写 documentation/project-index.sexp
make project-test                       # 可选：eikonal.project 的 83 项纯层断言
```

2026-12-07 起，`make docs` / `make style` / `make error-policy` / `make manifest-check`
/ `make release-check` 随文本扫描器一并删除（见 [no-gates.md](no-gates.md) §7）。

2026-12-01（PJ1）：`eikonal.project` 项目索引查询面落地。`make project-test` 83/83；
`make test` 377 + 28/197；`make smoke` 5/5；快照 `documentation/project-index.sexp`
96,511 字节；33 个自有系统、412 个组件文件；冷启动索引 ~0.8s、热查询 p95 ≤1ms；
`project-check` 报 0 未声明 import。见
[help-system.md §11](help-system.md) 与
[archive/2026-12-PJ1-project-index.md](archive/2026-12-archive-batch.tar.gz)。

- 4 条检查：document model / transaction / paths / api-surface，名单与判据见
  [dev/checks/README.md](../dev/checks/README.md)。
- 记账类（style / 链接 / 退役词 / trailer / 发布事实）都只是可选手动检查，不阻断。
- 断言不替代真窗口：改 UI/输入/版面之后跑 `make smoke`，或按
  [AGENTS.md](../AGENTS.md)「开发环路」在活镜像里试。
- **2026-11-30：LR2–LR18 / BF1 / CR1 / GF1 收口**。两套纯层测试当时全绿（条数见
  git 历史）；200k 行连续键入 21.1→3.9 ms/次（历史测量）；
  `frame-layout` 在 offscreen frame 的四种可见性状态下与
  `window-column-widths` 逐项一致。当天最后一次批处理门禁是 19:07 的 quick
  `CHECK-ALL-OK`（历史）；GT1 之后改跑 `make test`。
- 旧 151 项门禁在 2026-11-22 收口时为 146/146；2026-11-23 的 151/151 是收缩前最后一
  次全量，数字与命令都只作为历史记录。逐日验证见
  [history/2026-11-verification-log.md](history/2026-12-history-frozen.tar.gz) 与
  [CHANGELOG.md](../CHANGELOG.md)。

逐日验证记录（2026-11-02～2026-11-10，含每次审计数、耗时与已知红）已归档：
[history/2026-11-verification-log.md](history/2026-12-history-frozen.tar.gz)；
2026-11-01 及以前见
[history/2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz)。

跨仓集成不再进探针：需要时手动跑
[dev/probes/check-package-repos.sh](../dev/probes/check-package-repos.sh) 与
[dev/probes/check-structure.lisp](../dev/probes/check-structure.lisp)。它们失败时应先看
harness / 同级包，而不是先怀疑编辑器。

## 2. 能力矩阵

> **审计名说明（2026-11-30）**：下表点名的 `check-*` 多数已删除，只剩 4 条核心检查
> （见 [dev/checks/README.md](../dev/checks/README.md)）。这些名字只作为当时验证过的
> 证据保留；当前验证以 `make test` / `make smoke` 为准。

| 能力 | 状态 | 说明 |
| :--- | :--- | :--- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| 光标移动一致性 | ✅ | 块内 C-a/C-e/C-k/复制按 path 位置；`DOCUMENT-SURFACE-MOVE`（`:character` / `:display-line` / `:line-edge` / `:word` / `:paragraph` / `:table-cell`）与唯一写入口 `DOCUMENT-SURFACE-APPLY-CARET`；dired `:entry`、chats `:heading`；`dev/probes/check-cursor-motion.lisp` 23 项、`check-cursor-writes.py` 导航直写 0。窗口按键验收仍归人工 |
| 源码文档空行 | ✅ | 空行占一行、光标可落在空行；聊天摊平投影仍按消息间距（节点带 `:MESSAGE`），不因排版改动多出空行；空行/行首尾由 `eikonal.typesetting/tests` 与 `check-cursor-motion` 覆盖（旧 `check-typeset-surface` 已退役） |
| GUI 显示几何 | ✅ | chat 转录 surface 跟随 chat 列宽/窗口缩放；编辑区开合与 `C-x C-f` 不再把内容装进看不见的窗格；tree 文档 info 条显示路径/模式；宽表按可用宽压缩折行，表头有底色/粗体；`check-chat-surface` 149 项 |
| 字号 | ✅ | `C-+` / `C--` / `C-0` 作用于当前窗口并同步新 surface；初始值可用 `EIKONAL_FONT_SIZE=8..200` 或 config 的 `set-initial-font-size`；`M-x save-font-size` 原子写回 config（保留权限）；`check-font-size` 9 项 |
| 字体作用域 | ✅ | font profile 统一分区/模式/文段三层：`define-font-profile`、`set-window-font-profile`、buffer-local `:font-profile`、视图 span 样式、每 profile 回退链；`make font-scopes` 12 项。A4 导出接受 `:base-text-style`；chrome 仍按全局字号 |
| 错误可见性 | ✅ | `WITH-NOTED-ERRORS` 计数/位置/最近 condition；`EIKONAL_NOTED_ERRORS=all/quiet/backtrace`；`M-x show-noted-errors` 列前三个位置与最近 message/class/context，`reset-noted-errors` 清空；`check-noted-errors` 18 项 |
| 行内对象绘制 / 焦点 | ✅ | presentation 先记录、对象后绘制，背景描边不再擦掉 baseline/descender；对象前后光标用细线；输入框/对话区的 M-方向键优先窗口焦点导航（文档页面保留块移动）；对话区光标离开文末即停跟底，方向键落点单调不回跳；`check-formula-presentation` 25、`check-chat-focus-keys` 13 |
| Markdown 块排版 | ✅ | 列表 marker（`• `/`1. `/`☑ `/`☐ `，嵌套按 `:INDENT` 列数换算像素）、`---` 水平线、引用/代码块横向缩进、代码卡 18px 抬头让位；`check-typesetting-blocks` 44 项 |
| major / minor / global minor 模式 | ✅ | 命令表 / 变量 / 钩子 / 自动选模式 |
| 命令层 | ✅ | 用户命令 / 内部命令可见性已接入；find-file、undo/redo、C-h 一族、包/主题、isearch/query-replace、文件/窗口开关、kill-ring/document 入口、聊天用户动作、save-buffer/M-x/注释/补全入口已迁移，核心 legacy 已清零，DEFINE-COMMAND 默认 internal；Markdown/image/rich-text/math 包均已迁移 |
| 撤销 / 重做 | ✅ | 按命令分组，装饰进历史 |
| 词边界（WB1 MVP + Stage 3） | ✅ | `next-word-boundary`：中文按字、中文标点是边界，英文/代码不回归，组合字符/emoji 不拆簇；C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 共用同一边界。Stage 3：`:code`（整标识符）、`:path`（按段）、`:cell`（散文）provider，Markdown 围栏内自动切 `:code`（`mode-word-boundary-kind`）；`check-word-motion` 101 项（Stage 3 时 94）。**Stage 4 核心机制已做**：`mode-word-boundary-provider` |
  （mode 注册分词器；失败/NIL/越界回落默认；代码/路径 kind 不经分词器）；分词器本身
  留在独立包。**可选 `:subword` 已做**：`mode-word-boundary-subword-p`（默认 NIL），
  `:CODE` 里按 camelCase 拆（`fooBar`、`HTTPServer` 缩写边界），命令与 C-左/右 共用；
  `check-word-motion` 101 项 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区，surface `C-y` 也走节点/注解（不再只粘纯文本）；`C-c C-y` 查看来源；系统剪贴板仍只走纯文本（`C-M-y` 可粘到 tree/buffer 的当前编辑面，只读面拒绝；`C-y` 优先用「环里没有」的外部剪贴板文本）；`check-kill-ring` 87 项 |
| 文件读写 / `.eikon` | ✅ | 纯文本 + 可运行页面；后缀 → 格式由注册表分派，核心不硬编码；tree 页面 48MiB 打开守卫（超限转只读预览，`EIKONAL_OPEN_SIZE_LIMIT_MB`；40MiB 中文多段可编辑，单段 CJK >1Mi 字符转只读；[eikon-mode.md §7](eikon-mode.md)） |
| 自动保存 / 崩溃恢复 | ✅ | 30 秒快照到 `~/.cache/eikonal/autosave/`（快照上限 24M 字符，5MB/20MB 页面可拍；快照仍是整串序列化）（`EIKONAL_AUTOSAVE_DIR` 可换，`EIKONAL_AUTOSAVE=0` 关）；`:text` 缓冲区与 `.md`/`.eikon` 树文档都拍（树文档走 mode codec；主 surface 与独立 document-editor frame 都扫；恢复为 sidecar 后正常打开）；关 modified 缓冲区前有 Save/Discard/Cancel 确认；`M-x recover-autosave`；见 [autosave.md](autosave.md) |
| 字面量增量搜索 | ✅ | `C-s` / `C-r`，缓冲区与聊天历史 |
| 搜索大小写（smart-case） | ✅ | `C-s`/`C-r`/`M-r`/`M-q` 共用：query 全小写不分大小写，含大写才区分；`check-isearch` 29 项 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`）；同一套 smart-case |
| 补全 | ✅ | provider / 浮层 / 异步源；LSP 客户端未接 |
| 帮助 `C-h` | ✅ | 帮助缓冲区、链接、apropos、lossage；M-. 跳定义、M-? 列引用（xref v1；旧 `check-xref` 已退役，按手工验收） |
| 多窗口 / 分区 | ✅ | 分/合窗格、窗口位置 |
| 键盘宏 | ✅ | `C-x (` / `C-x )` / `C-x C-k`；命令复用 esclados |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘、minimal/standard 两档、动作空间五档（`EIKONAL_CHAT_MODE`，后端默认 `editor-act`、`run.sh` 默认 `runtime-dev`，`--lite` 回 `runtime-dev-lite`，部署级）；身份 persona（`M-x chat-persona`，显式会话档 \> 按页面推 \> 部署默认，闭集）；顶栏显示目标 / 计划模式 / 待办短标签，操作走 `M-x goal` 等命令与 `C-c a` 前缀键（`check-chat-goal`）；折叠直接用 `eikonal.fold`，跑着时的鲸鱼直接用 `eikonal.image` 播 `running-whale.png`（没有 eikonal.image 时退回向量帧）；外观走可加载的 `eikonal-chat-dsh` 主题（不加载则纯文本）；输入框/对话区的 M-方向键优先窗口焦点，聊天跟底按“光标是否仍在文末”判断 |
| 折叠机制 | ✅ | 核心系统 `eikonal.fold`（`code/fold/`）：`fold-state` 展开状态 + `fold-group-adjacent` 相邻分组；聊天策略/界面适配分层；`check-fold` 31 项 |
| 聊天节点坐标 | ✅ | document 模式折叠/选择/光标统一 `(消息下标 . 偏移)`；折叠行偏移 -1 |
| 图片缓存/格式 | 🟡 | P0–P5 完成：懒加载 bitmaps、显式 `:format`、文件头 sniff、失败原因、文件/像素上限、缓存字节预算、16 位/浮点归一化、`width`/`max-width` 与 `insert-image`、`image-open` 只读查看器、alt 可撤销；SVG 后端（固有尺寸 + `rsvg-convert`）、聊天图片按会话锚点解析（`eikonal.image` `333fd8f`、`eikonal.clim` `b1b99a1`）、页宽自适应与异步解码（I5，0.2.0）；**APNG 文档内播放**（0.3.0）：chunk 解析、帧重建/合成、播放时钟、surface/document window 区域重绘、暂停/重播、缓存与预算、降级；缩略图重采样、GIF/WebP 动画、系统剪贴板贴图/拖放未做（见 [image.md](image.md)）。**IMG1（2026-11-30）**：`image-object` 变 provider facade，支持 SVG 路径/源码字符串、PDF 页、内置 DSL 代码绘图；`image-object-export-spec` / `image-object-latex-asset` 统一导出资源；编辑命令 `insert-drawing` / `edit-drawing-at-point` / `reload-drawing-at-point` / `edit-image-page-at-point`。位图/APNG 解码路径不变。 |
| PDF 引用对象 | ✅ | `pdf-image`（path/page/dpi，懒渲染/缺后端占位，`.eikon` 只写引用）；IMG1 起 `eikonal.pdf` 同时登记 `:PDF` image-object 屏幕 provider，`(make-image "paper.pdf" :page N)` 可直接进 figure/LaTeX。 |
| 对象类型（开放） | ✅ | core 内置纯文本 / 富文本 / 缺包占位；图片 / 公式 / 链接 kind 由对应包注册（缺包时落 `:FOREIGN` 占位）；显示、指认、复制粘贴都通 |
| 内容样式收口 | ✅ | `content-face-*` 统一 help/chat/包列表/补全/状态行；没有第二套内容 `:face`/`:ink`/`:text-style` 表；由 help/chat/包列表/补全/主题审计覆盖 |
| 公式直接编辑 | 🟡 | 空公式插入、Tab 字母/乘号变体与空槽、子式/字节级键入与退格、常用结构（分式/上下标/根式/矩阵/求和等）、结构选区与 copy/cut/paste、前缀补全与模板菜单已落地；公式键收在 `formula-editor-table`（2026-11-23），公式外不再占 Tab/M-f。MI2（2026-11-24）把交互输入改成逐键增量结构编辑：运算符只包正确的左操作数，空槽填括号，连续键入一条 undo，退格不写 TEXT；新增 44 项中间态审计。完整清单、限制与命令见 [formula-nodes.md](formula-nodes.md) §3。补全浮层/图形菜单已做（`formula-symbol-palette` / `formula-template-palette`）；矩阵定界符向导也已做 |
| 公式撤销 | ✅ | `document-undo`/`redo` 优先（连续键入按命令事务合并）；公式自己的栈只在没有 session 的回落路径里有效，不是第二条并行历史 |
| 公式编辑事务 | 🟡 | surface 上打字和结构命令现在都走**原地 object-edit**（document undo；连续键入按 `:key` 合并成一步，段落缓存按节点/对象编辑指纹只重排被改对象的段）；没有 session 的预览/测试保留本地 undo 栈作为回落。presentation replace / `formula-replace-in-document` 仍可换节点。pane layout 仍每键重建，但段落缓存按节点失效（500 段含公式 headless 热排约 0.6ms/键）；提交粒度尚未完全收口 |
| 数学阵列格式（AT1） | ✅ | `array*` 的 `:rules` / `:colsep` / `:rowsep` / `:cell-style`、`layout-grid`（列宽/对齐/规则线/间距）、`array`/`aligned` 键入模板、阵列插删行列命令、`grid-cell` 列跨度（行跨度明确报错降级）；文档表格 `:aligns` 单真源、`:rules`/`:header` 进 block attributes、`tabular` 按列对齐导出。证据：eikonal.math 42 个检查文件全 PASS + typesetting 668/668；核心 380/0；eikonal.eikon book 67/67。AT1.6 `math-align`（行号/行级断页）已设计并拆独立窗口，见 [AT1 归档](archive/2026-12-archive-batch.tar.gz) §3.7/§8 |
| 统一 document 模型 | ✅ | 顶层与块级都已收口（[UD1](archive/2026-11-UD1-unified-document.md) Stage 0–5，2026-11-05）：`document-position` = 路径 + 偏移，块/单元格可寻址；`.md` 有 source/document 两种模式：非规范文件默认 source（文本缓冲区，字节无损），canonical 文件直接 tree document，document 模式规范写回；聊天代码/表格是 block 节点，不再按属性反推；块/单元格可编辑、可撤销。残余：真实窗口的视觉基线（`visual-baseline` 的 12 张已随 chip 改动重建，2026-11-06） |
| document 节点布局 | ✅ | `eikonal.typesetting` + `document-surface-pane`：盒/行/块、光标、选区、滚动、布局缓存、对象命中；样式按 annotation span 生效；txt/md/eik 默认主编辑区走 surface，line view 可一键回退 |
| mode document 能力 / session | ✅ | Phase A–F 已接入：能力/操作白名单、`session-edit`、`document-surface-pane`、`text-mode`、`eikon-mode`/tree backend、Markdown 树 session 命令、主编辑区 surface；line view 保留 fallback |
| `eikon-mode` / `.eikon` | ✅ | `eikonal.eikon` 包提供 `.eikon` v1 页面（EF1：真 reader + 页头 + 白名单 + 占位）与 `eikon-mode`；BK1 P1：页头 `eikonal-style`（默认 generic）、style 注册表/继承/契约、`eikonal.eikon.generic`、已知/未知页头字段持久化、未加载 style 只读且原文保留（`check-eikon-style` 26 项）；BK1 P2：`:include` 块只存 path/title、自动/显式加载、缺文件/循环块级占位、只写脏章、生成块只存声明、标题骨架（`check-eikon-include` 35 项）；EL1 P3 首片：tree document 纯文本索引、词移动局部窗口、分块 isearch、tree 查询替换与跳行/百分比（原 `check-document-text-index` 22 项，审计已退役）；EL1 P4 完成：50MB 只读、不做懒脊，源码分页可读完整文件（原 `check-eikon-scale` 25 项、`check-source-pager` 12 项；审计已随门禁收缩退役）；BK1 P3 第一片：`eikonal.eikon.book`、TOC/标题页生成块、style 切换/新建书（`check-eikon-book` 51 项，30 章书 39–45ms，章跳转 0.00ms，全书搜索 42ms，标题锚点/跨章链接，跨页打开 3/3，LaTeX 结构导出 31 文件、PDF 导出 43KB、引用汇总 4 项、bibliography 每书数据库 5 项；P5 预算加载/卸载 48 项、100 章/50MB 预算打开 269ms；EL1 P2 流式写（4.26MiB 保存 80ms））；与 `.md` 目标同一套 document 模型（各自一棵树；页面是 codec），公式/图片/链接/嵌入文档对象往返，块、只读 header、主窗格 tree surface、line view 回退；未登记/缺 provider 的构造落 `placeholder-object`；旧 `.eik` 后缀已退役 |
| 文档对象与文献引用（XR1） | ✅ | `eikonal.document` 对象 identity（弱表、公式共用同一 id 空间）、`document-numbering` 单一来源（含已加载 include 子树）、`eikonal.eikon` 引用索引（label/identity/重复/未加载/30 章 0.20ms）、`reference`/`figure` 对象、表/代码题注、`:list-of-*`/`:bibliography` 生成块（layout 前按需刷新）、citation numeric/author-year 与 ebib provider、LaTeX/PDF 字面号 + `\hyperlink`/`\hyperref` 投影；2026-11-27 审查修复：figure 不再消耗公式号、bibliography 先加载再建索引、numeric 缺 key/括号/切 style、`ENTRY-TITLE` 包查找、XeLaTeX+ctex+amsmath+caption 导出、figure/块 label 物化、insert-reference 全索引目标；object identity 24、numbering 16、reference index 26、render 11、citation reference 18、bibliography 8、export refs 11、PDF 5，eikonal.eikon 9 脚本 + math 39 脚本全绿 |
| 导出层（PNG/SVG/LaTeX，EX1） | ✅ | `eikonal.export`（源码在 core 的 `code/export/`）：页面模型（pt/A4/边距/页码）、行分页、PNG 离屏 raster（`dpi/72` 或 `:scale`、白/透明底、多页 `<basename>-<n>.png`，A4@2× 398ms）、SVG 矢量 painter（`<text>`、矩形/线/块框、pattern→base64 `<image>`，`rsvg-convert` 回栅格 1190×1684，vs PNG mean 6.68）、LaTeX 语义投影薄封装（只写 `.tex`，不跑 TeX）；EX1.1 把 metrics/painter/行内对象/块框下沉到 `eikonal.typesetting.clim`，GUI 与导出同源。公式 SVG、PDF、页眉页脚、页面级裁剪未做，见 [EX1 归档](archive/2026-11-archive-batch5.tar.gz) §10.5。IMG1 起 LaTeX 导出把图片统一写进 `assets/`：PDF 复制并保留页号，SVG/DSL 生成矢量 PDF（缺工具退回 PNG），导出目录可直接编译。 |
| 嵌入文档引用 | ✅ | 按 path/title 保存，只读预览，`C-c C-o` 打开；`M-x eikon-import-document` 铺平 |
| 宿主 Lisp 模式 | ✅ | 核心自带 `eikonal.lisp-mode`（`.lisp` / `.asd` / `.cl` / `.lsp`）：`IN-PACKAGE` 跟踪、`mode-evaluate`、`mode-defun-bounds`、`mode-symbol-at-point`、注释/字符串/关键字 font-lock（变更行起增量扫描）。键：`M-.` / `M-?` xref，`C-c C-d` describe，`C-M-x` defun，`M-:` expression，`C-x C-e` last sexp，`C-c C-e` region，`C-c C-m` compile defun，`C-c C-k` load file，`C-c C-r` REPL，`C-c C-j` 提交 REPL（`*Lisp REPL*` 里 `C-j` / `C-RET` 同效），`C-c C-f` 刷新 font-lock，`C-c C-g` 清 REPL 输入。`check-lisp-mode` 57 项；见 [LM1](archive/2026-11-LM1-lisp-mode.md) |
| `text-mode` / `.txt` | ✅ | `.txt` / `.text` / 无后缀回落到 text-mode；能力只有 text.edit/selection/copy，codec 是纯文本；对象/块拒绝且不改正文；含对象的缓冲区进入时只读并显式诊断、存盘拒绝 |
| 包运行时 Phase 1 | ✅ | 发现 / 清单 / API 版本 / 生命周期 / UI |
| face / 主题 | ✅ | `eikonal.theme` + API v3；face 可继承/覆盖，主题可叠加，不动包代码；core 只留通用 UI face，`formula` / `markdown-*` 由对应插件 `defface` |
| 包系统 | ✅ | `eikonal.package`：目录归档（内置只含 `code/themes/`）、版本约束、依赖事务（冲突回溯）、安装/升级/删除、selected、主题包、启动自动加载、可标记包菜单；安装复制跳过 `.git`/`_eikonal-fasl`/`dist` |
| 包依赖锁文件 | ✅ | `<package-directory>/package-lock.sexp`：`:format` / 生成时间 / 按包名排序的 name/version/systems/requires；安装/升级/删除后原子刷新；启动检查缺锁只提示，版本/依赖/系统漂移、缺包、禁用包写显式 WARNING；`M-x package-write-lock` / `package-verify-lock`；第一版只做快照，不参与求解 |
| 默认包加载 | ✅ | `run.sh` 默认 `EIKONAL_PACKAGES=1` / `EIKONAL_PACKAGE_PATH=工作区根`（默认目录在工作区外时追加它）；自动加载缺省 `:selected`（H2 Q2.1 A；`auto-load.sexp` 可存 `:none` / `:all`）；`:all` 在开窗时执行工作区包代码，工作区需可信；headless 构建不跑包自动加载；`:all` 递归加载本目录所有运行时包（冷启动慢）；`EIKONAL_PACKAGE_AUTO_LOAD=selected` 只装 `selected.sexp`，`EIKONAL_PACKAGES=0` / `EIKONAL_PACKAGE_AUTO_LOAD=none` 退出 |
| 包加载/卸载 | ✅ | 加载先递归 `:requires`（eikon → math、latex → ebib）；卸载有已加载依赖者时拒绝，需 `:force`；推荐包集 + `M-x install-recommended-packages` |
| 包运行时 API 边界 | ✅ | 六个可安装包（markdown / math / eikon / pdf / ebib / latex）都以 `eikonal.api` 为入口，另按需依赖 CLIM / rich-text / 彼此的公开系统；rich-text 与 smex 已入核，直接依赖 editor.base / clim |
| 包运行时 Phase 2 | ✅ | 钩子归属、禁用状态持久化、命令/键绑定清理（按清单命令） |
| Markdown 包 | ✅ | 树文档 + canonical codec（G6）：document 模式以节点为真相、规范写回；非规范文件按 source 模式打开（文本即真相）；声明 v4 document 能力与 `:markdown` / `:markdown-tree` codec；块/表格按 block box 排版 |
| Markdown 表格边界 | ✅ | 转义竖线、空单元格、首尾竖线、对齐、序列化转义、结构编辑区间；`check-markdown-table-edges` 42 项 |
| Markdown 结构编辑 | ✅ | 树 session 直接改节点：任务框 `C-c C-t`、插入块 `C-c C-h/e/q/l`、复制代码块 `C-c C-b`、表格命令见下一行；旧 span 结构命令（bold/italic/标题/列表/引用/围栏/链接）已于 Stage 5 删除 |
| Markdown 表格结构 | ✅ | 插/删行（`C-c C-i` / `C-c C-k`）、插/删列（`C-c C-j` / `C-c C-m`）、对齐循环（`C-c C-a`）、Tab / Shift-Tab 换格；表头/分隔行/最后一列保护；一次命令一个事务、一次撤销；`check-markdown-canonical` / `check-markdown-modes` 覆盖 |
| 主编辑区切 surface（F） | ✅ | 有文件或普通命名的 txt/md 经 `show-buffer`/打开文件默认把主窗格换成 document-surface-pane（txt 走 buffer backend、`.md` 走 tree backend），`.eikon` 打开也在主窗格用 tree session；`C-x C-v` 切换、`C-c C-r` 回 line view（回退后 auto 关闭；surface 里 `Esc` 开/收聊天面板，line view 里 `Esc` 回 surface）。光标/选区/滚动迁移、编辑/保存/回 point、M-w/C-y kill ring（`C-y` 保留公式/图片/富文本节点与注解）、C-s/C-r surface 搜索已通；`.eikon` 回 line view 显示只读源码缓冲区，再切回复用同一棵 tree document；IME 的 preedit/候选框定位、非 ASCII/IME 提交字符走 session、txt/md/eikon surface 分窗（每窗独立 session/view state 与撤销归属）、回车/C-k/C-w/C-y/C-x u、C-M-0 关分窗、C-M-1 提升额外 surface、滚动回 line view 等 surface 编辑/窗口状态已接 |
| 面板统一（G） | ✅ | 主题列表、帮助、包列表默认入口是 read-only document session；聊天 document 视图是可刷新只读 session；主聊天面板的 surface **从第一帧就是**（T8c-3③ 旧自绘窗格连同 2 个实现文件、旧类、frame 槽一起删了，约 2704 行；原 `check-chat-surface` 曾覆盖 100+ 项（已退役） |
| 其他语言包 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ✅ | 用户确认真实桌面 fcitx 可用；`check-ime-composition`（5 项）覆盖 preedit 下划线/光标绘制，其余按人工验收 |
| Info 阅读器 | ✅ | 最小阅读器（A2）：`C-h i`、菜单/索引跟随、`n`/`p`/`g`/`l`/`i`、`q`；不是完整 Info |
| CJK 断行禁则 | ✅ | 收尾标点（`。、，！？；：）」』` 等）不起行，起始标点（`（「『` 等）不收行；规则只在 `%breakpoint-at`，由 `eikonal.typesetting/tests` 覆盖（原 `check-soft-wrap` 已退役） |
| 长会话重画 | ✅ | 首帧线性（800 条约 0.9 秒，CLIM 度量，`check-layout-perf`）；二次重画 10–55ms，追加 25–70ms；行度量已缓存 |

## 3. 已知缺口

### 3.1 document / 编辑区

- **DS1 / WB1 / UD1 已收口（2026-11-05～10）**：document 节点树是唯一存储；词边界
  `next-word-boundary` 统一 C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS`（中文按字、
  emoji 不拆簇）；`.md` / `.eikon` 同一套 document 模型；G6 起 `.md` 的字节保真由 source 模式承担，document 模式规范写回。收口记录见
  [history/2026-11-completed-work.md](history/2026-12-history-frozen.tar.gz) 与三份 archive 文档。
  残余：树文档 IME/搜索已有单测；视觉基线随 chip 重建；C2 的两条预算
  （1MB 单行 \~100ms/+7MB、20k 行 C-右 \~7ms/+5MB）在 `check-perf-budget`。
- **主编辑区**的 txt/md/eik 默认走 `document-surface-pane`；line view 保留为
  `C-x C-v` / `C-c C-r` 的 fallback（line view 自己的 `Esc` 回 surface；surface 里
  `Esc` 是聊天面板开/收，不换视图）。剩余细节是少数全局命令的 surface 版本、
  真实物理输入法回归和主编辑区/独立 surface 窗口之间的窗口位置同步。
- Phase A–F 已接通；Phase G 的面板统一也已完成，主题、帮助、包列表、聊天 document
  视图都是只读 document session。主聊天面板的 surface **从第一帧就是**（T8c-3③：
  旧自绘窗格连同 2 个实现文件、旧类、frame 槽一起删了，约 2704 行；
  原 `check-chat-surface` 曾覆盖 100+ 项（已退役）。聊天输入框与主窗格也已是 surface（T8b-2c/T8d），
  `view/fundamental` 已无消费者；T8 收尾时把 `analyzer` / `view` / `view-name` /
  `application` 四个旧协议文件与 `base:views` 等休眠路径一并删除了。
- 聊天 document 模式的折叠/选择/光标已统一成 `(消息下标 . 偏移)`：折叠行用偏移 -1，
  不再用半整数屏幕行；旧分页视图与聊天里的 `C-c C-d` 回退已删除。
- 编辑器 Markdown 的 decoration 通过 text-buffer 的 decorations → annotations 投影
  （`text-buffer-decorations.lisp`），视图走 `typeset-document`。**软换行仍在排版层、不在 document**（一行一个节点是永久边界，
  见 document-contract.md §6、[soft-wrap.md](soft-wrap.md)）：Q1-C1 把断行机会收成唯一
  规则，2026-11-05 起 surface 的 `C-a` / `C-e` / `C-k` 也按**视觉行**工作（↑/↓ 早已如此），
  document 位置语义不变。
- 主聊天 surface 的 viewport/尺寸/跟底问题随旧窗格删除而消失（不再是「两块窗格
  抢 viewport」）；旧 `check-chat-surface` / `check-window-switch` 曾覆盖（均已退役）。
- Markdown 表格结构只做插/删行、插/删列与对齐循环；不做列宽调整、单元格合并/跨行。
  表头/分隔行和最后一列明确拒绝，失败不改源码、不留空撤销步；结构编辑只重写被碰到
  的源码 span。
- 表达式/大小写结构变换、transpose、`extract-as-function` 已随语言支持层删除
  （0.4.0）。编辑器工具的**多行**局部替换走 `editor-edit`：一次调用一个 document
  事务、一条撤销，对象/树边界在 apply 时检查（见 `editor-edit.lisp`）。
- 2026-11-21 收口：① tree 文档页面上 `new-chat` 的「会话不变」是**审计时序**
  （`execute-frame-command` 只入队，`settle` 只是 `sleep`），`check-chat-composer-bar`
  改成 wait-until 后 standalone 通过；第 7 段随后拆成独立的
  `check-chat-composer-tree-page`（全新 frame + 一次交接），第 1–6 段与它都回归
  `--quick`；② 只读收成一个答案
  `PAGE-READ-ONLY-P`（session + document 两个来源），撤销允许（回退不是新写）、
  重做与 tree 存盘拒绝；③ 独立 tree 窗口里 `C-x C-q` 解除只读后命令表没重同步、仍打不了字
  （2026-11-22 已修：`d0b8b8ce`；旧 `check-main-surface` 145 → 151，读→写/写→读
  两个方向都验命令表与 `document-surface-editable-p`）。
- 直接编辑（不在命令里）与跨缓冲区编辑不再是旁路：每次编辑自成 document 事务
  （`with-document-edit`），撤销覆盖；它们没有命令级分组，跨缓冲区原子编辑明确不做。
  Q1-C2 已把派生缓冲区的原生写收成 `code/buffer/storage/derived-buffer.lisp` 的显式 API。
- 公式的真相已经是 `formula-tree`/`math-*` 语义节点：构造器负责校验，排版按类
  分派到 `typeset-node`，`big` 是算符原子（无 body，上下限走 `sub`/`sup`）；
  `form-spec`/`math-noads` head 分派已从主路径删除。`math-formula`（`make-math-formula`
  的短别名，页面写回用它）只收
  节点；旧 `.eikon` 的 quoted list 不再支持，也没有迁移入口（格式没有历史债务）。页面用 `(preamble :requires …)` 声明 provider，正文不必写前缀
  （冲突报 `page-operator-conflict`）。公式里的算符就是字符原子
  （`(seq (var "a") #\= (var "b"))`）：`=`/`+` 只带 TeX spacing class，
  不建 relation/infix 分组，也没有数学语义。relation 节点已在 2026-11-29 整个删除
  （编辑器键入 `=` 直接产平坦序列）；infix 仍在编辑器内部成组、写端展平。
  MC1c（结构编辑/输入引擎从派生旧 list 视图迁到节点）
  不在 MC1 出口判据内，按
  [../../eikonal.math/docs/math-editing-roadmap.md](../../eikonal.math/docs/math-editing-roadmap.md)
  §12 与 MI3.2 合并设计，**已在 MI3 窗口完成（2026-11-25）**；MC1 结果见
  [archive/2026-11-MC1-math-constructors.md](archive/2026-11-archive-batch5.tar.gz)，
  MI3 结果见
  [archive/2026-11-MI3-typed-run-input.md](archive/2026-11-archive-batch5.tar.gz)。
- 公式节点写路径的设计见 [formula-nodes.md](formula-nodes.md)（K1a–K1d）。已落地：
  K1a（只读 `formula-node` 树、文本位置 ↔ 子式路径）、K1b-1（节点替换原语）、
  K1b-2a/2b（`with-formula-edit` 曾以换节点提交；2026-11-24 起统一原地
  object-edit，节点下标仍用于缓存/定位）、
  **K1b-2c（值式提交）**、K1c-1（断点单元 + 增量排版）、K1c-2a（对象自带行内盒）、
  K1c-2b 第 1 步（core 盒打包原语 + API 导出）。
  `document-object-edit` 现在只剩「没有 session 的预览/测试」这一条回落（K1d 已
  落地）；K1c-2b 第 2 步的子式盒/命中已落地，断行按子式独立单元（L5）另立。
- P4 输入模式第一步（2026-11-14）：`insert-formula` / `insert-formula-at-caret`
  （`.eikon` 的 `C-c C-m` 已改为插空公式，不再读 Lisp）、`Tab`/`Shift-Tab`
  空槽导航（2026-11-24 起 Tab 先展开字母/乘号变体，无变体时才跳空槽）、`C-c C-]` 退出；增量输入引擎认符号表名字与 `<=`/`>=`/`!=`/`->`，
  `sqrt`/`root`/`frac`/`binom`/`abs`/`floor`/`ceil`/`cancel`/`boxed`/`overbrace`/`angle`/`norm`/`matrix`/`pmatrix`/`bmatrix`/`vmatrix`/`cases`/
  `sum`/`prod`/`int`/`sin` 等函数变模板并进第一个空槽（重音模板暂关，`hat`/`bar`
  按普通标识符），`C-c C-\` 符号名补全，`...` 成省略号；`\` 和 `/` 是普通字面
  字符（分数入口是 `M-f`）；普通方向键左/右按内容格顺序、上/下按子盒中心；
  文档 undo 删掉插入的公式后编辑状态不再抓着缓存对象。
  2026-11-26 MC2 把格模型收口：source path 由排版层写入（`math-noads` +
  `TEX:FIELD` 的 source 槽），字符算符 `= + | ( )` 是内容格；
  `formula-cell-index` 是 `formula-sub-boxes`/caret/click/selection 的唯一来源，
  fence/with content 等复合格有合成并集盒，cell/ink 拆成
  `formula-cell-box`/`formula-ink-box`；命名算符（`∏/∑/sin/lim`）是 head path 0
  上的可停原子格，scripts/body 仍是子格（fence 定界符 v1 保持结构）。
  `eikonal.math make test` 39 个脚本全绿（typesetting 665/665）；
  `check-formula-input` 411、`check-formula-cell-invariant` 1889、
  `check-formula-source-boxes` 87、`check-formula-click` 49、
  `check-formula-structure` 78、`check-formula-caret-selection` 12、
  `check-math-objects` 70、`check-eikon-mode` 95、`check-eikon-surface` 28。
  结果与边界见
  [archive/2026-11-MC2-math-cell-model.md](archive/2026-11-archive-batch5.tar.gz)。
  真实 surface 会刷新带选区的公式（高亮不报错）；块内公式也走 object-edit，document undo/redo 保持公式对象身份。
  矩阵/定界符向导已做（M-x `formula-insert-matrix-wizard`，问行列数与
  pmatrix/bmatrix/vmatrix/matrix，每格空槽；`check-matrix-wizard` 10 项）。
  图形模板调色板已做（M-x `formula-template-palette`，CLIM 菜单列出
  说明+模板名；`check-template-palette` 5 项）；符号补全浮层已做
  （M-x `formula-symbol-palette`，按前缀弹符号候选；`check-symbol-palette`
  7 项）。重音模板可作为**显式**模板插入（调色板/`formula-insert-template`，
  `hat`/`tilde`/`bar`/`vec` 等），但键入路径仍不自动识别，`hat` 仍是普通标识符。
  跨多个 inline object 的混合复制已验（`check-multi-object-copy` 3 项：两个公式
  之间的复制、公式+普通文本的裁剪）；仍缺：跨层多父选区的**交互**选择
  （两个对象间 Shift+click）验收。键入/结构命令出错会回滚 undo/redo 并清掉半途状态；
  文本叶连续插入已按一段 undo 合并；结构命令各自一条。`.eikon` 里 math 的键位由 eikon 在公式输入中
  委托回来（`C-c C-i/t/k/l` → insert/type/delete/last，`C-c C-q` → 退出），
  `C-c C-m` 仍是插入空公式，`edit-formula-at-point` 只剩 M-x。
- 公式修改在 document surface 上走 **document 事务**：打字和结构命令都是原地
  object-edit（document undo）；presentation replace / `formula-replace-in-document`
  仍可换节点。在普通缓冲区里公式仍是原子 item，结构编辑走 object-edit 回落。跨行/
  块级布局按文本行（一行一个节点），这是“直接编辑”的下一层。
- 链接打开已统一到 `open-link`：surface/聊天只读点击打开、可编辑用 `C-c C-o`；
  默认复制，`*open-link-function*` 可配外部打开。`hyperlink-object` 可插入/编辑（eikon），
  颜色走 `link` face，`M-n`/`M-p` 导航，每窗后退/前进历史（`hyperlink-back`/`hyperlink-forward`）；
  HX1.4 起 cross-reference 也进同一 follow 历史与 `M-n`/`M-p`。
  见
  [hyperlink-system.md](hyperlink-system.md)。

- **块内编辑（2026-11-26 更新）**：run 内编辑把带属性/行内对象的插入拆成
  prefix / 插入 / suffix 独立 run，**插入节点的 attrs 和对象不再被摊平丢失**；普通
  纯文字仍合成一个 run 保持代码块逐行语义。块重建改走
  `DOCUMENT-SWAP-NODE`（同 index 换节点，不删范围），**块里的
  `:PRESENTATION` 注解不再被丢掉**；注解 offset 会随编辑重映射（suffix/插入后的
  注解按新 run 布局平移，前/后端点规范化）。
  审计 `check-block-run-attrs` 9 项。表格单元格被清空时不再留下零长度
  `text-run`（`check-tree-editing` 37 项含“清空单元格”）。块内编辑的已知缺口
  到此关闭。
- **40MB 中文大文档（2026-12-04，L 线 + O1）**：多段页在 1GB 堆下可打开/编辑/保存/快照
  （载入 0.46–0.51s、首排 5.21–5.34s、保存 69–70ms、autosave 快照 42MB/62–76ms，
  RSS 282–809MB）；**单段 40MB 中文只读**（1Mi CJK 段落守卫，0.4s 拒绝），不承诺
  可编辑。首排 5.3s 是已接受边界，不宣传「秒开 40MB」；惰性盒滚动 ensure p95
  23–31ms，首次造盒 max 0.28s。外部改动默认不静默覆盖（`DOCUMENT-SAVE-CONFLICT`）。
  段内键入 1 个普通字符后不再拆节点，第 0/中/末段重排 p50 99/114/109ms（修前
  5.04/2.54s），末尾 78ms；p95 175–242ms 是整页 28 万行盒克隆 + GC，顶层**结构**
  插入仍是 2.95s（绝对 base，O2 条件项未做）。基准 `make large-edit-latency`。
- **IME preedit 绘制（2026-11-26）**：`%document-surface-draw-composition` 的
  下划线与 2px 光标用 raster 逐像素验过（`check-ime-composition` 5 项）；实际输入法
  候选窗/组合键仍需人工验收。
- **页面身份（2026-11-26 收口）**：`editor-buffers` 把打开的 tree 页面（按
  session 去重）和缓冲区列在一起，`editor-read` 也能按路径/当前页读取 tree 页面
  （`SESSION-SERIALIZE`）；平台查询的 schema 升到 v2，`platform-selection` 的
  `:buffer` 现在是页面短名（缓冲区名或 tree 页面文件名），并新增 `:page`
  `(:NAME :PATH :KIND :FORMAT :MODIFIED)`。顺手修了 `DOCUMENT-PATHNAME` 泛型分属
  两个包、导致 tree 页面 `SESSION-PATHNAME` 恒为 NIL 的 bug。当时的历史审计
  `check-page-bridge` 7 项（已删）。

### 3.2 聊天

- **事件日志投影（Cut 4，2026-11-07 收口）**：会话的消息是 `CHAT-APPEND` 写入的
  `:message` 事件链的投影（`code/chat/event-log.lisp`），序号连续；整链替换（落盘
  恢复、探针清空）时从新链重建。流式分片（`:reasoning-delta` / `:answer-delta` /
  两个 `-end`）也进日志，实时正文改为投影缓存，旧的 `%LIVE-*` 槽与锁已删。
  工具结果 / 审批卡片本来就以 `:message` 事件进同一日志，`document-edit` 归 document
  事务层。`check-chat-log` 24 项，含 8 线程 × 50 条
  并发压测（消息一条不丢、日志序号 1..400 连续）；落盘的脏标记/脏会话表也加了
  自己的锁。
- 长会话首帧（typeset surface）：800 条消息 document+首次排版约 0.9 秒（CLIM 度量，
  见 `check-layout-perf`），绘制只走视口（20k 行整篇 1110ms → 视口 2ms）。
  旧自绘窗格已删除，不再有 fallback 路径。
- **目标 / 计划 / 待办（2026-11-15）**：状态显示在 AI 顶栏（`计划`、`目标` /
  `目标·暂停` / `目标·受阻`、`待办 1/3`），不占输入框上方；入口是 M-x `goal` /
  `goal-status` / `goal-pause` / `goal-resume` / `goal-clear` / `plan-mode` /
  `todos` 与 `C-c a` 前缀键。输入框只发模型消息，没有 `/goal` 这类斜杠命令。
  `check-chat-goal` 28 项覆盖 M-x 名字、键位、顶栏标签与缺省拒绝。
- 收尾追加已增量；滚动走 scene 全帧重画（120 行页整帧 p95 12ms，RD1 已收口，
  见 [archive/2026-11-RD1-rendering-repaint.md](archive/2026-11-archive-batch5.tar.gz)）；
  实时尾巴只重排变化的消息。
- 刷新会保留光标/选区/滚动；篇末 `(count,0)` 映射到最后一条消息；落盘失败会显示到
  迷你缓冲（`*chat-store-error-hook*`），不再只进 `*WARNING*`。
- 流式正文（思考/回答）以带 `:LIVE` 的节点就地增长：那口钟每 50ms 核对一次实时槽，
  重画基础间隔 60ms（`+CHAT-LIVE-REFRESH-INTERVAL+`，见 `REFRESH-LIVE-REASONING`），
  再按上次整段重排耗时自适应（至少 2×耗时，上限 2s），焦点在编辑区时保底 1s；
  输入框或对话区刚被编辑/移过光标后的 0.4 秒内降到 250ms，把 frame 线程让给光标与
  打字（`+CHAT-LIVE-REFRESH-CARET-BUSY-INTERVAL+` /
  `+CHAT-LIVE-REFRESH-CARET-BUSY-WINDOW+`），手停下来回到基础/自适应间隔；对话区往上移光标
  还会停跟底，流式刷新不会把视图拉回末尾。补拍会先记下刷新时刻，不会再和下一片分片背靠背各排一次整段
  重排。一步落盘后换成正式消息，正文不重复。

### 3.3 包与运行时

- `eikonal.api` 是插件入口，运行时 API **15**；当前 **80** 导出 = stable 67 /
  experimental 5 / internal 8，另有 **158** 个 `:private` 不导出；旧的 383 面在
  `eikonal.editor.api`（GUI/命令/窗口/eval）。`api-manifest.sexp`
  是唯一手写来源，`packages.lisp` 的 `:export` 由它生成，`check-api-surface` 对账；
  规则与版本史见 [api-stability.md](api-stability.md)。六个包清单统一要求 API 13。
  清单 API 版本：markdown/math/pdf/eikon/latex/ebib 13（image 不再是独立清单）。
- 包 API 边界：跨仓 `check-package-api-boundary` 已退役（2026-11-23），
  `make packages` 不再检查六个包的 `::`。测试里仍有 7 处 `eikonal.*.base::`
  作为已知债保留；要恢复检查就先把它们改成 `eikonal.api` 的公开面。
- `eikonal.rich-text` 已是核心系统（`code/rich-text/`），由 `eikonal.editor` 依赖
  加载；document 内容样式由它统一解释（`content-text-style` / `content-ink`），
  不再是可安装包。
- `eikonal.fold` 也是核心系统（`code/fold/`），只依赖 CL：`fold-state` 记展开状态，
  `fold-group-adjacent` 做相邻分组；`eikonal.chat` / `eikonal.editor` 依赖它，反向
  不成立，也没有 `eikonal-package.sexp`。
- `eikonal.smex` 自 SM1（2026-12-01）起是核心系统（`code/smex/`）：M-x 的
  provider 由 `eikonal.editor` 默认加载并接管，历史/次数仍落 `~/.eikonal.d/smex.sexp`；
  没有 `eikonal-package.sexp`、不再走安装/加载生命周期，摘掉 provider 后核心的
  迷你缓冲回落仍可用。
- `eikonal.package` 的同一个 `package-desc` 同时承载分发与运行时字段；包运行时不再
  是独立系统。依赖冲突会回溯换版本；启动自动加载可配 `:none` / `:selected` / `:all`，
  禁用状态仍落盘到 `~/.eikonal.d/runtime-packages.sexp`；`package-lock.sexp` 第一版
  已落地（安装/升级/删除后原子刷新，启动只报告漂移）；autoload 生成还没做。
  锁只做已安装快照，不参与依赖求解/版本钉死；没有自动恢复或同步动作，漂移后只有
  `M-x package-write-lock` 重写。
- 包系统当前**明确只做本地目录归档**；HTTP 归档、签名、tar 包与 `package-vc`
  不在当前范围。
- 本地范围内已补齐：可标记包菜单、依赖冲突回溯、启动自动加载、包锁文件；还缺索引
  增量与 autoload 生成，**两者都不在本次（EC1）范围**：索引增量的触发条件是归档
  ≥ 20 个包或刷新 \> 50ms；autoload 生成要改加载模型，另立提案。
- 卸载会摘运行时注册与安装目录；钩子只摘包新加的回调，清单里声明的命令会从所有
  已登记命令表里摘掉（含菜单/按键）；ASDF 代码仍在镜像里。
- 主题已接线到正文/光标/Markdown 链接与标记/补全/公式/窗格底色，以及聊天选区、用户
  气泡、代码块、折叠灰、M-x 浮层、顶栏次要文字、代码卡标题/边框、表格表头/外框与
  输入框边框、mode line、isearch 命中、聊天报错；`eikonal.hyperlink` 的 `hyperlink-object`、
  renderer 的 `:link` run 与帮助链接都走 `link` face（见
  [hyperlink-system.md](hyperlink-system.md)）；warning 已接聊天打断，少数其他绘制点仍可继续
  改成查 face，见 [theme.md](theme.md) §5.3。

### 3.4 其他

- **knowledge 根基（2026-12-04，N 线）**：导航/图/反链已可用（888 页 / 3,434 link
  occurrences，扫描+建图 199ms / 101MB RSS，backlink p95<1µs），
  `eikonal.wiki/corpus/sources/` 证据层 gitignored、当前 checkout 的 396 条证据页
  链接是**预期 unresolved 基线**（`tools/corpus-baseline.sexp`，`corpus-check` 目标
  报告漂移）；888 页导航 RAG 索引 910 chunks/~0.9MB。生成器写稳定 `eikonal-id`，
  `wiki-rename-page` 保留旧路径 alias，slug 冲突记 issue；非 heading `:id` 产
  `:explicit` anchor；`eikonal.wiki/ui` 只走 `editor.api`（`after-save-hook` 已导出）；
  `M-x wiki-reindex` 处理外部改动，`M-x wiki-show-backlinks` 有离屏探针。
  N7 的 183k 页与 1,296 页含 sources 规模未常驻；见
  [N](archive/2026-12-archive-batch3.tar.gz) §9。
- **大文档中段编辑（2026-12-04，O 线）**：O1 已落地——`SIMPLE-DOCUMENT` 对无属性
  纯文字的 run 内插入原地合并，40MB flat 页段内键入不再增顶层节点；第 0/中/末段
  重排 p50 99/114/109ms（修前 5.04/2.54s），末尾 78ms。**未达** p95 ≤150ms：
  p95 175–242ms 是整页 28 万行盒克隆 + GC 尖峰；顶层结构插入（新增 text-run）仍因
  绝对 base 平移实测 2.95s，O2 条件项未做。O3 真实书页/离屏 frame 与 O4 内存余量
  也未做，仍只有合成 flat 页数字。见
  [O](archive/2026-12-archive-batch3.tar.gz) §8。L 的 completed
  只覆盖打开/保存/不 OOM，中段键入以本条为准。
- 旧 `.eik` 后缀已于 2026-11-14 退役：`eikonal.eikon` 只注册 `.eikon`，核心不再有
  `:legacy` 格式分支；旧 `.eik` 按纯文本打开，改名 `.eikon` 后可恢复对象结构。

- CLIM input editor 已不依赖 Cluffer（CL1，2026-11-10）：Edward 改用树内
  `eikonal.clim.line-buffer`，同级 `../cluffer` 已删；dired/rich-text 的 8 处旧
  `ACCEPT` 换成 `read-minibuffer-line`。细节见
  [CL1 原文（batch2 包内）](archive/2026-11-archive-batch2.tar.gz)。
- IME 真键盘按用户确认真实桌面 fcitx 可用；合成事件与组合态管线由
  `check-ime-composition`（5 项）覆盖 preedit 下划线与光标绘制，真输入法按人工验收。
  Xvfb 环境里 SDL2 没接上 fcitx，那只是该测试环境的限制，不再当作阻塞。
- 核心检查 4 条（`make test`）：document model / transaction / paths / api-surface；
  名单与判据见 [dev/checks/README.md](../dev/checks/README.md)。旧 151 项脚本与
  「8 条核心审计」都已删除，只作为历史参考。
- 检查超时/重跑/报告/锁：GT1（2026-11-30）已随批处理门禁拆除；`make test` 直接
  跑完，失败就是失败。
- style、file-size、ignore-errors、trailer、doc-facts、链接、退役词都只是手动目标，
  不挡日常提交；file-size / ignore-errors 棘轮已删除。
- 夜间批处理与 `dev/reports/` 的连续绿天数记录已删除，不作为交付证据。
- 不接 GitHub Actions；验证只在本地/自建环境跑：`make test` / `make smoke`。
- 开发期工具 `dev/reload.sh`（热加载镜像）与 `dev/self-dev/`（人机结对循环）已于
  2026-11-04 删除：作者按「改完重启」走，不再维护常驻镜像与旁路状态。

## 4. 下一步

- **收敛路线图（2026-12-03）**：[roadmap.md](roadmap.md) 登记 A–I 九条线：页面语料、
  运行时安全、harness 收口、编辑器债、API/版本/系统、构建复现、验证文档、范围决策、
  去重与单一事实源。任务清单已拆到 [tasks/](tasks/README.md)，路线图只保留验收场景、
  波次与依赖；唯一验收场景见 §0；范围冻结已于 2026-12-06 解除。
- **AT1 数学阵列/表格**（2026-12-01）已完成并归档：`array*` / `layout-grid` /
  `:cell-style` / 列跨度、`array`/`aligned` 模板与阵列行列命令、文档表格
  `:aligns` 单真源与 `tabular` 列规格。AT1.6 `math-align`（行号/行级断页）
  出了设计、拆成独立窗口，尚未开工。见
  [archive/2026-12-AT1-array-and-table.md](archive/2026-12-archive-batch.tar.gz)。
- **路线图**：Q2/Q3、数学、平台路线已清空；**RD1 渲染/重画**已于 2026-11-30
  完成并归档：刷新请求合并、retained scene 成为唯一绘制路径、expose/滚动/公式
  键入回归齐，整帧 p95 12ms。见
  [archive/2026-11-RD1-rendering-repaint.md](archive/2026-11-archive-batch5.tar.gz)。
  同日 **IMG1 图片/绘图** 从路线图移入任务窗口并完成：`image-object` provider
  facade、SVG 路径/源码、PDF 页 provider、DSL 代码绘图、figure/LaTeX assets。
  完成后归档，见 [archive/2026-11-IMG1-image-drawing.md](archive/2026-11-archive-batch5.tar.gz)。
  B4、P2 已移除，G3 取消，L5 真实窗口验收不列入路线图。
- **非路线图缺口**：以本文 §3 为准；目前列出的有权限/审批收口、少量主题 face、
  IME 实际输入法人工验收、model-level 评测（AE1 tool-level 21 项已做；model-level 未做）。这些不是阶段判据，需要时单独立项。
- **不排期**：LSP、严格乱序 undo、HTTP 归档/签名。
- **API 面**：`eikonal.api` 导出 80 个符号（67 / 5 / 8，见
  [api-stability.md](api-stability.md)），另有 158 个 `:private` 不导出；旧的 383 面在
  `eikonal.editor.api`；运行时 API **15**。

## 5. 相关文档

- 架构与决策：[architecture.md](architecture.md)
- 工作台阶段与判据（原平台路线）：[2026-11-platform-roadmap.md](archive/2026-11-archive-batch5.tar.gz)
- document 目标模型：[document-model.md](document-model.md)
- 扩展指南：[extending.md](extending.md)
- 主题与 face：[theme.md](theme.md)
- 链接系统规划：[hyperlink-system.md](hyperlink-system.md)
- 包系统：[package-system.md](package-system.md)
- 迁移期文档（归档）：[archive/2026-10-document-migration.md](archive/2026-10-document-migration.md)
- 任务与归档规则：[tasks/README.md](tasks/README.md)
- 变更摘要：[../CHANGELOG.md](../CHANGELOG.md)
- 历史进度日志：[history/2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz)

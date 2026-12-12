# 任务与并行窗口

> 状态：current；最后核对：2026-12-12。当前验证方式、工具数与启动时长以
> [../status.md](../status.md) §1 与 `make test` 的输出为准；本文件只维护窗口与规则，
> 不复制这些数字，避免两处漂移。
> 已完成并归档：DL1 / EP1 / RP1 / LM1 / GS1 / ST1 / LV1 / CP1 / EF1 / ER1 / TD1 /
> DI1 / PB1 / GB1 / G6 / CB1 / BK1 / EL1 / LR1 / MC2 / XR1 / HX1 / CD1 / EX1 /
> EX2 / EX3 / EX4 / AQ1 / LD1 / PJ1 / AT1 / AS1（batch1–batch5 各包）；2026-12-04 的
> B/C/E/F/G/H/I 七份与 B5 审计在
> [batch2](../archive/2026-12-archive-batch2.tar.gz)；2026-12-07 的
> A/K/L/N/O/Q/R/S/T/U 十份在
> [batch3](../archive/2026-12-archive-batch3.tar.gz)；2026-12-08 的
> CK1/CM1/D/DO1/DP1/DT1/ER2/GM1/GP1/IN1/KN1/PF1/PF2/PK1/PS1/RF1/RH1/RH2/TM1/
> TR1/TX1/V 二十二份在
> [batch4](../archive/2026-12-archive-batch4.tar.gz)；2026-12-09 的 CG1/EX5 两份在
> [batch5](../archive/2026-12-archive-batch5.tar.gz)，同日的 CG2 在
> [batch6](../archive/2026-12-archive-batch6.tar.gz)，2026-12-10 的 SK1/CM3/PF1.7
> 三份在 [batch7](../archive/2026-12-archive-batch7.tar.gz)，2026-12-10 的 PA1/CG4 两份在
> [batch8](../archive/2026-12-archive-batch8.tar.gz)。每份的当时目标、证据与现行替代见
> [../archive/README.md](../archive/README.md)。
> AM1 动作空间模式的跨仓文档在
> [`eikonal.harness/docs/history/2026-12-harness-history.tar.gz`](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz)（`action-space-modes-plan.md`）。

## 0. 任务状态与规则

状态词汇：

- **design**：规划完成，未开工；文件可以引用，不要当成已实现。
- **in-progress**：已开窗口、有未提交改动；同一时间只让一个窗口改它。
- **completed**：工作项完成，等效果判据或归档；不再开新窗口。
- **output**：某任务的产出文档；只读引用，不单独开窗口。

新建/执行：

1. 挑一个**不依赖其他窗口**的条目，在本目录建 `<任务号>-<短名>.md`（路线图条目已按
   A–I 建好线级文件，拆窗口时在文件里补「拥有文件」），并在 §1 队列里登记。
2. 把任务文件全文给窗口（或让它先读文件），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 拿不准就把问题写进结果的「阻塞」，不要动共享文件。
4. 任务完成后：把文件移进 [../archive/](../archive/README.md)，更新归档索引，再从
   §1 队列与 [../README.md](../README.md) 的当前任务段里移除。较大的批次追加到对应的
   `.tar.gz`（2026-12-08 的批次见
   [../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)）。

## 1. 任务队列与最近任务

**2026-12-06 范围冻结解除**：新功能/新包可以开窗，不再要求先完成收敛 release；
开窗前仍按 §0 建任务文件、登记队列、只改自己拥有的文件。

**当前队列：FM1（in-progress；2026-12-12 DC1 后重新规划为 FM1.7.0–FM1.7.8，见 [任务页 §9](2026-12-12-FM1-focus-pointer-model.md)；原 FM1.2–FM1.6 主体完成）；FM3（design；ASK-PANE 自绘垂直表单，从 FM1.7.7 拆出，2026-12-12）；FM2（完成带偏差；S0–S3、S4a 已落地，2026-12-12）；FM2 S4b/S4c（design；表格/数学子环境焦点，决定已定，2026-12-12，见 [任务页](2026-12-12-FM2-S4bc-child-environment-focus.md)）；DC1（完成；纯层 document cursor 运动基底，2026-12-12）；EM4（in-progress；S1–S3 完成，2026-12-12）。** EM1（带偏差）、EM2（带偏差）、EM3（负结果）均已完成（2026-12-11～12）；新工作先在 §0 建任务文件、登记队列。SD1、RK1、EA1、DR1、EV1、VR1、MM1 均已完成（2026-12-11）；
MM1 的 2 条图像 A/B、VR1 的真实 `verify-run` 都已用本机 key 实跑（VR1 `VERDICT: PASS`）；所有外部证据项均已落盘（各任务页 §5）。来自 2026-12-09～11 的自开发复盘（窗口 315 个提交；
场记见 [postmortem 0001](../postmortem/0001-composer-corners.md) 与各任务页 §0）。
UP1（表格单元格上下循环）已完成（文件 §6）；CG5（段落级跨帧增量记录）完成（带偏差）：
普通段落一条记录，key 不变则复用，连打 50 字只重录 1 段；整页 wrapper 把滚动
p95 收回 27ms，跨页段落缓存 recorded 0/reused 26；真实窗口已验滚动与 50 字
连打，presentation 点击仍只有离屏证据。文件见
[2026-12-CG5-paragraph-incremental.md](2026-12-CG5-paragraph-incremental.md)。
PA1 与 CG4 已随 [batch8](../archive/2026-12-archive-batch8.tar.gz) 归档；CG3
（document surface 只有 CLIM output record 一条路径）完成（带偏差），文件仍留在
本目录作历史参考。

| 线 | 任务文件 | 状态 | 结果 |
| :--- | :--- | :--- | :--- |
| DC1 document cursor 纯层运动基底（不涉及 GUI） | [2026-12-12-DC1-document-cursor-pure-motion.md](2026-12-12-DC1-document-cursor-pure-motion.md) | 完成（2026-12-12） | D0 红基线（538 检查/201 失败）→ D1 `document-motion` 引擎 + D2 结构单位 + D3 word/sentence/paragraph + D4 apply/map-items/items/region/delete + D5 focus 改委托 + D6 fuzz/性能 + D7 文档。units 546/0、parity 313/0、fuzz 1000 步 0 失败（move=784/delete=216/boundary=241）、navigable 26/0、`make test` 383/0、test-fast 414/0；1MB 文档 item 10k p95 10µs、word/paragraph p95 30µs。偏差：line 保留列与 focus 行首的差异显式钉住、paragraph forward 与 GUI 的「本段末」不同（按已确认 A 口径）、tree line 与 GUI 去重未做，见文件 §7.3。 |
| FM2 S4b/S4c 子环境焦点：表格单元格与数学公式的 navigable 适配 | [2026-12-12-FM2-S4bc-child-environment-focus.md](2026-12-12-FM2-S4bc-child-environment-focus.md) | design（决定已定，未开工，2026-12-12） | CE0 基线 → CE1 位置派生 scope → CE2 表格 → CE3 数学 → CE4 历史/恢复 → CE5 GUI 单入口/清理 → CE6 收口；窗口 FM2.1 表格 / FM2.2 数学。已定：位置派生 scope（不加 manager 栈）；数学 adapter 在 eikonal.math（加 eikonal.focus 依赖）；`:script` 放 CE3 后段；只读输出另开 FM2.3；最后一格 Tab 退出到表后首个可停位置；只读公式复制整条。 |
| FM2 全局焦点管理器：context registry + modal stack + history | [2026-12-12-FM2-global-focus-manager.md](2026-12-12-FM2-global-focus-manager.md) | 完成（带偏差，2026-12-12） | S0 `eikonal.focus` manager（registry/modal LIFO/有界 history/事务回滚/子环境协议）、S1 影子审计、S2 GUI pane manager（A→B→A 恢复 caret、关闭无悬空）、S3 question/I-search/M-x/ASK-PANE 的 enter/leave、S4a document 的 character/word/line/paragraph；套件 414/0，7 个新探针 33/0、20/0、31/0、20/0、15/0、22/0、26/0。偏差：manager per-frame、restore-target 保留、S4b/c 适配器与 S5 清理未做、活窗 L3 未跑，见文件 §9。 |
| FM1 焦点模型：可导航指针 + 投影（含 GUI 运行时合同与 CL 协议形态） | [2026-12-12-FM1-focus-pointer-model.md](2026-12-12-FM1-focus-pointer-model.md) | in-progress（2026-12-12 重新规划为 FM1.7.0–FM1.7.8；原 FM1.0–FM1.6 主体完成） | FM1.0 产出 [../focus-model.md](../focus-model.md)（L0–L3 × C1–C31、CL 协议、GUI 运行时合同）；FM1.1 `code/focus/` 纯层（类型/事务/damage，套件 199/0）；FM1.2 问题框单选/多选/自由文本 `:question` binding + overlay + IME 锚点 + picker（`check-question-focus` 44/0），但 ASK-PANE 的 accept-values 表单活窗不可用，改为自绘表单（§9.3 FM1.7.7，已拆 FM3）；FM1.3 分窗/`C-x o`/OS focus/minimize/restore/多 frame 键闸；FM1.4 M-x/补全/isearch（含历史）选中项走 cursor、query/last-match 归 binding；FM1.5 十七片（caret 规范化、session cursor 真相、preview/hit-test/click/drag、休眠分窗映射、resize/font/theme、运行时 DPI）；FM1.6 统一性/transition/golden/fuzz。**DC1 后重新规划：剩余 = GUI 运动去重、caret 直写 49→≤10、对象命中/preview、record role+IME+局部 damage、读循环统一、OS DPI/WM+L3 harness、ASK-PANE 自绘表单**；见任务页 §9（已确认；ASK-PANE 已拆 FM3）。 |
| FM3 ASK-PANE 自绘垂直表单（字段 cursor/焦点/输入/校验） | [2026-12-12-FM3-ask-pane-form.md](2026-12-12-FM3-ask-pane-form.md) | design（2026-12-12；从 FM1.7.7 拆出） | 用自绘垂直表单替换 CLIM `accept-values`：字段 `form-cursor`、Tab/Shift-Tab/M-n/M-p/点击切换、Enter 提交、Esc/C-g 取消、校验/超时、IME 锚点；保留非阻塞 `ask-pane` API 与问题框自定义 displayer。切片 F3.0 可行性 spike/现状探针 → F3.1 字段模型+cursor → F3.2 自绘布局 → F3.3 输入/焦点 → F3.4 提交/校验/取消 → F3.5 调用方迁移 → F3.6 活窗 L3+文档。未开工。 |
| EM4 Runtime-native loop：delta 编辑 + 活 image 探针 + 回滚 + case brief + finish | [2026-12-12-EM4-runtime-native-loop.md](2026-12-12-EM4-runtime-native-loop.md) | in-progress（S1–S3 完成，2026-12-12） | S1：`lisp-source` 新增 `patch-form`（form 内唯一 OLD→NEW）与 `repair-attempt`（patch+save/load+一次探针+红时恢复旧 form）；`live:true` 在活 image 跑带 `LIVE-PROBE` 标记的 GUI-free 探针，默认仍冷跑。S2：`:repair`/`:runtime-dev` 回合前在用户消息里拼 <=2400 字符 case brief（上次探针 + 文件磁盘 outline + 最后提交 + ledger + budget），不跑探针，`EIKONAL_CASE_BRIEF=0` 可关。`check-repair-attempt` 16/0、`check-case-brief` 11/0、`check-repair-verify` 23/0、`check-mode-prompt` 32/0、action-space 全过，`make test` 383/0、`make test-fast` 292/0，BUILD-OK 0 own warning；S3：`repair-verify {finish:true}` 在 PASS 后直接跑 `editor-finish` 证据门（probe 三字段自动填，缺字段 NOT ACCEPTED），不自动写 ledger/commit；真模型离屏冒烟 1 call/2 steps/22k/7.9s；真窗 socket 驱动：修复 buffer/disk revision 后 1 call/2 steps/22.3k（live PASS），已修 S2.1–S2.3；自然 mini-fixture 13 steps/16 calls/42k/40.3s（live PASS）；真 bug 对照（paragraph-origin）eikonal 51/58/89.9k/153.2s vs DSH 41/51/86.3k/~160.6s：墙钟 0.95×，tokens 1.04×、steps 1.24×；S2.4 推断 trial 100 steps/预算失败已 revert；未做预热 / 真窗人手 L3 |
| EM1 Eikonal 自己的标准模式：身份/路由/验收/自托管 | [2026-12-11-EM1-own-standard-mode.md](2026-12-11-EM1-own-standard-mode.md) | 完成（带偏差，2026-12-11） | 模式 prompt 四段/guardrails、`:repair` 9 工具（EM3 S2 起 10）、control 3/3；真 bug：eikonal 首跑失败（406k/96）、第二跑通过（160k/97，修好 `0109a3e7`）；DSH 96.7k/41 更省，见文件 §5 |
| EM2 产品标准模式（document-first） | [2026-12-11-EM2-product-standard-mode.md](2026-12-11-EM2-product-standard-mode.md) | 完成（带偏差，2026-12-12） | P0 `eikonal:document-context`（mode/rev/选区/块；真 bridge 9/0）；P1 `:document`（3 editor 工具 + 藏 bash/write/edit + 文档 prompt/persona，9/0）；P2 `paragraph-edit` 17/30.5k + undo 7/0；P3 `formula-append` 64/70.6k（修 command-failed）、`write-rewrite` 18/34.2k；P4 `cross-block-replace` 21/31.0k、`read-image` 5/22.4k、`reorder-list` 59/88.1k（修结构命令 undo 8/0）；对比 `:document` vs `:editor-act` 17/30.5k vs 34/53.9k。偏差：默认仍 is dev，自动切档 v1 不做，见 §5 |
| EM3 Live-first repair：把预算从探索/验证移到活 image | [2026-12-11-EM3-live-first-repair.md](2026-12-11-EM3-live-first-repair.md) | 完成（带偏差/负结果，2026-12-11） | S1 快照 + `repair-verify` + S4 worktree 缓存（40.9s→5.7s）；S3 bash 门默认关（开门 60 calls/314k/FAIL）；S5 隔离 clone 对照；S6 停手措辞改为「不能复现才停」+ max-steps 100→150；**最终 S6+S7：109 calls / 104 steps / 142.6k tokens / PASS+commit，DSH 77 / 62 / 106.2k**——能修好但仍约 1.3× tokens/1.7× steps，负结果收口。探针 32/0、18/0、9/0、9/0、29/0、18 项，见 §5 |
| SD1 自开发回合安全：turn prompt 不执行工作树脚本、pin 可见 | [2026-12-11-SD1-self-dev-turn-safety.md](2026-12-11-SD1-self-dev-turn-safety.md) | 完成（2026-12-11） | prompt 直接读租约/pins，不再执行工作树脚本；改脚本后 `script changed (not run)`、`HACKED` 0 次；探针 10/0；`make pin` 写 eikonal `36b3a56d` / clim `23ad686` / harness `ca3d10c`，见文件 §5 |
| RK1 段落复用键补 placement 维度，复用/重录像素等价 | [2026-12-11-RK1-record-reuse-placement-key.md](2026-12-11-RK1-record-reuse-placement-key.md) | 完成（2026-12-11） | 记录键改成 `(内容键 放置键)`，放置键是每行 box-x 快照；组宽 600→580 后 `recorded=38 reused=0`，全量重录 491 条记录逐项一致；增量 50 字仍 `recorded=1 reused=40`；探针 9/0，见文件 §5 |
| EA1 editor-act 的副作用：破坏性命令 checkpoint、settle、restore | [2026-12-11-EA1-editor-act-reversibility.md](2026-12-11-EA1-editor-act-reversibility.md) | 完成（2026-12-11） | `revert-buffer` 前写 `<state>/buffer-checkpoints` 0600 checkpoint（写失败拒绝命令）；settle 连 2 次签名相同才返回并报 `:settled/:polls/:settled-ms`；restore 把 typed 正文换回 before 或报 `:left-text`；探针 11/0，见文件 §5 |
| EV1 finish 证据落盘：截图新鲜度、scene 身份、commit trailer | [2026-12-11-EV1-finish-evidence-artifact.md](2026-12-11-EV1-finish-evidence-artifact.md) | 完成（2026-12-11） | finish 通过写 `.git/eikonal-evidence/<turn>.json`（0600）；截图要本回合内、sha256 与 sidecar 一致、scene image id 一致；旧图/改图/别的窗口都 `NOT ACCEPTED`；`finish-check --evidence/--audit` 生成/核对 trailer；探针 9/0，见文件 §5 |
| VR1 verifier 只读 git + 在父提交跑探针 | [2026-12-11-VR1-verifier-independent-recheck.md](2026-12-11-VR1-verifier-independent-recheck.md) | 完成（S1/S2/S3） | `lisp-inspect {op:"git",query:...}` 只读白名单；`run-probe {rev:...}` 在状态目录建 worktree，父提交 4ee721c3 exit 1（40.9s 冷构建）、HEAD exit 0；探针 9/0；真实 verify-run `a75590b6...` 得 **`VERDICT: PASS`**（父红/HEAD 绿），见文件 §5 |
| MM1 多模态准入与 A/B 可信度（`../eikonal.harness`） | [2026-12-11-MM1-multimodal-admission-and-ab.md](2026-12-11-MM1-multimodal-admission-and-ab.md) | 完成（S1/S2/S3；2 条图像 A/B 实跑） | IHDR bit depth 真读，16-bit/GIF/metadata 统一 `attachment-write-failed` + 模型可读原因；真实 PNG → Messages tool_result wire fixture；A/B `command` 真实 exit、`tool_used`、`files_base64`、`AB-META`、2 条图像任务；实跑 2/2 两边（报告/原始结果已入库），并修了 `DSH_HOME` 导致 read_image chmod EROFS 的环境问题；harness 21 个测试 system 全绿，见文件 §5 |
| DR1 文档与跨仓对账 | [2026-12-11-DR1-docs-and-cross-repo-reconcile.md](2026-12-11-DR1-docs-and-cross-repo-reconcile.md) | 完成（2026-12-11） | 工具数统一 22，`check-action-space-lists` 改成组合断言并转绿；CG5 §3/status/package-index/clim-fork/eval README 对账；公式消息用 `DOCUMENT-RENDERED-TEXT`（探针 4/0）；新增 `dev/move-system.sh` 并演练，见文件 §5 |
| UP1 表格单元格里的上/下循环：候选行按屏幕几何与方向判重 | [2026-12-11-UP1-table-cell-up-down.md](2026-12-11-UP1-table-cell-up-down.md) | 完成（2026-12-11） | 探针 14 项 0 失败（红前 2 失败）；合成表格没造出「同一屏幕格」，活窗口 `steps:true` 未跑，见文件 §6 遗留 |
| CG5 段落级跨帧增量记录：普通段落一条 output record，key 不变则复用，编辑只重录受影响段落 | [2026-12-CG5-paragraph-incremental.md](2026-12-CG5-paragraph-incremental.md) | 完成（带偏差，2026-12-11） | `check-record-incremental` 8/0：首帧 26 段，连打 50 字后 recorded=1/reused=25；`check-surface-accept` 10/0；MND scroll p95 27ms、735KB scroll p95 28ms；跨页 recorded 0/reused 26；真实 SDL 窗口滚动通过，tree document 注入 50 个 `:TEXTINPUT` 得到 revision 49；presentation 活窗口点击未做 |
| CG3 CLIM 单一显示真相：document surface 全量走 output record，删 scene 与运行时切换 | [2026-12-CG3-clim-single-truth.md](2026-12-CG3-clim-single-truth.md) | 完成（带偏差，2026-12-10） | CG3.0/3.2/3.5 完成：装饰盒类型化、record-only、scene/cutoff/变量删除；retained record 原型回退，跨帧增量与独立 overlay pane 未做；实测见文件 §9 |
| SK1 Sketch 演示动画对象：把 sketch 的 API 移植成 CLIM 绘制，文档里放行内对象 | [2026-12-SK1-sketch-animation.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | 新系统 `eikonal.sketch`（只依赖 CLIM）+ `.eikon` 的 `sketch-object`：惰性、显式 run、逐帧只重画对象矩形；鼠标走新的行内对象协议 + 指针捕获，键盘走 view-state 焦点 + 会话命令表 provider（`C-x`/`M-x` 归编辑器、`C-c`/`C-g` 归 sketch、Esc 退出）。实测核心 `make test` 383/0，sketch 套件 48/0；eikon `check-sketch` 30/0。详见文末「结果」 |
| CM3 光标缝隙模型：位置/几何/移动/编辑一次归一，删对象侧别与扁平/路径两套几何 | [2026-12-CM3-caret-gap-model.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | T1 位置代数、T2 内容行/停靠几何（旧几何已删）、T3 gap 移动/退格、T4 同容器嵌套 replace、T5 plain/rendered 投影；`make test` 383/0、`make smoke` 22/0，探针 10/0+8/0+7/0 |
| PF1.7 `.eikon` pagedata 的 zlib 压缩（PF1.2 尾部二进制段） | [2026-12-PF1.7-pagedata-zlib.md](../archive/2026-12-archive-batch7.tar.gz) | 已归档（batch7，2026-12-10） | 条目可带 `:compression :zlib`；写端 `:auto`（≥1 KiB 且省 ≥2%）；`check-page-pagedata` 26/0、`check-eikon-format` 42/0、`make test` 383/0 |
| CG2 CG1 补完：surface accept/焦点、聊天消息 cache、大文档 record、布局收尾 | [2026-12-CG2-clim-completion.md](../archive/2026-12-archive-batch6.tar.gz) | 完成（带偏差，2026-12-09） | CG2.1 完成；CG2.2/2.3 以实测带偏差；CG2.4 权限 presentation 完成、`%place-windows` 保留 |
| CG1 CLIM 根基回归：每个关注点一个可写真相（presentation/output-record/accept/pane）收进 `eikonal.clim` | [2026-12-CG1-clim-foundation.md](../archive/2026-12-archive-batch5.tar.gz) | 完成（带偏差，2026-12-09） | CG1.0–1.7 全部结项；偏差逐片写在包内文件 |
| EX5 输出层归一：`eikonal.export` 收进 core | [2026-12-EX5-export-into-core.md](../archive/2026-12-archive-batch5.tar.gz) | done（2026-12-09） | `code/export/` 内部输出层；四个系统名与 API 不变，旧仓退役 |

CG1（2026-12-09 结项，带偏差）把 CLIM 重新作为 GUI 根基：迷你缓冲走 `accept`、
对话框走 `accepting-values`/`menu-choose`/`notify`、document/chat 走 output record、
点击走 presentation translator、布局/滚动条/任务按钮用 CLIM layout protocol 与
gadget，`esclados` 收编为单系统 `eikonal.clim.esa`。已知缺口在包内逐片列明：
拖拽 translator、surface 上的 CLIM `accept`、焦点 input context 未独立验证，
自研 `presentation-accept` 保留，`%place-windows` 保留为 manual rack 的 placement
adapter。**CG2 已补 surface accept/焦点、删 `presentation-accept`；拖拽 translator
与 `%place-windows` 仍保留**（见 [batch6](../archive/2026-12-archive-batch6.tar.gz)）。
面向读者的摘要见 [../clim-foundation.md](../clim-foundation.md)。

CG4 直接承接 CG3 §9.3 的偏差，已于 2026-12-10 完成并随
[batch8](../archive/2026-12-archive-batch8.tar.gz) 归档：CG4.0 基线收口、CG4.1
页窗口 retained content、CG4.2 光标/选区记录独立、CG4.3 overlay adapter、CG4.4
manual rack 正式例外、CG4.5 字体多级链、CG4.6 收口。偏差（50 字 ≤2 块、独立
overlay pane、图片仿射/device recording/拖拽）见包内文件 §9。

IS1 / NL1 / TF1 / SM2（2026-12-08 完成）已随 batch4 归档：IS1 image 自开发闭环
（真实窗口工具回合 43/0）、NL1 原生 `.ebib`（2.0.0 / API 14）、TF1 字体接进主题
（`check-theme-fonts` 26/0）、SM2 M-x 选择器延迟（show p95 4 ms）。当时的切片、
证据与遗留见包内 `2026-12-*` 文件与 [../archive/README.md](../archive/README.md)；
引用结论以原文「结果」一节为准。

2026-12-07 检查器清理（CK1）后，旧任务文件里出现的 `make docs` / `make style`
/ `make error-policy` / `make manifest-check` / `make release-check` 都是**当时的
记录**；这些命令与脚本已删除，不要照跑。当前只保留 `make test` / `make test-fast`
/ `make smoke` 与 `dev/probes/`（见 [../no-gates.md](../no-gates.md) §7）。

下一项新工作仍先在本目录建任务文件、登记队列再开窗（规则见 §0）。D/V/RF1 与
CG1/EX5 的窗口都已归档；引用它们时先解包
[batch4](../archive/2026-12-archive-batch4.tar.gz) 或
[batch5](../archive/2026-12-archive-batch5.tar.gz)。

GP2（2026-12-08 完成，随 batch4 归档）是光标/移动复查（CM1 后续）时的包绑定
审计结果：`EIKONAL.EDITOR.BASE` 曾导出 123 个三态全无的兼容壳（GP1.1 后搬到
surface/platform/chat 的定义），`eikonal.editor.api` 一度把 `EVAL-FORM` /
`EVAL-RESULT-*` 当作已绑定导入。清理后 BASE missing 123 → 0，保留 26 个设计符；
新增 `dev/probes/check-package-bindings.lisp`（严格模式 0 missing）。

CM2（2026-12-08 完成，随 batch4 归档）接手 CM1 之后剩下的光标模型问题：位置真相
仍是 `view-state-caret`，buffer 的 `document point` 是它的投影。CM2 把 surface 上下文
的 point 直写收进 session/apply 写入点，新增 `check-caret-point`（caret 行 == point
行，严格模式 surface 直写 0）；再给公式补 C-k 清格 / 段落先退出公式的
`INLINE-OBJECT-KILL` / `-PARAGRAPH` 协议（模型 24/0、真实 `.eikon` surface 33/0）。

EX5（2026-12-09 结项，随 batch5 归档）：`eikonal.export` 按 core 内部输出层收进
`code/export/`，保留 `eikonal.export` / `eikonal.export/latex` /
`eikonal.export/tests` / `eikonal.export/latex/tests` 四个系统名与懒加载、API 不变，
不注册第七个包；旧同级 checkout 已打 tag/bundle 并退役。`eikonal.eikon` 的 LaTeX
fallback 去重仍另开一刀（EX5.5，不在原任务内）。详见包内
`2026-12-EX5-export-into-core.md`。

**共同不做**：远程/MCP 接入、完整 REPL/交互式 debugger、in-image 回滚（理由见
各文 §2；架构口径见 [../architecture.md](../architecture.md) §1.2 与
[../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz) §1.8）。

路线图本身（唯一验收场景、原则、波次与依赖）见 [../roadmap.md](../roadmap.md)；
每条线的现状/条目/判据只在对应任务文件里维护。

### 1.1 窗口规则

- 一次只开一个改 `document-position` 的窗口（UD1 Stage 1 已归档，约束留给后续路径改动）。
- 每个窗口只改自己拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。
- `make test` 绿后直接提交，不等人看 diff；验收靠人试用窗口（见
  [2026-11-platform-roadmap.md](../archive/2026-11-archive-batch5.tar.gz) §P4）。
  需要窗口栈的改动跑 `make smoke` 或在活镜像里试。
- 完成的任务移进 [../archive/](../archive/README.md)，更新 archive 索引，并从本文件
  §1 队列与 [../README.md](../README.md) 的当前任务段移除。

## 2. 已归档（只读引用）

完整索引（每份文档的「当时是什么 / 归档原因 / 现行替代」）在
[../archive/README.md](../archive/README.md)。2026-11-14～11-25 的 EP1/RP1/GS1/ST1/
LV1/Q1、DI1/TD1/ER1、GB1/PB1 已打进
[../archive/2026-11-archive-batch3.tar.gz](../archive/2026-11-archive-batch3.tar.gz)；
LM1、UD1、WB1 仍可读；Q1 报告、DS1/CL1、W1–W4、LP1 等在包内。2026-12-04 的
B/C/E/F/G/H/I 七份任务文件与 B5 supervisor 审计打进
[../archive/2026-12-archive-batch2.tar.gz](../archive/2026-12-archive-batch2.tar.gz)；
E4 系统合并审计与 H2–H4 决策记录作为决定记录留在 archive 下可读。

2026-12-08 的 batch4 共收 28 份 completed 文件（22 份原批 + GP2/CM2/IS1/NL1/
TF1/SM2 追加，[../archive/2026-12-archive-batch4.tar.gz](../archive/2026-12-archive-batch4.tar.gz)）；
2026-12-09 的 batch5 收 CG1/EX5 两份（[../archive/2026-12-archive-batch5.tar.gz](../archive/2026-12-archive-batch5.tar.gz)）；
batch6 收 CG2 一份（[../archive/2026-12-archive-batch6.tar.gz](../archive/2026-12-archive-batch6.tar.gz)）。
本目录现在有 CG3/CG5 历史文件、UP1 完成文件，2026-12-11 的 SD1、RK1、EA1、DR1、EV1、VR1、MM1
（完成，外部运行项见各页 §5）任务文件，以及这份 README。

归档文档只读：引用结论时以原文的「结果」一节为准，当前事实以
[../status.md](../status.md) 为准。

## 3. 归档

已完成任务统一在 [../archive/](../archive/README.md)；2026-11 之前的任务文档打包在
`../archive/2026-11-archive-docs.tar.gz`，2026-11-14～11-25 的旧窗口打包在
`../archive/2026-11-archive-batch3.tar.gz`（解包后文件名不变）。2026-12-04 的
B/C/E/F/G/H/I 与 B5 审计打包在 `../archive/2026-12-archive-batch2.tar.gz`；
E4/H2–H4 两份决定记录与其它 2026-12 任务分开，打进 archive/2026-12-archive-decisions.tar.gz。
2026-12-08 的 22 份 completed 任务打包在
`../archive/2026-12-archive-batch4.tar.gz`（包内文件名加 `2026-12-` 前缀）；同日两份
审查报告打包在 `../archive/2026-12-archive-reviews.tar.gz`。2026-12-09 的 CG1/EX5
打包在 `../archive/2026-12-archive-batch5.tar.gz`；同日 CG2 打包在
`../archive/2026-12-archive-batch6.tar.gz`（包内文件名加 `2026-12-` 前缀）；
2026-12-10 的 PA1/CG4 打包在
`../archive/2026-12-archive-batch8.tar.gz`（包内文件名保持 `2026-12-` 前缀）。

# dev/probes — 手动探针（不是回归测试）

GT1（2026-11-30）拆门禁时，这些工具从 `dev/` 与 `dev/audits/` 挪到这里：按需跑，
不进 `make test`，失败也不阻断任何自动流程。

| 工具 | 用途 |
| --- | --- |
| `run-all.sh` | 批量跑稳定的离屏探针（名单以 run-all.sh 为准，可传名字过滤）；不是门禁 |
| `check-doc-links.py` | 当前文档的相对 Markdown 链接是否指向存在文件；`tasks/...md` 是否已失效（含 `dev/**/*.md`；CHANGELOG 只查链接；归档/历史包不扫；按需跑，不是门禁） |
| `check-caret-escape.lisp` | 光标脱困：连按 ↑ 每一步 y 严格变小、↓ 严格变大，连按 →/← 位置单调；fixture 含引用块、代码卡片、嵌套列表/引用、表格（189 个停点；修后 3/0） |
| `check-caret-spelling.lisp` | 光标格身份（2026-12-11）：同一个文档缝隙的两种拼法 `(i,len)` / `(i+1,0)` 是否存成同一个 state、画在同一个屏幕格；左/右键从两种拼法出发到同一个地方（5 项；2026-12-11 修后全绿，见 [ledger](../../documentation/archive/2026-12-archive-batch16.tar.gz)（归档 batch16）） |
| `check-caret-cell-involution.lisp` | 光标格互逆：右键走一遍再左键走回逐状态相同、上下一步再下一步回到原状态、同一屏幕格只有一个 state（按 scroll 归一 y；修后 4/0） |
| `check-buffer-modified.lisp` | 改动标记的语义与成本（2026-12-13）：刚保存/编辑/撤销回保存点/重做/整块替换；200 次 `buffer-modified-p` <100ms（旧实现 4000 行 ~20ms/次，状态条每键都问，光标快速移动卡顿） |
| `check-block-fold-cost.lisp` | 无折叠时 `BLOCK-FOLD-RANGES` 不做整篇扫描（2026-12-13）：20k 节点 1000 次 <100ms（旧 472ms）；有折叠时仍返回隐藏区间（2 项） |
| `check-bug-ticket.lisp` | BL1 自开发闭环的工单（2026-12-13）：开票/落盘/round-trip、现场不被空抓拍抹掉、列表按 updated-at 从新到旧、坏文件跳过、状态只能往前、ledger 渲染与同名不覆盖、票号路径穿越（31 项；纯层，状态目录指到临时目录） |
| `check-ungrafted-refresh.lisp` | 未 graft 的文档窗格不整块重画（2026-12-13）：离屏 editor frame 的聊天转录窗格摘掉父级后，`document-surface-refresh` 答 `:PANE` 不报错、overlay 的 `:FORCE-P` 重画也不报错；恢复父级后重新 grafted（7 项；旧代码 1 红）。现场是 22:12 那条 `Sheet ... is not grafted` 的 crash log |
| `check-frame-geometry.lisp` | GUI 帧几何/重绘所有权（2026-12-11）：裸 `layout-frame` 不再把顶层 sheet 撑到首选尺寸、scene 有 `:frame` 几何、paint-trace 记下最后落笔者、worker 线程的 refresh 被排到 frame 线程（11 项；父提交上第 1/3 类红） |
| `check-placement-writers.lisp` | CG4.4 静态事实：`setf sheet-transformation` 只允许出现在 windows-layout.lisp（其余是手摆窗格扩散） |
| `check-rd1-refresh.lisp` | RD1.0 刷新合并：10 连击 = 2 次整块刷新、欠帧标志清掉 |
| `check-rd1-scene.lisp` | RD1.1 retained scene：曝光/滚动/命中/刷新（10 项；依赖 `eikonal.editor.platform::%copy-frame-mirror`） |
| `check-rd1-formula.lisp` | RD1.3 公式连打/连删：layout/refresh p50/p95（判据 refresh p95 ≤30ms；当前红是因为整页复用开关临时 NIL，见 ledger） |
| `check-surface-accept.lisp` | CG2.1：真实 SDL 点击块 presentation 满足 CLIM `accept`、text 不满足、C-g 取消、焦点留在接受流、M-x 节点参数返回块节点（10 项） |
| `check-status-permission.lisp` | CG2.4：状态栏权限盾牌记成 `AI-STATUS-PERMISSION` presentation（类型/包围盒/点击命令；5 项） |
| `check-chat-append-cost.lisp` | CG2.2 基线：50/200 条消息时追加一条的 total/layout/clear/record/replay 与 history 记录数 |
| `check-large-doc-record.lisp` | CG2.3：735KB 文档 record vs scene 的整块刷新/滚动 p50/p95 |
| `check-overlay-adapter.lisp` | CG4.3：浮层 adapter 每次刷新都画、不往 history 加记录（记录数不变） |
| `check-font-fallback.lisp` | CG4.5：多级字体回退链（zpb 多文件、FreeType CJK/符号/emoji 顺序、emoji 只追加、profile 记录） |
| `check-paragraph-record-origin.lisp` | 气泡文字贴左的回归（2026-12-11）：给普通文档一个右对齐段落样式，断言右对齐文字不在内容原点、段落记录原点在行首、复用路径同样；左对齐对照仍在原点。父 `a32e77b0` 7 项 4 红（min-x=60、record-x=15），HEAD 7/0（min-x=291、record-x=97） |
| `check-record-incremental.lisp` | CG5：段落级增量记录——首帧录多段，连打 50 字后只重录 ≤2 段、其余复用 |
| `check-repaint-idempotence.lisp` | CG4.1：页内滚动不换 history、记录数不增长、连续两次 replay 像素一致（PPM 正文比对） |
| `check-status-line.lisp` | 底部状态栏：光标下移后 info 窗格确实重画成 `L2`（上下命令抑制整帧重画，见 `COMMAND-INHIBITS-FRAME-REDISPLAY-P`）、`CHATS-BUFFER-P` 对 NIL 不记错误、状态栏单次重画 p95 |
| `check-clim-capabilities.lisp` | 离屏 raster 设备的尺寸/scale/裁剪/文字旋转等能力 |
| `probe-viewport.lisp` | 打印离屏画布 stream 的 viewport 与父 sheet |
| `check-structure.lisp` | eikonal 自己的依赖闭包（不含 harness 全量伞） |
| `check-package-archive.lisp` | 从 `dev/build-package-archive.sh` 的 archive 安装每个包 |
| `check-package-repos.sh` | 逐个跑同级包 checkout 的 `make test` |
| `check-smex-core.lisp` | core smex 的候选/匹配/排序/持久化与状态目录（SM1） |
| `check-smex-provider.lisp` | 真实 M-x 的 provider 接管/摘除、核心回落与两 frame 独立（SM1） |
| `check-agent-session.lisp` | AS1：eval session 的 package 跨调用保留、跨对话隔离、batch 内 `in-package`、reset 标记、transcript 与 eval-log 对账、bridge 下 `lisp-state`（16 项） |
| `check-session-owned.lisp` | P0：同一 DSH 会话被活着的 writer 占着时，chat backend 拒绝续会话、不改写 `BACKEND-SESSION`、不建新 agent；释放后按原 id 续上（6 项；两个 backend 模拟两个活进程） |
| `check-merged-approval.lisp` | 合并工具（`lisp-load` / `lisp-source`）的审批按原工具名走：load-file 免审不弹面板、compile/replace-form 带 grant、面板显示 op（13 项） |
| `check-verification-approval.lisp` | `run-test` / `run-audit` / `lisp-build` 免逐次审批：trusted 的 child/image 都 `:allow`（source `:routine`），guarded 仍问，动作空间外仍 deny（11 项） |
| `check-approval-surface.lisp` | runtime-dev 全部 21 个工具逐个走 gate + answerer：没有任何工具把审批送到界面（lisp-build 曾是最后一个）；同时和 `+ACTION-SPACE-*` 对账覆盖/隐藏名单（23 项） |
| `check-eval-session-key.lisp` | 窗口里 lisp-eval / eval 的 `:session-id` 透传：backend 记 agent → chat session，键是 `chat:<chat-id>`；含 lisp-eval 与 eval 的真实 execute、lisp-eval 省略 op 时的默认（10 项） |
| `check-block-move-undo-live.lisp` | block-move-down 必须进 session 撤销栈：离屏 frame 打开两行列表，移动后 rev 1、一次 undo 回到原顺序（rev 2）、redo 再换回（rev 3）；再降一级标题并 undo 回 level 1；父行为 undo 无效（8 项） |
| `check-document-undo-live.lisp` | EM2 P2：离屏 frame 打开 `.eikon`，`editor-edit-in-frame` 做 `lazy→sleepy`（revision 0→1），用户命令 `undo` 一次回到 lazy（rev 2），`redo` 回到 sleepy（rev 3）——一个编辑一个 undo 步、旧文本可恢复（7 项） |
| `check-document-context-live.lisp` | EM2 P0/P1 live：离屏 frame 打开 `.eikon`，真 bridge 下 `editor-current-page`/`:selection`/`:node-at-point` 返回 page+revision+选区+光标块（SDL `C-space right right` 设选区）；`:document` 实际注册 editor/editor-act/editor-present，bash/write/edit/lisp-eval 不可见（9 项） |
| `check-document-mode.lisp` | EM2 P1：`:document` 动作空间——平台 allow 集只有 editor/editor-present/editor-act，bash/write/edit/apply_patch 从可见面藏掉，read/grep/glob 仍留；模式 prompt 是文档事务/revision/undo/save，不再有 Route by question type，persona 不是 Lisp master（9 项） |
| `check-document-context.lisp` | EM2 P0：当前文档页上下文——`.md`/`.eikon`/tree document 标 `[document]` 或 `[source]`、revision、未保存、选区两端、光标块（换行压平、80 字符截断）、600 字符上限；`.lisp` 不装配（10 项） |
| `check-mode-prompt.lisp` | EM1 S1/S2 + EM3 S1：模式 prompt 四段（身份/路由/验收/自托管）在 agent 作用域遮蔽全局 `DeepSeek Harness` 身份、各段只出现一次且顺序正确；`:repair` 加停手规则、裁掉 `lisp-build` / `eval`、允许 `repair-verify`；`eikonal:runtime-snapshot` 段有 last probe/长度上限；instrumentation guardrails、stop-rule 措辞与硬预算（32 项） |
| `check-probe-cache.lisp` | EM3 S4：`run-probe {rev}` 的父提交 worktree 按 SHA 复用——第一次 `reused NIL`（冷建），第二次 `reused T` 且更快（实测 40,985ms → 5,709ms）；`prune:true` 清掉缓存后目录与 `git worktree list` 都不再出现（9 项） |
| `run-turn` usage rows | 不是独立探针；`EM1_REASONING_EFFORT` 可覆盖 agent 的 reasoning effort，结果 JSON 带 `usage-rows/usage-totals`（2026-12-12） |
| `check-prompt-budget.lisp` | 打印 `:repair` 每步 system prompt 字符数、工具数、每个工具 schema 字符数（2026-12-12：prompt 9,590 / 31 tools / 32,692 schema chars） |
| `check-repair-read-gate.lisp` | EM3 S8：`:repair` 下 `.lisp/.asd/.lsp` 的 `read` 必须有 offset+limit 且 limit≤200；日志/页面/图片不受限；门默认关（11 项）。实测开门把一个 109-call 跑成 156 calls/394k，默认关 |
| `check-repair-bash-gate.lisp` | EM3 S3：`:repair` 的 bash 巡检门分类器——git/make/sbcl 探针/`cd` 前缀/管道过滤放行，cat/ls/sed/head/tail/grep/find/wc/awk 及 `cd … && cat …`、`;` 串联拒绝（29 项）。门默认关，`EIKONAL_REPAIR_BASH_GATE=1` 打开；实测开门 60 calls 但 314k tokens、未修好 |
| `check-repair-verify.lisp` | EM3 S2：`repair-verify` 真跑快探针（HEAD/父提交/回归的编排）、探针判定与失败行有界；`%git-common-directory` 在主 checkout 与链接工作树都指向同一个 `.git`，finish 证据目录不再假设 `.git` 是目录；TESTS 失败时带失败名（18 项） |
| `check-action-space-lists.lisp` | 七档 allow-list 计数 2/3/13/22/7/10/3、`editor-present` 在所有档位可见、lite ⊂ runtime-dev、repair 组合（18 项）；钉住 2026-12-05 的 `editor-present` 死工具回归 |
| `check-source-forms.lisp` | SF1：注释/字符串/`#| |#`/`#;`/`#+` 的 source index、整块替换、dry-run、revision CAS、undo、未打开文件、未读完 form（25 项） |
| `check-session-persist.lisp` | SP1：两个 SBCL 进程的 session 快照/读回、dry-run 与 `:replay-of`、坏文件 `.corrupt`、0600、socket eval-log `:session`（3+14 项） |
| `check-image-repro.lisp` | IM2：checkpoint 配方 + 新进程按配方重建、child `:replay-session`、core+replay 拒绝、child 类隔离、`:truncated`（15 项） |
| `check-image-transaction.lisp` | IS1.0–IS1.5：change 记录 / code-generation / verified-generation / 单 reader（`doc:` 昵称）/ eval 字面 load / revert inverse / `EIKONAL_DEV_ROOTS`（80 项） |
| `check-image-self-dev.lisp` | IS1.6 headless 自开发闭环：load → checkpoint → load replaced form → run-test → revert-last-turn（43 项；真实窗口半场未跑，见任务文件） |
| `check-headless-image-tools.lisp` | IMG-05：无编辑器桥时 image 工具（lisp-eval/state/stale/generation/read-file/run-test）真的能调用，以及 read-file/snapshot 的路径边界（36 项；`make headless-image-tools`） |
| `runtime-recovery-poison.lisp` / `runtime-recovery-check.lisp` | 一次性进程把 image 弄坏，再验证新进程能恢复 |
| `check-cursor-motion.lisp` | 光标移动一致性：块内 C-a/C-e/C-k/复制、方向键/词、dired `:entry`、chats `:heading`、表格行列（39 项；离屏 frame；2026-12-11 修好旧 API，39/0） |
| `check-paint-concurrency.lisp` | 4 个 worker 并发刷新 + 主线程移动光标：无异常、damage 队列清空、content history 0 条 caret、decoration 层一条（7 项） |
| `check-caret-records.lisp` | 光标层结构（CG6.3）：content history 0 条 caret/selection、decoration 层恰好一条 `:caret`、无 NIL 子记录（16 项） |
| `check-caret-roles.lisp` | FM1.7.4 + CG6.3：decoration role——活动分窗 `:caret` 一条、休眠分窗 `:caret-inactive` 一条、预览事务 `:preview-caret`（回滚恢复）、IME 锚点只在活动窗格（13 项；分窗 editor frame） |
| `check-caret-point.lisp` | UC1.3 契约：扫 GUI 直接写 point 的站点（surface 直写必须 0）+ 真实 buffer surface 上 caret == session cursor；负控制：直接挪 buffer point 不影响 GUI caret（17 项，2026-12-12 全绿） |
| `check-selection-single-truth.lisp` | UC1.4：cursor 的 anchor/selection-active-p/goal 唯一；view-state/pane/site 的 mark/selection 都是投影；document-site 可写代理、set-mark/exchange/pop-mark；GUI set-mark/复制/删除/undo/滚动 goal（40 项；**40/0**） |
| `check-child-focus-routing.lisp` | UC1.5：表格 Tab/Shift-Tab 走 `document-surface-focus-move`；公式方向键走 `navigable-focus-move (:token)`；只读可移动/选择、拒绝编辑（16 项；**16/0**） |
| `check-cursor-damage.lisp` | UC1.7：caret 移动的 dirty 由 `cursor-delta`/`damage-between` 产；旧/新矩形覆盖、selection 角色、滚动前后覆盖、incremental 路径（11 项；**11/0**） |
| `check-document-content-truth.lisp` | UC1.0 内容权威源按 backend：`:BUFFER` 节点树/投影跟随、`:TREE` 节点与 text index、`:BUILDER` 拒绝写、layout cache 自己的键、annotation 平移、object identity（31 项；UC1.1 后 31/0 绿：命令事务内 text index 按 revision+edit-epoch、buffer 的 decorations 是唯一 annotation 存储、chat 投影带 :builder provenance） |
| `check-cursor-single-truth.lisp` | UC1.0 指针/选区唯一性：`document-cursor`/`text-cursor` 类身份、GUI `current-cursor` == session cursor、view-state 无 `%selection`/`%mark`/`%caret-cache`、cursor 的 selection/goal、`document-focus-view`、`navigable-hit-test`（20 项；UC1.4/1.6 后 **20/0**） |
| `check-pointer-coverage.lisp` | UC1.0 指针可达性：空/单 run/换行/inline object/block/table/只读树的全 gap 解析、前后走、clamp、session-set-caret、根尾、table enter/exit/身份、只读 mode、formula token 身份/退出（73 项；UC1.5 后 **73/0**） |
| `check-projection-total.lisp` | UC1.6 投影完整性：`document-focus-view` 存在性 + 每个 gap 的几何/命中可逆（按几何比较）/selection 矩形/ensure-visible（7 项；**7/0**） |
| `check-view-pointer.lisp` | UC1.3：同一 buffer 两个窗格各一个 live cursor、A→B→A 位置/身份恢复、后台 buffer 无 surface 仍可编辑（8 项，2026-12-12 全绿） |
| `check-cursor-reads.py` | UC1 读点棘轮：`edit:point`/`edit:site`/`preferred-column` 的 caret 读点，按 `gui-caret`/`gui-fallback`/`headless`/`cursor-adapter` 分类；当前 65（gui 49、`gui-caret` 0；document-site 适配器 10），`--strict`/`--target gui-caret` 都通过 |
| `check-caret-trailing-space.lisp` | 行尾空白的停靠几何：真实 surface 上连打空格，光标每格右移（行尾空白自成一段 / 整行只有空白两种行形态；4 项） |
| `check-caret-line-start.lisp` | 光标格的位置规则：行首踩住第一个字、行中间踩住右边的字、行尾给方块，且「词盒/空格盒」共享的边界上要踩住右边那个字（3 行 × 4 条 = 13 项） |
| `check-chat-caret-repaint.lisp` | 对话区光标：右移再左移往返像素一样（无残影）、换焦点后窗格无旧光标、从对话区唤起编辑面板焦点仍在对话区且上键能移动、从输入框唤起仍把字交回编辑区（8 条 / 14 项；离屏 frame + mirror 像素） |
| `check-chat-transcript-up-motion.lisp` | 对话记录上键：合成的记录（行内代码 + 围栏代码块）里对每一行两侧按上键都必须离开本行、从末尾连按上键每一步都动、一路走到第一行（3 条；离屏 frame） |
| `check-chat-transcript-real-up.lisp` | 同一检查跑**用户真实会话**：`SESSION=~/.eikonal.d/chats/...sexp`（默认取最新），675 行逐行扫 + 连按 400 次上键（2 条；修前 202 处死点、修后 0 处，见 CHANGELOG 2026-12-11） |
| `check-ui-state.lisp` | `editor {op:"state"}` 与 `editor-act {op:"input"}`：离屏 frame 上快照报焦点/对话区 caret+屏幕坐标/窗口/聊天状态；真实 SDL `:TEXTINPUT` 让输入框收到 "hello"；真实 SDL `left` 让输入框光标从 0 移到 4、`steps:true` 逐步记录屏幕轨迹（13 项） |
| `check-minibuffer-accept.lisp` | CG1.0：`accept 'integer` 在扩展输入流上可用、迷你缓冲本地 `handle-empty-input` 宏可展开/不再引用 `CLIMI::`、CLIM 公共封装 external（16 项） |
| `check-clim-internals.lisp` | CG1：应用源码（`code/`、`esclados/`）不再出现 `EIKONAL.CLIM.INTERNALS::` 或 `climi::`（1 项；源码扫描） |
| `check-rack-enabled.lisp` | CG1.6：hrack 的 disabled child 不占空间（100→50→100），enabled 变化使父级缓存失效（4 项；离屏 frame） |
| `check-clipping-slot.lisp` | CG1.6：公共 clipping-slot-pane（min-width 0、自然宽、disabled child 不参与；3 项） |
| `check-typeset-block-record.lisp` | CG1.3：块级 output record（bbox/replay/offset/region、`add-typeset-block-record`、unique-id/cache-value；10 项） |
| `check-block-record-pane.lisp` | CG1.3：块记录挂到真实 editor pane 的 output history（记录数、parent、遍历、replay 调 painter、删除；8 项） |
| `check-block-record-display.lisp` | CG1.3：默认开启的块记录（嵌套 content record 递归、block path unique-id、≥5 元组 cache-value、截图；5 项） |
| `check-records-replay.lisp` | CG1.3：opt-in 整树 record replay（history 非空、与 scene 截图 AE≤3000；3 项） |
| `check-progress-bar.lisp` | CG1.6：`progress-bar-pane` gadget（value/range、fraction 夹取、space requirement；5 项） |
| `check-task-bar-progress.lisp` | CG1.6：任务条待办完成度 → progress-bar fraction（1/4、无待办、超界夹 1；3 项） |
| `check-thin-scroll-bar.lisp` | CG1.6：`thin-scroll-bar-pane` gadget（6px 厚度、水平/竖直；3 项） |
| `check-icon-button.lisp` | CG1.6：`icon-button-pane` gadget（push-button 子类、icon/icon-size、方形空间；4 项） |
| `check-updating-output.lisp` | CG1.3：CLIM `updating-output` 缓存语义（cache 不变 body 不重跑、变化重跑；3 项） |
| `check-esa-umbrella.lisp` | CG1.7：伞系统 `eikonal.clim.esa` 与 12 模块全部注册/加载（13 项） |
| `check-esa-deps.lisp` | CG1.7：13 个 ESA 系统只依赖 `eikonal.clim*`，不反向依赖 domain 系统（2 项） |
| `check-command-accept.lisp` | CG1.1：M-x 回落用 smex 候选 + `complete-input`（输入 Undo 返回命令、Escape、空 Return、历史排序、fuzzy `lsthm`→`list-themes`；8 项；离屏 frame + 合成按键） |
| `check-menu-filter.lisp` | CG1.2：`menu-choose :filter`/`:description`（谓词过滤、NIL 原样、两入口关键字；6 项） |
| `check-ask.lisp` | CG1.2：`ask`/`ask-fields`/`choose-one`/`choose-many` + `:timeout` + 校验 + 字段 `:view`/`:style`/主题选择（14 项） |
| `check-ask-async.lisp` | CG1.2：后台 `ask-async` 排到 frame 线程、超时撤销表单、随后仍可询问（4 项） |
| `check-av-pane.lisp` | CG1.2：嵌入式 `accept-values-pane` 非阻塞（display 返回、查询存在、frame 命令循环仍跑；5 项） |
| `check-ask-pane.lisp` | CG1.2：编辑器内的非阻塞 `ASK-PANE`（立即返回、命令循环、焦点切换/回退、OK 取值/回调、取消、超时、校验保持打开；11 项） |
| `check-ask-form.lisp` | FM3 F3.1：自绘表单字段模型——构造/文本编辑/布尔/字段切换（:field navigable+form-cursor）/校验/收集/取消（29 项；纯层） |
| `check-ask-form-pane.lisp` | FM3 F3.2–F3.4：自绘 ASK-PANE——三字段垂直布局/按钮几何、SDL Tab 与 TEXTINPUT 进字段、点击字段/OK、Enter 提交、Esc 取消、校验失败留在表单并聚焦错误字段、回调结果（18 项；离屏真 frame） |
| `check-chat-live.lisp` | CG1.4：实时窗格 `updating-output`（同内容重画 AE=0、内容变化重画 AE>0；5 项） |
| `check-font-cache-deferred-close.lisp` | 2026-12-13：`invalidate-port-font-cache` 晚一代关闭 loader——失效一次后字体仍能读 glyph，第二次才关（6 项；离屏 port） |
| `check-chat-transcript-records.lisp` | CG1.4：聊天转录 pane 默认 record path（history 非空、与 scene 截图 AE=0；4 项） |
| `check-event-queue.lisp` | CG1.5：frame 层次共享 top-level event queue（top/editor/minibuffer 同一 queue；3 项） |
| `check-composer-decoration-recursion.lisp` | 2026-12-13：装饰 pass 里移动任务条动作按钮会触发 `REPAINT-SHEET`；假 task-bar 下同区重复同步必须只画一轮（旧代码递归到栈爆）；3 项 |
| `check-task-bar-buttons.lisp` | CG1.6：任务条动作按钮是 composer 的 ICON-BUTTON-PANE 子窗格（3 个、父窗格/清空；6 项） |
| `check-pointer-input-context.lisp` | CG1.5：`CALL-WITH-POINTER-INPUT-CONTEXT` 只装 context/handler、不改 input-wait-test（4 项） |
| `check-block-click-translator.lisp` | CG1.5：块 presentation 左键 translator → 普通 document click（caret 0→10；4 项） |
| `check-small-doc-record-path.lisp` | CG1.3：≤6144 字文档默认 record path（history 33 vs 大文档 1；3 项） |
| `check-small-doc-click.lisp` | CG1.3：小文档默认 record path 下 point 点击仍工作（presentation 找到、caret 0→10；4 项） |
| `check-record-draws.lisp` | CG1.3：record 路径重新打开后画面与首次一致（AE=0）且非空白（3 项） |
| `check-document-scrollbar-gadget.lisp` | CG1.6：document surface 的滚动条是 6px thin gadget（启用/宽度/max/value 跟随滚动；5 项） |
| `check-split-layout.lisp` | CG1.6：manual-hrack 分窗，group 变换 0/361、surface 左右分开（4 项） |
| `check-multi-frame-focus.lisp` | FM1.3：两个离屏 editor frame，分别 focus-gained；只有 active frame 是 `:active`，另一个被标 `:inactive`；frame-exit 会从 registry 摘掉（10 项；不验真实 WM） |
| `check-os-focus.lisp` | FM1.3：`frame-focus-state` 可读可写；focus-gained/lost、minimize 状态与 port focus 恢复；`frame-accepts-key-p` 跟着状态走（16 项；离屏 frame；含 minimize/restore） |
| `check-external-document-map.lisp` | FM1.5：绕过 session 直接清空 document 后，提交钩子把休眠 session 的越界 caret 主动 clamp 到 0:0（2 项） |
| `check-resize-caret.lisp` | FM1.5：长行在 1120×910 缩到 640×480 后重排，caret rect / IME 锚点按新布局重算；换字体、主题字号后再算（11 项；离屏 frame） |
| `check-ui-scale-poll.lisp` | FM1.7.6：desktop-scale-factor 的 2s 缓存 + 5s 轮询 + 连续 2 次相同的防抖；`refresh-ui-scale` 只在稳定后应用（9 项；不依赖窗口） |
| `check-dormant-caret.lisp` | FM1.5：两个分窗共享 document；让休眠窗 caret 停在旧末尾，活动窗删字后读休眠 cursor，clamp 到新文档末尾（11 项；离屏 frame） |
| `check-split-pane-focus.lisp` | FM1.3 第一片：点额外分窗后 `editor-window`/`main-surface-current-pane`/`document-surface-focus-pane` 都换过去、只有它画活动光标、port focus 跟着走；再点旧窗格与 `C-x o` 都能翻回；关闭 active pane 后剩下的窗格接管焦点/port/光标（24 项；离屏 frame） |
| `check-rotate-window.lisp` | CG1.6：分窗方向 horizontal↔vertical 旋转，窗格 bbox 跟着改（6 项） |
| `check-window-close.lisp` | CG1.6：delete-window 删主窗格时提升 extra、delete-other 归 1（4 项） |
| `check-separator-drag.lisp` | CG1.6：分隔条 press/motion/release 直接驱动，聊天列 392→422（3 项） |
| `check-debugger-choice.lisp` | CG1.2：debugger restart 选择改 `choose-one`（标签/映射、默认索引 0；4 项） |
| `check-question-ask.lisp` | CG1.2：自由文本提问改 CLIM `ASK`（空答案返回 NIL NIL NIL；2 项） |
| `check-question-choice.lisp` | CG1.2：选择题改用 `choose-one`/`choose-many`（单选默认、多选推荐预选；3 项） |
| `check-question-focus.lisp` | FM1.2：问题框是 `:question` modal binding——单选/多选/自由文本、port focus、单层 binding、点行选择、局部重画、关闭恢复（42 项；离屏 frame） |
| `check-object-hit-test.lisp` | FM1.7.3：对象命中走 cursor/gap（顶层行内公式/块内 display 公式），盒只给几何；点文字仍走文本路径，拖过公式选中整个对象（11 项；离屏 frame） |
| `check-isearch-history-focus.lisp` | FM1.4：对话历史 C-s 也开 `:isearch` binding，port focus 在转录像格，Esc 关闭（7 项；离屏 frame） |
| `check-isearch-focus.lisp` | FM1.4：I-search 的 `:isearch` binding + preview cursor——合成 C-s "bet" RET 后 caret 到 beta、C-s "zzz" ESC 回 origin，binding/port focus 开关（12 项；离屏 frame） |
| `check-completion-pane-focus.lisp` | FM1.6：真实补全浮层（picker）走 list cursor——输入 "al" 开同步 list provider，index/cursor/overlay、非模态 port focus、C-n/C-p wrap、关闭（10 项；离屏 frame） |
| `check-completion-focus.lisp` | FM1.4：补全会话的 `items/index` 收进 `list-cursor`——构造/setf/空表 -1/重建/上下 wrap（11 项） |
| `check-smex-focus.lisp` | FM1.4：M-x 选中项是 list cursor（派生访问器）、候选重建按名字保选中、上下 wrap（11 项） |
| `check-mx-focus.lisp` | FM1.4：M-x 的 `:mx` modal binding——cursor 身份、port focus、单层、关闭恢复（10 项；离屏 frame） |
| `check-focus-port-writes.py` | FM1.6/FM4：`port-keyboard-input-focus` 直接写点清单与棘轮（当前 **0**；调用点已迁 CG6.5 API；`dev/focus-port-writes.json`，只降不升） |
| `check-cursor-writes.py` | FM1.5/UC1：`view-state-caret`/`edit:point`/`edit:move-cursor-to-line` 直写清单与棘轮（当前 total 26，基线 28；`dev/cursor-writes.json`，只降不升；`make cursor-writes[-check]`） |
| `check-focus-rederive.py` | FM1.6 前置：`current-window`/`present-window` 二次推导清单与棘轮（total 16，`dev/focus-rederive.json`，只降不升；`make focus-rederive[-check]`） |
| `check-focus-writes.py` | D5 P4：`focus-target`/聊天/编辑/帮助可见性直接 setf 写点棘轮（当前 **4**，全部在 `focus-target.lisp`；`dev/focus-writes.json`，只降不升；`make focus-writes[-check]`） |
| `check-focus-protocol.lisp` | FM1.1：`eikonal.focus` 纯层协议——组件顺序、导出面基线、套件 536/0、1000 次每键移动不构造 transition/plan（23 项） |
| `check-focus-repaint-narrow.lisp` | 2026-12-13：焦点切换对文档窗格只排光标那一块 damage；窄重画后 decoration 层恰好一条 `:caret`、内容 history 无旧高亮；非文档窗格交回调用方（7 项；离屏 frame） |
| `check-focus-repaint-ungrafted.lisp` | 2026-12-13：未 graft 的文档窗格不调 `DOCUMENT-SURFACE-REFRESH`、不报「Sheet ... is not grafted」，答 `:PANE`（3 项；纯 pane，无 frame） |
| `check-text-pane-focus.lisp` | FM1.6/FM1.5：真实文本窗格输入 "abc"、←← →，caret 是 session 的规范 document position、唯一 active cursor、无 binding（24 项；离屏 frame） |
| `check-focus-golden.lisp` | FM1.6：同一问题框两次打开的像素幂等（正文/浮层区，排除底部状态条）、取消后回到打开前、移行会变（5 项；离屏渲染，不是跨机 golden） |
| `check-focus-latency.lisp` | FM1.6：真实离屏 frame 的焦点操作延迟——分窗点击、问题框打开/关闭、问题框移行（局部重画）、M-x binding 打开/关闭；打印 p50/p95/max，预算 200ms（8 项） |
| `check-picker-i18n.lisp` | FM1.2/FM1.6：picker 纯层的 CJK/RTL 行标签保留、next/环绕后标签身份不变（4 项；不验字体/RTL 排版） |
| `check-focus-fuzz.lisp` | FM1.6：固定 seed 的焦点状态机 fuzz（200 步 modal push/pop/replace/排队/abort/cursor move），每步断言 binding 栈/in-flight/generation/transition 终态/damage 合法（6 项） |
| `check-focus-transition.lisp` | FM1.6：真实离屏 frame 上串起分窗点击、关闭 active pane、问题框、M-x 的焦点转移——binding/overlay/active caret/port focus 同源、关闭恢复（16 项） |
| `check-focus-unification.lisp` | FM1.6 第一片：纯层统一性矩阵（C1–C31 抽样 33 项）——新增一个假 picker 只声明 list-row/list-navigable/picker-model，全部走 eikonal.focus 通用 API；含 modal push/pop、嵌套排队、错误回滚、damage 幂等、async、条件/restart |
| `check-focus-bench.lisp` | FM1.1/FM1.2 微基准：10MB+4 分窗每键 key→caret+delta、1000 行 picker 打开/过滤/滚动、每键不构造 transition/plan（记录，不是门禁） |
| `check-focus-binding-legacy.py` | FM4 F4.7 静态棘轮：`frame-binding-stack`/`binding-stack` 兼容引用（基线 23，只降不升） |
| `check-focus-context-writes.py` | FM4 F4.7 静态棘轮：context/active-id/active-path/owner/goal/chat-focus 直接 setf 写点（基线 45，只降不升；基线文件 `dev/focus-context-writes.json`，与 D5 的 `focus-writes.json` 分开） |
| `check-focus-queue.lisp` | FM4 F4.6 纯层：有效请求执行、已删目标丢弃、过期丢弃、同 context/reason 合并（4 项） |
| `check-focus-degraded.lisp` | FM4 F4.6 纯层：deferred 只登记、damage 保留、repair 激活 leaf/幂等、下一次 transition 前 repair（6 项） |
| `check-focus-modal-layer.lisp` | FM4 F4.3 纯层：push/pop modal、base-path 快照、parent=push 叶子、anchor/reanchor、LIFO、modal-from-scope 回 scope（9 项） |
| `check-focus-scope-algebra.lisp` | FM4 F4.2 纯层：enter/exit/suspend/resume、同 key 复用挂起 scope、parent 快照恢复、reconcile revision、ephemeral 剪枝（8 项） |
| `check-focus-context.lisp` | FM4 F4.1 纯层：focus-state/focus-path 快照、context key/modal-anchor/base-path/lifetime、active path、key 索引/重复 key、ephemeral 剪枝、binding context-id（26 项） |
| `check-focus-manager.lisp` | FM2 S0：全局焦点管理器纯层——单 active/A→B→A 恢复、revision 夹取、重复 activate 去重、enter/leave 幂等与嵌套、history 有界/back/forward、sync-tree、事务回滚、固定 seed fuzz 300 步（33 项） |
| `check-focus-history.lisp` | FM2 S0：窗口/pane history——back/forward 只走 history、回到过去后截断 forward、modal 不进 history、modal 打开时 back/forward 不抢 Esc（20 项） |
| `check-focus-environment.lisp` | FM2 §3.5：子环境契约——fake table/math 的 units/默认落点/移动/边界 exit/hit-test/enter-exit/快照/revision、`:read-only` 与 `:none`、未实现方法安全默认、manager 无内容类型 typecase（31 项） |
| `check-focus-shadow.lisp` | FM2 S1：从 `focus-frame` binding 栈构造只读影子 manager 并审计（active cursor/path/modal 层/port focus），固定 seed 随机 push/pop 200 步；构造/审计不改 frame（20 项） |
| `check-focus-pane-manager.lisp` | FM2 S2：离屏 editor frame 的 pane manager——分窗进 registry、点击/C-x o 切 pane、A→B→A 恢复 session caret、关闭 active pane 后无悬空、history 记 pane（15 项；离屏 frame） |
| `check-focus-modal-manager.lisp` | FM2 S3：问题框/I-search/M-x/ASK-PANE 走 frame manager 的 enter/leave——嵌套两层、Esc 只弹一层、关闭回 pane、modal 不进 history（22 项；离屏 frame） |
| `check-focus-binding.lisp` | UC2：binding 快照/恢复 anchor/selection-active-p/goal/marks；`focus-manager-binding` 是 active path 的叶子投影；离屏 editor 主编辑 `current-binding` 是 editor 叶子，分窗 A→B→A 恢复 caret/选区/goal、OS 失焦不换叶子（22 项；纯层 + 离屏 frame） |
| `check-document-navigable.lisp` | FM2 S4a：document 实现 character/word/line/paragraph navigable——text-cursor 的 cursor-move 真移动、词尾/词首/行首/段首、越界夹取、空文档、焦点边界（26 项；纯层） |
| `check-focus-scope.lisp` | FM2 CE1：位置派生 scope——普通位置 document、:table 下 table-navigable（能力/默认落点/revision/describe/clamp/state）、document-enter、表格内公式的当前归属（16 项；纯层） |
| `check-focus-table.lisp` | FM2 CE2：表格 scope 的单位移动/边界——:cell 行主序、:row/:column/:table、focus-move 的 :exit/:end、navigable-exit 表前/表后位置（22 项；纯层） |
| `check-focus-formula.lisp` | FM2 CE3：公式 scope——激活后 location navigable 是 formula-navigable、能力/默认落点/state 往返、:token 与 :subexpression 移动/边界、exit 到公式后、退出后 scope 消失（15 项；离屏 frame + 真公式） |
| `check-focus-child-restore.lisp` | FM2 CE4：子环境 location 保存/恢复——表格 A→B→A 回到原 cell、back/forward 不改位置、公式 focus-state 往返、公式退出后 restore 返回 NIL 且 manager 回退到 document scope（12 项；纯层） |
| `check-table-cell-tab.lisp` | FM2 CE2：Tab/Shift-Tab 走 `DOCUMENT-SURFACE-FOCUS-MOVE`（行主序、最后一格退出到表后、第一格退出到表前、命令层同结果、非表格 no-op）（9 项；离屏 frame） |
| `check-document-cursor-units.lisp` | DC1：纯层 document cursor 单位矩阵——11 个单位 × 2 方向 × 8 个 fixture，边界/单调/line 列保留/item 互逆、词句段目标公式、apply/map-items/items/delete/region/mark/case/comment 冒烟、纯层静态检查（546 项；红前 201 失败） |
| `check-document-cursor-parity.lisp` | UC1.2/D7：10 个 edit 单位 × 方向 × 4 fixture，edit:move 与 focus navigable 逐步一致（:line 两边都保留列，:line-start 单列派生检查；1025 项，2026-12-12 全绿） |
| `check-document-motion-fuzz.lisp` | DC1 D6：固定 seed 1000 步随机 move/delete（8 个 fixture × 11 个单位），断言合法/单调/边界/删除连续；再记录 1MB 文档 10k item 与 word/paragraph 的 p50/p95（4 项 + 性能行） |
| `check-notify.lisp` | CG1.2：编辑器 frame 的非阻塞 `notify`（返回 `:exit`、回调、5ms 内返回；5 项；离屏 frame） |
| `check-dired-confirm.lisp` | CG1.2：dired 删除确认走 CLIM 补全（空 Return 默认 no、输入 yes、Escape 取消；4 项） |
| `check-dired-paths.lisp` | CG1.2：dired 路径提示补全（文件/子目录/文件路径同目录/不存在目录 NIL；4 项） |
| `check-av-keys.lisp` | CG1.2：accept-values C-[ / C-] 动作命中 submit/cancel restart（6 项；命令表 + 模拟 restart-case） |
| `check-command-metadata.lisp` | CG1：公共命令元数据包装（`COMMAND-REQUIRED-ARGS` 等，com-set-mode 的必填参数、无关键字/未知命令 NIL；6 项） |
| `check-minibuffer-pane-accept.lisp` | CG1.1：真实 editor frame 上 accept 路径（default/空输入）、Escape 取消、`:completions` 走 CLIM completion、`:initial` 预填、`:history` M-p/M-n 连按与回草稿（11 项；TAB 选中留给真实窗口） |
| `revision-keys.sexp` | `document-revision` 使用点分类（历史数据；对应审计已删） |

用法示例：

```sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-clim-capabilities.lisp
sbcl --non-interactive --load dev/probes/check-structure.lisp
dev/probes/check-package-repos.sh
make smex-test      # core 32 项 + offscreen provider 21 项（SM1）
```

- `check-font-scopes.lisp`（R 线 P0–P4，归档在 batch3）：profile 注册、视图/buffer 解析、
  视图 span 样式钩子、同主字体不同回退链的 font 实例隔离；`make font-scopes`。

## CG6 投影运行时（2026-12-12）

| 探针 | 用途 |
| --- | --- |
| `check-clim-boundary.py` | CG6.0 跨仓边界：CLIM 零 eikonal domain 引用；damage/projection/decoration/interaction 文件与 CG6.5 API 存在；报告 eikonal 仍剩的 medium/clip、`SURFACE-REFRESH-EVENT` 与 port 直写（CG6.6/FM4 收口目标，`--strict` 才失败） |
| `check-clim-damage.lisp` | CG6.1 damage 队列：`queue-repaint` 不再报错、与 `damage-sheet` 同一队列、合并成一次重画、只在 frame 线程画、clip 等于 damage 区、flush 清空（12 项） |
| `check-clim-repaint-contract.lisp` | CG6.1 契约：唯一队列/唯一实现、写路径无 `medium-draw-*`、eikonal 局域重画只调 damage API、surface paint lock 是 CLIM per-sheet lock、CLIM 零 domain 引用（11 项） |
| `check-clim-projection.lisp` | CG6.2 fake list view：revision/layout 缓存、可选行、content/caret region、hit-test、ensure-visible、resize 失效、局部 damage 裁剪（18 项） |
| `check-clim-decoration.lisp` | CG6.3 decoration 层：按 role 排序、不进 history、content 先于 decoration、一条 `:CARET`、移动 damage 覆盖旧/新、局部 damage 只重放相交层（10 项） |
| `check-clim-interaction.lisp` | CG6.4 interaction target：opaque target、默认 `:passthrough`、pane 分派、presentation 优先（文本里的链接不被文本 target 抢走）（11 项） |
| `check-interaction-target.lisp` | CG6.4 eikonal adapter：`projection-hit-test` 返回 target（value 是 cursor）、指针分派 `:handled`、presentation target 返回 `:PRESENTATION` 且不移动 caret（9 项） |
| `check-clim-focus-api.lisp` | CG6.5 focus routing：activate/deactivate/current、thread-safe、不抢别人的焦点、不改 `*input-context*`（8 项） |

# 变更记录

## 未发布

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

0.4.1 发布说明见 [documentation/releases/0.4.1.md](documentation/releases/0.4.1.md)。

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

0.4.0 发布说明见 [documentation/releases/0.4.0.md](documentation/releases/0.4.0.md)。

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
  status、documentation 索引同步；[platform-roadmap.md](documentation/platform-roadmap.md)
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
  [WB1](documentation/archive/2026-11-WB1-word-boundary.md)。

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

## 2026-11-04 — xref 覆盖 CLIM 与 harness；补 0.3.1 发布说明

- **引用扫描（M-?）扩到 11 个同级 checkout**：在九个可安装包之外加 `eikonal.clim`
  与 `eikonal.harness`（表在 `*help-xref-sibling-repos*`），跳过 `dist/`、`.git/`、
  `_eikonal-fasl/`、`node_modules/`。文件表改成逐层遍历（`directory "**/*.lisp"`
  在本机 2481 个文件上慢一倍多：0.93s → 0.52s），整次扫描约 0.95s。
  `check-xref` 13 → 16 项（目录表 + 两仓各一个只在该仓出现的符号）。
- **补 0.3.1 发布收尾**：`documentation/releases/0.3.1.md` 与 `v0.3.1` 注释 tag
  此前缺失（status 已声明 0.3.1 发布，远端只有 `v0.3.0`）；status 的发布段现在指向
  本版说明。

## 2026-11-03 — LM1 地基最后一公里：命令契约、自省同源、写路径边界、API 分层

- **命令契约**：`DEFINE-USER-COMMAND` 现在直接写 `:safety` / `:approval` /
  `:undo-group` / `:agent-callable` / `:condition`，元数据按命令符号登记；
  `PLATFORM.LISP` 的 14 条硬编码白名单表已删除，`PLATFORM-COMMAND-POLICY` 只读这份
  元数据，未声明命令保持 fail-closed 并标 `:declared nil`。包作者不用改核心文件就能
  让命令可被 agent 调用（[command-layer.md](documentation/command-layer.md) §6、
  [extending.md](documentation/extending.md)）。
- **自省同源**：平台查询结果的每个 plist 都带 `:schema-version`；
  `platform-command(s)` / `platform-selection` / `platform-node-at-point` /
  `platform-document-summary` 与 `help-data` / `base` 直读逐字段相等。
- **写路径边界**：旁路表进
  [document-contract.md](documentation/document-contract.md) §2.6；软换行写成永久边界
  （一源码行 = 一个节点）；跨文档写保留为「派生写、不记撤销」并加审计；公式 K1d /
  K1c-2b 第 2 步收口（[formula-nodes.md](documentation/formula-nodes.md) §3.12）。
- **API 分层**：`eikonal.api` 的 493 个导出全部归到 `:stable` / `:experimental` /
  `:internal`（[surface.lisp](code/api/surface.lisp)），稳定面 197 个符号都有文档；
  九个包与 `extending.md` 只引用稳定面。冻结规则见
  [api-stability.md](documentation/api-stability.md)。
- 新增审计：`check-command-contract`（142 项）、`check-platform-same-source`（60 项）、
  `check-document-bypass`（10 项）、`check-api-surface`（13 项），全部进
  `check-all.sh --full`；`check-all.sh` = `CHECK-ALL-OK`。

## 2026-11-03 — 输入框框架性检查：焦点先收敛成一个状态

- 今天输入框的反复问题不是单点：它同时活在缓冲区 / document surface / 两个焦点布尔 /
  独立命令表 / 像素级 composer 里。完整检查见
  [chat-ui-audit.md](documentation/archive/chat-ui-audit.md)，执行计划拆在
  [CH1-chat-ui-foundation.md](documentation/archive/CH1-chat-ui-foundation.md)。
- 先收焦点：`FRAME-CHAT-INPUT-ACTIVE` / `FRAME-CHAT-TRANSCRIPT-ACTIVE` 原来两个布尔
  各有 40 处读、10 处写，谁都可以留下「两个都为 T」；现在合并成
  `FRAME-CHAT-FOCUS`（`:INPUT` / `:TRANSCRIPT` / `NIL`），两个旧名字改成派生访问器，
  调用点一个字没改、写入自动互斥。
- `CURRENT-DOCUMENT-SESSION` 先按焦点找窗格，再退回 `PRESENT-WINDOW`：焦点在对话区时
  以前会拿到输入框的 session，`C-_` / query-replace 作用错地方。
- `CHAT-INPUT-SEND` 发送后同时清掉对话区焦点（状态行 ↑ 直接执行 `COM-CHAT-SEND` 时
  会留下两个焦点都为 T）。
- 审计：`check-chat-surface` 51 → 54 项（两种焦点下 `CURRENT-DOCUMENT-SESSION` 跟着
  谁、发送后输入框独占焦点）；`check-all.sh` = `CHECK-ALL-OK`。

## 2026-11-03 — 蓝色填满：选区那条修反了，改成「同步前记末尾」

- 蓝底有两个来源：①用户气泡组把尾部空行算进组，矩形拉到视口底；②一个顶到文档末尾的
  选区在流式刷新时被带过去，消息越长、选区越大。①前一轮按「空行不进组」修好了
  （`check-chat-presentation` 现在直接拿 `"问一句\n\n\n\n\n"` 验，蓝色只剩 2286 像素）。
- ②之前那版**没生效**：`CHAT-SELECTION-TOUCHES-END-P` 是在
  `CHAT-TRANSCRIPT-SURFACE-REFRESH` 里拿旧 session 的 document 判的，而 surface 的
  document 是**原地增长**的 —— 走到判断时文档已经长过，旧选区永远落在新末尾之前，
  于是总被保留。实测：选到 `0:0..2:0`，追加一条后再刷新，新 session 里仍是
  `0:0..3:0`。
- 改：`REFRESH-CHAT-TRANSCRIPT` 在同步文档**之前**从 `FRAME-CHAT-TRANSCRIPT-DOCUMENT`
  记下 `PREVIOUS-END`，传给 `CHAT-TRANSCRIPT-SURFACE-REFRESH`；判断改成
  `CHAT-SELECTION-TOUCHES-POSITION-P`。自己拖到末尾之前的选区照旧保留。
- 审计：`check-chat-surface` 新增「顶到文档末尾的选区不随流式刷新保留」（走真实
  `REFRESH-CHAT-TRANSCRIPT` 路径），51 项全绿；`check-all.sh` = `CHECK-ALL-OK`。

## 2026-11-03 — 思考时按 M-x：读键不再被打断，浮层也真的画出来

- 真因有三层，前一晚的「常驻提示」只治了显示：
  1. 回合线程在模型吐字时不断 `EXECUTE-FRAME-COMMAND` 排 `COM-CHAT-REFRESH`。
     跨线程那条路会把命令做成 `EXECUTE-COMMAND-EVENT`；事件正好在 M-x 的
     `READ-GESTURE` 里被处理时，`THROW-OBJECT-PTYPE` 把 M-x **整个抛掉** —— 提示
     （常驻）留在屏幕上，后面敲的字不再进读取器，看起来就是「挂在那里，输入被刷走」。
     实测：M-x 打开后键入第一个字符，浮层就 `sheet-grafted-p => NIL`，查询停在
     `"s"`，后续按键全部丢失。
  2. `eikonal.clim` 的 `execute-frame-command` 新增 `COMMAND-DEPTH`：命令执行期间
     跨线程排来的 `EXECUTE-COMMAND-EVENT` **不再 THROW**，改攒进
     `FRAME-COMMAND-QUEUE`，等这一轮命令结束由命令循环接走。
  3. smex 浮层在 rack 里被当普通排版客户，高度被压到 **1px**（`min-height`），
     而且 `SMEX-TEXT-ATTRIBUTES` 在 `TEXT-STYLE` 为 NIL 时拼出奇数 plist
     （`(:ink … :text-style)`），`RENDER-NODE` 报 `malformed property list`，于是
     浮层一直是「有对象、画不出来」。
- 改：CLIM 新增 `SHEET-OVERLAY-MIXIN`（浮层仍是 sheet 孩子，但不参与 box/rack 的
  compose/allocate，大小位置由宿主自己给）；smex 浮层继承它，rack 不再压它、也不会
  被撑得比窗口高；属性表改成按需 append，不再产生奇数 plist。
- 另外：M-x 若仍被别的东西抛出，`UNWIND-PROTECT` 会擦掉常驻提示，不再永远钉住。
- 实测（离屏真窗口）：思考中排队 80 条 `COM-CHAT-REFRESH`，M-x 浮层 `1120×226`
  贴在窗口底部、`M-x save-b` 与候选实时更新，RET 执行 `save-buffer`、浮层收起、
  版面恢复；`check-extended-command-fallback` 17 项、`check-smex-core` 35 项全绿。

## 2026-11-03 — 流式开头那串空白不再注入

- 用户 2026-11-03 报「气泡撑了一下不见了，但换行还在不停注入，然后才出现思考过程」。
  流式开头常见先来几片**只有空白**的分片（模型还没吐正文），`NOTE-LIVE-ANSWER` /
  `NOTE-LIVE-REASONING` 照单全收，于是一行行空白往下长。
- 改：只含空白的分片直接忽略；接线时再 `STRING-LEFT-TRIM` 掉开头的换行，实时区不会
  从一串空行起头。

## 2026-11-03 — 气泡撑开：找到真的那两根「空柱子」

- 转义后的 dump 终于能解析了，末尾两行：

  ```
  y=40454.87 h=182.45 msg=0 kind=TEXT | |     ← 文本其实是 7 个换行
  y=40637.32 h=130.32 msg=0 kind=TEXT | |     ← 5 个换行
  ```

  高度正好是行高的整数倍 —— 一个**只含换行的文本盒**，量出来「换行个数 × 行高」。
  这种盒没有可见字形，却撑起一根几百像素的空柱子，还被算进第 0 条消息（气泡撑开）。
- 改：`%WRAP-BOXES` 的 `ADD` 直接丢掉「只含换行」的文本盒（换行由 LINE-BREAK 节点负责）。
- 审计：typeset 19 / 11、document surface 91、chat surface 93 全绿。

## 2026-11-03 — 对话区标题再收一档

- 对话区的标题走的是 `TEXT-ATTRIBUTES-TEXT-STYLE` 的**比例**（`chat-render` 那套增量只
  用于别的路径）。1.32/1.2/1.12 还看得出「又变大了」，改成 1.18/1.08/1.04 —— `## 原因`
  只比正文大 8%。审计实测 19 vs 18（改之前 21 vs 18）。

## 2026-11-03 — dump 里的换行要转义（追了一个不存在的高行）

- 之前一路追的 `h=651 / h=1068 msg=0` 的「超高行」其实是**假线索**：dump 把节点的整段
  文本直接写进去，而那段文本本身是多行的（我在回复里引用过 dump），于是 dump 里多出
  几行长得像 `y=… h=651.60 msg=0 …` 的文本 —— 它们是**消息正文**，不是版面行。
- `CHAT-WRITE-LAYOUT-DUMP` 现在把文本里的换行换成空格，一行 dump 就是一行。

## 2026-11-03 — smex 浮层：注册表丢了也要能收掉

- `C-g` 之后候选框还留在输入框后面：`SMEX-OVERLAY-HIDE` 只按注册表找浮层，而注册表
  已经被清掉、sheet 却还挂在 rack 上时（上一次清理中途失败），它就找不到、也就收不掉。
- 改：hide 找不到时**扫一遍 rack 的孩子**，按 `SMEX-OVERLAY-PANE` 类认出来再 disown。

## 2026-11-03 — M-x 之后候选浮层一定收掉

- smex 的候选框是 rack 的**额外孩子**，贴在窗口底部。它自己的 `unwind-protect` 会收，
  但那条路一旦被绕过（读取中途出错、命令被打断），它就留在输入框后面不消失
  （用户 2026-11-03 报「命令候选框现在在输入框后面」）。
- `COM-EXECUTE-EXTENDED-COMMAND` 现在把读取整段包进 `UNWIND-PROTECT`，收尾无条件调
  `SMEX-OVERLAY-HIDE`（用 `FIND-SYMBOL` 取，不新增依赖）。

## 2026-11-03 — 气泡异常高时自动倒 dump

- 用户 2026-11-03 反复报「气泡撑起来」，但撑着的时候 `M-x` 正好不可用，拿不到现场。
- `CHAT-PRESENTATION-DRAW-USER-BUBBLES` 现在自己盯着：气泡高度超过 **320px** 就把
  `CHAT-WRITE-LAYOUT-DUMP` 的结果写到 `~/.eikonal.d/chat-layout-dump.txt`（限流 5 秒
  一次）。下次再撑起来，文件里就是那一刻的版面，不用人按任何键。

## 2026-11-03 — 超高行不再进气泡分组

- 实测同一份数据里出现 `h=651` / `h=1068` 的怪行（末尾那串换行被量成一行，且算在第 0
  条消息上）。它一进用户消息组，气泡就撑满界面（用户 2026-11-03 反复报）。
- 成因还在查（换行不再当行尾空白之后仍会冒出来），先加一道闸：
  `+CHAT-PRESENTATION-MAX-LINE-HEIGHT+`（200px，正常行 26~40）以上的行**不参与**气泡 /
  代码卡 / 表格的分组，气泡就不会跟着它长。
- 消息间距同时从 16 提到 24（气泡不再和前后内容贴在一起）。

## 2026-11-03 — 消息之间留白 16 → 24

- 用户 2026-11-03 反馈「气泡和前后内容贴在一起」。`gaps :message` 从 16 提到 24，
  加上气泡自己的上下 padding 才看得出「一条一条」。

## 2026-11-03 — 蓝色气泡撑满界面：换行被当成「行尾空白」

- dump 里抓到了元凶：最后一行 `y=35235.28 h=651.60 msg=0 kind=TEXT` —— 一行高 651
  像素（正常 26），而且**算在第一条消息上**。
- 两处：
  1. `%WHITESPACE-BOX-P` 把 `#\Newline` 也算成「行尾空白」：一串换行被裁掉塞进
     `TRAILING`，这一行没有别的盒，行高就按那串换行的高度算（25 行 ≈ 651px）；
  2. `%LINE-BOX` 在没有盒时把 `NODE-FIRST` 兜底成 **0** —— 这一行于是归给第 0 条消息，
     用户气泡把这一行的 651px 也算进去，整屏都是蓝的。
- 改：换行不再当行尾空白（只有空格/制表符算）；没有盒时 `NODE-FIRST` 取第一个
  TRAILING 盒的节点。
- 审计：typeset 三条（19 / 11 / 7）、document surface 91、chat surface 51、
  chat presentation 26 全绿。

## 2026-11-03 — M-x 的提示改成「常驻」，谁也刷不掉

- 真因不在聊天刷新：`M-x` 的提示是**直接 FORMAT 进迷你缓冲窗格**的，而
  `DISPLAY-MINIBUFFER` 每帧只按 `MESSAGE-STRING` 重画 —— 别的窗格一重画（状态栏每秒
  一跳就够），提示就没了，看起来就是「点开就被刷走」（用户 2026-11-03 报）。
- 改：迷你缓冲包加 `SHOW-MINIBUFFER-PROMPT` / `CLEAR-MINIBUFFER-PROMPT` —— 提示写进
  `MESSAGE-STRING` 并标成 sticky，重画时原样画回来；读完由随后的 `DISPLAY-MESSAGE`
  覆盖（它会把 sticky 复位）。smex 的回落显示也走这条（用 `FIND-SYMBOL`，不新增编译期
  依赖）。
- 审计：`check-extended-command`、`check-extended-command-fallback`、`check-command-layer`
  36 项全绿。

## 2026-11-03 — M-x 读命令名期间彻底停掉对话区重画

- 上一轮只让「按需刷新」让路，漏了**补拍**那条路：`chat-live-refresh-tick-event` 的
  handler 直接调 `refresh-chat-transcript`，不查标记 —— 定时器 60ms 后一响，正好把 M-x
  的提示刷掉（用户 2026-11-03 报「点开就被刷走」）。
- 现在两道闸：`refresh-chat-transcript` 进门先看 `*READING-EXTENDED-COMMAND*`（读命令名
  期间直接返回），补拍的 handler 也先看它（让下一条按需刷新接上）。

## 2026-11-03 — 流式刷新间隔 120ms → 60ms，dump 里加选区

- 120ms 一帧时内容「一次跳一大段」（用户 2026-11-03 报）。一次整段重排实测 20~30ms
  （300 条消息），60ms 一帧（约 16 帧/秒）既不断流也不占满线程。
- `M-x chat-dump-layout` 多写一行 `光标 / mark / 选区` —— 排查「蓝色填满」时，一眼能分清
  那是**气泡组**还是**选区高亮**（两者同一个蓝色）。

## 2026-11-03 — 思考时 M-x 的提示不再被刷走

- 上一轮的限流只管住了「线程被占满」，但流式刷新仍在跑：`M-x` 的提示刚画出来，下一帧
  整段重画就把它盖掉 —— 用户 2026-11-03 报「按一下 M-x 立刻被刷走」。
- 改：`*READING-EXTENDED-COMMAND*` 在 M-x 读命令名期间为真，`CHAT-LIVE-REFRESH-DUE-P`
  看到它就**让路**（不重画），但把一次性补拍排上 —— 读完立刻补一帧。
- 另外：流式刷新时不再把「一直选到文档末尾」的选区带到新 session —— 那种选区每刷新一次
  就跟着长一截，整屏都是蓝底（截图里 y=199..529 一整条全宽蓝带就是它）。

## 2026-11-03 — 思考时按 M-x 不再「没反应」

- 流式生成期间每个 chunk 都排一条 `COM-CHAT-REFRESH`，而一次刷新是**整段重排**（长会话
  近千行、几十毫秒）。frame 线程被这些重排占满，按键（`M-x` 也一样）排不上队 ——
  用户 2026-11-03 报「思考的时候无法 M-x」。
- 改：`REFRESH-CHAT-TRANSCRIPT-LIVE` 限流到**每 120ms 一次**；落后的最后一次用一次性
  `TIMER-EVENT` 补拍，保证最后一段也画出来。
- 实测（400 条消息的会话，模拟 30 个 chunk）：总耗时 16ms（每次调用 0.5ms），改之前每次都
  要整段重排。

## 2026-11-03 — 表格的「复制」按钮挪进表格里

- 表格的复制按钮原来画在表格**上沿外面 18px**（`y1 = 上沿 - padding - 18`），窄表格上
  看着就像「跑到表格右上方去了」（用户 2026-11-03 报）。
- 改：放进表格里面，并在表头那一行里**竖直居中**（`y1 = 行顶 + (行高 - 16) / 2`，按钮
  高 16）。第一次只挪进框内、贴着上沿，用户 2026-11-03 说「稍微偏高」，这才居中。
  水平仍然右对齐到表格右边（`x2` 与边框同源）。

## 2026-11-03 — 对话区的小标题调小

- `+CHAT-HEADING-SIZE-STEPS+` 从 `13/9/7` 改成 `13/4/2`：`## 原因` 这种 H2 只比正文高
  4 像素，H3 高 2 像素（原来分别高 9px / 7px，一格比正文高出小半行，看着像大标题）。
  H1 保持 1.5× 正文 —— 那是 dsh web 的比例，`check-chat-heading-font` 钉着。
- 实测：正文 18 时 `(H1..H6) = (27 21 19 18 18 18)`，改之前是 `(27 24 23 18 18 18)`。
- `code/gui/clim-esa/base/renderer.lisp` 里标题的**比例**也一起收小（1.6/1.45/1.3 →
  1.32/1.2/1.12），那是给普通 Markdown 文档（非对话区）用的那条路。

## 2026-11-03 — 发出去之后蓝色的气泡不再撑满整个界面

- `CHAT-PRESENTATION-GROUP-LINES` 的 `CONTINUE-ON-NIL` 只该表示「空行不打断这一组」，
  但它把**空行也算进了组里**。流式刚开始时消息末尾还挂着一串空行，用户气泡的矩形就被
  拉到最后一条空行 —— 也就是视口底部，整个界面糊成一片蓝，要等思考内容到了才恢复
  （用户 2026-11-03 报「每次输入之后蓝色气泡不停打换行、界面被蓝色填满」）。
- 改：`CONTINUE-ON-NIL` 时空行**跳过、不进组**。组尾回到最后一条真有内容的行。
- 实测：只有一条「问一句」的会话，用户消息组 = 1 行（16.0..16.0），改之前会拖到文末。
- 审计：`check-chat-presentation` 新增「用户消息组只含它自己的行（不吃尾部空行）」。

## 2026-11-03 — 「整条消息被框住」查清：那条消息的围栏没闭合

- 用 `M-x chat-dump-layout` 拿到真机版面（899 行、52 个代码卡分组），再回到会话里查那条
  消息（#2269）：围栏出现在**第 5、8、12、13、15、17 行** —— 3 个开口、2 个收尾，
  **最后一个围栏没有闭合**，于是它一直吃到消息结尾，后面的标题和正文全成了代码。
- 这是 CommonMark 的规定（未闭合的围栏延伸到文末），GitHub 也一样；编辑器行为正确。
  要改的是**回复本身**：四反引号演示里我多写了一个 ```。
- 顺带确认：当前构建里其它分组是对的 —— 例如 `(22925.9 23030.2)` 只覆盖 msg 2476 的
  围栏那几行，紧随其后的 `所以…` 是 `code=NIL`。

## 2026-11-03 — 诊断命令 `M-x chat-dump-layout`

- 把对话区版面每一行（y / 高 / 消息 / 种类 / `:CODE-BLOCK` / `:CODE-FIRST` / 文本）连同
  `代码卡分组` 写到 `~/.eikonal.d/chat-layout-dump.txt`，用来排查「代码卡到底框住了哪些行」。
- 两个坑：命令要 `:command-table global-table`（否则不进 M-x）；**辅助函数不能和命令同名**
  —— `define-user-command` 会把同名函数定义成 CLIM 命令（形参是 `&key frame`），
  在命令体里再按位置传 frame 就是 `invalid number of arguments`。辅助函数叫
  `CHAT-WRITE-LAYOUT-DUMP`。
- 实测输出：`窗格宽 1096，滚动 0，行数 4` / `y=…code=T first=T |(defun f (x) x)|`。

## 2026-11-03 — 「复制」按钮：命中区要在重画之前取

- 点代码卡右上角的「复制」时，同一次点击也会把光标挪到落点、可能顺带滚动；而 handler
  是**先整块重画、再问命中区**——重画按新滚动重算了区域，拿点击那一刻的 (X, Y) 去比就
  落空，按钮看上去「没绑定」（用户 2026-11-03 报）。
- 改：`CHAT-TRANSCRIPT-SURFACE-PANE` 的 button-press `:after` 里，命中区在**任何重画
  之前**取好，之后只负责推 kill ring。
- 实测：离屏渲染后命中区是 `(1068,98.1)-(1114,114.1) :COPY "(defun f (x) x)"`，
  `CHAT-PRESENTATION-REGION-AT` 在该区域中心能命中。

## 2026-11-03 — 代码卡不再盖住下一行

- 版面在代码块**下面**不留空（`padding` 只加在上面），而卡片的下沿是
  `末行底 + 8px` —— 于是框压住了下一行的上沿，看着像「下一句也被框进去了」
  （用户 2026-11-03 报）。实测版面：代码块末行 y=90.4，下一行也从 90.4 开始。
- 改：卡片下沿只多出 2px（`chat-presentation-paint` 的 `y2`）。上沿的抬头和留白不变。
- 实测（离屏渲染，主题 = eikonal-chat-dsh）：4 行版面里代码卡分组只有
  `(60.8 … 75.6)` 那两行，`开头这句。` 与 `结尾这句应该是正文。` 的 `code=NIL`，
  不在卡里。

## 2026-11-03 — 代码块里的 ``` 是正文，不再被当空丢掉

- 上一轮那两处兜底（「正文只剩反引号就算空」「语言带反引号就降级」）是在 markdown 修好
  **之前**加的。围栏现在按长度认了，代码块里单独一行 ``` 是**正文**，再拿「只剩反引号」
  当空就会把内容吃残（用户 2026-11-03 报「内容全被包进去了」）。判空退回只认空白与
  不可见字符（NBSP / 零宽空格 / BOM）。
- 审计：`check-chat-document` 53 项全绿。

## 2026-11-03 — 四反引号围栏：修在 markdown 里

- 真因在 `eikonal.markdown` 的 `MARKDOWN-MD-FENCE-P`：它只吃掉**前三个**反引号，剩下的
  当成 info 串 —— ` ```` ` 于是被解析成「语言 = 一粒反引号」；收尾判断又只看「以 ``` 开头」，
  内层 ```lisp 直接把外层收掉了，一块代码被切成好几块、画出来是两个空卡（用户 2026-11-03 报）。
- 改：围栏**整段数长度**（`RUN`），info 串从第 RUN 个字符之后取；新增
  `MARKDOWN-MD-FENCE-CLOSE-P`，收尾要求同字符、长度不少于开口、后面只剩空白
  （CommonMark 就是这么定的）。
- 实测：` ```` +两行内容+ ```` ` → `((:CODE "") (:CODE NIL))`，语言为空、只有第一行带
  `:CODE-FIRST`；` ```` 里套 ```lisp ``` 时内层围栏算正文，不再提前收尾。
- 审计：`check-chat-document` 52 → 53 项（四反引号整段是代码块、语言里没有反引号、
  只有第一行带 `:CODE-FIRST`）；markdown 包自己的 95 + 37 + 48 项照旧全绿。

## 2026-11-03 — 四反引号围栏不再画成空卡

- 根因找到了：回复里用 ` ```` `（四反引号）自套一层演示嵌套代码时，markdown 把它解析成
  `:KIND :CODE :LANGUAGE "`"` —— **语言就是一粒反引号**，后面每一行还各成一块。画出来
  是两张卡：左上角那粒反引号细得看不见、右上角一个「复制」（用户 2026-11-03 报）。
- 改：`CHAT-NORMALIZE-BLOCKS` 把「语言里带反引号」的错块**连同紧跟其后的兄弟代码块**
  一起降级成普通段落（`CHAT-BLOCK-AS-TEXT`）—— 这种本来就是正文，按正文画才对。
- 实测：```` + 两行内容 + ```` → 块全部 `:TEXT`，节点是普通文字，不再有框。
- 审计：`check-chat-document` 51 → 52 项 —— 四反引号围栏不画代码卡。

## 2026-11-03 — 空代码卡：围栏记号也算空

- 用户那两张空卡的来源是回复里用**四反引号**自套一层的围栏（` ```` `）：被解析成代码块
  时正文常常只剩围栏记号，画出来就是一张空卡 —— 左上角没有语言、右上角一个「复制」。
- `CHAT-EMPTY-CODE-BLOCK-P` 的判空再加一条：去掉空白、不可见字符和 **反引号本身**之后
  什么都不剩，就算空（投影层丢掉这一块），绘制层再兜一次「一组里没有可见文字就不画卡」。

## 2026-11-03 — 空代码卡：两头都堵上

- 行内代码（`` `chat-status.lisp:37` ``）只带 `:code`，**不**带 `:code-block` —— 实测
  节点属性是 `(:CODE T)`，代码卡那一组认的是 `:code-block`，所以行内引用本来就不该出框。
  真正出框的是**围栏代码块**（`:CODE-BLOCK :CODE-FIRST :CODE-LANGUAGE "lisp"`）。
- 所以空卡只可能来自「围栏里没内容」。两头各加一道：
  1. 投影层 `CHAT-EMPTY-CODE-BLOCK-P` 的判空放宽到**不可见字符**（NBSP 160、零宽空格
     8203、BOM 65279）—— 只有这种字符的围栏 `STRING-TRIM` 认不出来，照样画出空卡；
  2. 绘制层 `CHAT-PRESENTATION-DRAW-CODE-CARDS` 再兜一次：一组里**没有一行有可见文字**
     就不画卡（否则只剩语言标签和「复制」按钮）。
- 审计：`check-chat-document` 51、`check-chat-presentation`、`check-chat-surface` 50 全绿。

## 2026-11-03 — 上下移动跳过「落不了位」的行

- 有的行**没有盒**（空代码卡、只剩装饰的行）：`LAYOUT-POSITION-AT` 对它给 NIL，
  上一版把它当成「走到头了」，`%DOCUMENT-SURFACE-MOVE-DISPLAY-ROW` 原样返回 ——
  光标就卡在那里下不去（用户 2026-11-03 报「卡在蓝色气泡那里无法继续往下」）。
- 改：往上下**逐行找第一个能落位的行**，找到才停；一行都找不到才原地不动。
- 审计：`check-document-surface` 91、`check-chat-surface` 50、`check-caret-repaint` 3、
  `check-typeset-surface` 19 全绿。

## 2026-11-03 — 空的代码块不再画成空卡

- 一对围栏、里面什么都没有（` ```lisp `/` ``` `）照样会被画成一张卡：左上角语言标签、
  右上角「复制」、正文一片空白。想代码时先敲一对围栏再填内容，中间那段就是空的
  （用户 2026-11-03 报「对话框里莫名有一个空的 lisp 代码框」）。
- 改：`CHAT-MESSAGE-MARKDOWN-BLOCKS` 直接丢掉**空代码块**（`CHAT-EMPTY-CODE-BLOCK-P`），
  连它那一截留白也不再占。有内容的代码块照旧。
- 审计：`check-chat-document` 49 → 51 项 —— 空代码块不产生块、有内容的照旧保留。

## 2026-11-03 — 总账那一行不再压在用户气泡上

- 绘制层是拿**一行第一个盒的节点属性**认消息的（`CHAT-PRESENTATION-LINE-ATTRIBUTES`）。
  过程串总账行的第一个盒是**图标**（行内对象），而盖章时只给文字 run 盖了
  `:MESSAGE-FIRST` —— 图标那颗没有，于是这一行被当成「同一条消息的后续行」，**拿不到
  消息间距**，贴在用户气泡下沿上，看着就是压在蓝框里（用户 2026-11-03 报）。
- 改：总账行按盒子顺序盖章，第一个盒（图标）带 `:MESSAGE-FIRST`。实测该行 y 从
  42.1 挪到 46.1（4px 过程间距）。
- 审计：`check-chat-document` 48 → 49 项 —— 总账那一行的图标带 `:MESSAGE-FIRST`。

## 2026-11-03 — 文档瘦身

- 归档/历史/参考不再以散文件留在工作树：`archive/` 的旧计划、`history/` 的逐日
  日志、`reference/` 的论文源码各打成一个 tarball（内容与归档前逐字节一致），
  索引仍保留入口；`tasks/DM1` 也一并收进归档包。
- `documentation/`：122 个文件 / 1.5 MB → 53 个文件 / 848 KB。
- 全仓的旧路径引用改成指向压缩包；`check-doc-facts` 与 Markdown 链接检查通过。

## 2026-11-03 — 0.3.0 发布

- 核心与九个包（markdown/math/image/link/smex/eikon/pdf/ebib/latex）的 `:version`
  统一为 **0.3.0**；内置主题与 `eikonal.typesetting` 同步。运行时 API 仍是 **13**。
- 主要变化：document 模型的聊天外观收口（Markdown 样式/气泡/代码卡/表格/行内
  chip）、xref `M-.` / `M-?` / `M-,`、API v13 单冒号收口、ED1 editor-edit、AM1
  动作空间档、LF1 大文件拆分与 size ratchet、image 0.3.0 的 APNG 文档内播放。
- 发布说明见 [documentation/releases/0.3.0.md](documentation/releases/0.3.0.md)。

## 2026-11-03 — document 模型的聊天外观收口（Markdown 样式/气泡/代码卡/表格）

- 用户报「很早以前和 dsh web 对过一次，换了 document 模型之后又变了」。根因不是主题
  数据，是 **typeset 路径没接 style-context**：document surface 排版时不把节点的
  `:BOLD` / `:ITALIC` / `:CODE` / `:HEADING-LEVEL` 翻成 text style，标题、加粗、斜体、
  行内代码/代码块全部按正文的字体量、按正文的字体画 —— Markdown 看起来回到纯文本。
  现在 `DOCUMENT-SURFACE-LAYOUT` 把 `TEXT-ATTRIBUTES-TEXT-STYLE` / `-INK`（与直接渲染器
  同一套规则）作为 `:STYLE-CONTEXT` 交给 `TYPESET-DOCUMENT`；标题字号、等宽宽度进了
  盒宽/行高，绘制与度量不再各说各话。
- **滚到底时气泡/代码卡/表格/时间全不见**：`CHAT-PRESENTATION-VISIBLE-P` 拿已经含
  `-SCROLL` 的窗格坐标去和版面 `SCROLL` 比，滚动之后所有行都判成不可见。现在按
  `0..PANE-HEIGHT` 比；滚动只用来算绘制原点。审计加了「滚到底用户气泡仍可见」。
- **一张代码卡盖住整篇**：分组把不连续的代码行并成一组，卡片的矩形从最上面一块代码
  一直拉到最下面一块，中间的用户气泡/正文全被灰底罩住。现在代码卡/表格只并**连续**
  行；代码块另有 `:CODE-BLOCK`/`:CODE-FIRST`（markdown 包标记），行内代码不再被当成
  代码卡的一行；没有语言标签的代码块也有 `code` 抬头，不再把内容顶到卡片上沿。
- **表格竖线对不齐**：document 节点按字符数补空格，汉字（2 列）被当成 1 列。现在按显示
  列宽算（`MARKDOWN-STRING-COLUMNS`），表头/表体竖线落在同一列。
- **行内代码**：dsh web 是 chip；`markdown-code-inline` 默认/亮/暗/高对比 face 补一层
  很淡的底色，document surface 在文字后面铺出来（块级代码不铺，避免叠在代码卡上）。
- 用户气泡右沿留出 padding：以前文字按整幅宽右对齐，气泡被顶到窗口边（右边一个像素
  留白都没有）；现在 `align-width` 让出 `padding-x`，气泡外沿落在页区右沿。
- 代码卡/表格的「复制」不再打架：表格上方留 30px 给按钮；代码卡抬头从「有语言才画」
  改成始终画（无语言写 `code`）。
- LF1：绘制层从 `chat-presentation.lisp` 拆到 `chat-presentation-paint.lisp`（气泡/
  代码卡/表格/时间/复制），原文件只留分组与段落样式；size ratchet 下调。
- 审计：`check-chat-presentation` 17 → 24 项 —— 标题比正文大、代码块等宽、行内代码
  等宽 + chip、两块代码不并卡、CJK 表格竖线对齐、滚到底气泡仍可见。

## 2026-11-02 — 展开/收起过程串之后立刻整块重画

- 用户报「展开总折叠框之后看不见，光标滑过的地方才显示出来」。折叠开关改的是**节点
  数量**（一行总账 ↔ 好几条成员），而刷新走的是「按坏掉区域重放输出记录」那条路 ——
  展开后那一块留在屏幕上的是旧内容，要等光标局部重绘把它覆盖掉。
- `CHAT-SURFACE-TOGGLE-FOLD` 在整串展开/收起之后，除了重建投影，还**立刻整块直画一遍**
  （`DOCUMENT-SURFACE-REPAINT-RECT` 走的是直接绘制、不经输出记录重放）。
- 审计没法直接量「看不见」这件事（离屏镜像是同一套绘制路径），这一条靠真窗验收。

## 2026-11-02 — 思考过程并成一个总折叠框（次数 + 总用时）

- 相邻的思考 / 工具调用 / 工具结果并成**一项**：折起来只画一行
  `已完成 · 3 次工具调用 · 5 条消息 · 用时 12.3 秒`，Tab 展开才逐条列出。以前一条一行，
  空思考、空 bash 也各占一行，过程一长就刷屏（用户 2026-11-02 报）。
  - 分组直接用 `CHAT-TRANSCRIPT-ITEMS`（原本就有，只是旧的文档投影没用它）；展开状态由
    界面按「串里第一条消息」记（`*GROUP-EXPANDED-P*` ← `CHAT-GROUP-EXPANDED-P`）。
  - `bash` 与 `bash 结果` 仍然并一行，展开后才一并在串里列出来。
- **空消息不占行、也不算条数**：正文去掉空白是空的思考 / 工具结果直接跳过
  （`CHAT-MESSAGE-BLANK-P`）。
- **过程行不再显示每一步的耗时**（用户 2026-11-02 要求）：用时只在过程串那一行报总数，
  取各步 `:DURATION` 之和，没有就用首尾时间戳的差。
- Tab：光标落在过程串那一行上时翻**整串**（节点属性 `:GROUP`），落在普通消息上仍翻那一条。
- 审计：`check-chat-document` 46 → 48 项 —— 相邻过程消息并成一行（带总用时）、空思考
  不占行也不算条数；`check-chat-surface` 50、`check-chat-fold` 63 仍全绿。

## 2026-11-02 — 切回对话区留在原处、滚轮能用了

- **切回对话区不再跳回末尾**：`CHAT-TRANSCRIPT-BUFFER-FOCUS` 跟底时无条件把光标放到
  文档末尾（本意是修「光标停在开头、人在底部看不见」）。现在先看**光标是不是已经看得见**
  （`DOCUMENT-SURFACE-CARET-IN-VIEWPORT-P`）：看得见就保持原处，看不见才挪 ——
  人在对话区里把光标挪到上面某一行，去输入框打一句再按 M-↓ 回来，不会再白挪一遍
  （用户 2026-11-02 报）。
- **滚轮**：`HANDLE-EVENT` 里写成 `(let ((button ...) (delta (cond ((= button ...)))))` ——
  `LET` 的初值在**外层**作用域求值，`button` 还没绑上，滚轮事件一进来就
  `The variable BUTTON is unbound`，整个滚轮不工作（用户 2026-11-02 报）。改成 `LET*`。
  顺手把方向掰正：上滚 = 看更早的内容 = 滚动量变小（原来反着，surface 与 document
  窗口两处一致改）。
- 审计：`check-chat-surface` 47 → 50 项 —— 滚轮上滚滚动量变小、下滚变大、切回对话区后
  光标留在原处；原来那条「光标落在文档末尾」改成「光标一定看得见」（新规则的真正不变式）。

## 2026-11-02 — 折叠行上按上下换行，不在行内横跳

- 折叠行（图标 + 「思考」 + 摘要）在文档里是**同一行的几个节点**。上下移动以前是拿
  「光标格的 ascent/descent」去凑目标 Y，而折叠行里图标、标题、摘要的盒子高度各不相同、
  行高又不等于任一个盒子的高度 —— 算出来的 Y 还落在**本行内部**，方向键于是变成在本行
  里横着挪（用户 2026-11-02 报）。
- 现在直接取**相邻的行盒**（`LAYOUT-LINES` 里当前行的前 / 后一个），目标 Y 取那一行的
  中部。行与行之间可能有空行留下的缝，所以不用 `LAYOUT-LINE-AT-Y` 去猜 —— 它对着缝会
  返回 NIL，正是上一版「按了没反应」的原因。到了第一行 / 最后一行就**原地不动**（退回
  按节点跳会横着跳到同一行的下一个 run 上）。
- 实测（真 frame，折叠行 + 空行）：光标 y 2093 → 2051 → 2009，每次正好一行。
- 审计：`check-chat-surface` 46 → 47 项 —— 「折叠行上按 ↑ 换到上一行（不是行内横跳）」。

## 2026-11-02 — 折叠行转淡、工具调用并成一行、上下移动不再卡

- **折叠行整行转淡**：标题（「思考」「bash」）、行首图标、正文预览一起用主题 `shadow`
  face。以前只有预览是灰的，标题还按正文色加粗 —— 一行里两件事读起来是两个分量。
  图标要走 `CHAT-DRAW-ICON-OBJECT` 才知道用哪个墨色（图标是画的，不带 `:ink` 属性）。
- **工具调用与它的结果并成一行**：`bash` 与 `bash 结果` 原来是两行，步骤一多就刷屏。
  现在紧跟其后的结果不单独成行，一行就是「bash」；Tab 展开时结果的正文接在下面
  （结果的标题不再重复，展开状态跟着那条调用走）。用户 2026-11-02 要求照 dsh web。
- **上下移动光标不再卡**：`REPAINT-PANE-RECTS` 已经把介质裁到那两块矩形，但**裁剪只丢
  像素、不省 CPU** —— 显示函数还是把整个可见视口的盒画一遍。现在重绘时把坏掉的那条带
  （`*DOCUMENT-SURFACE-CLIP-BAND*`）交给 `PAINT-TYPESET-LAYOUT` 的 `CLIP-Y0/CLIP-Y1`，
  只画那几行。实测一次上下移动 **9~13ms → 0.2~0.3ms**（12 组会话、60 条消息）。
- 收窄重绘区域那次**把符号写反了**：窗格 Y 换成版面 Y 是 `pane-y - INSET + SCROLL`，
  写成 `(- band INSET SCROLL)` 会整整差 2×SCROLL —— 滚动之后一按方向键，画的是别处的
  行，擦掉的那几行没人画回来，看上去就是「文字被擦掉」。（未滚动时两者恰好相同，
  所以只看没滚动的窗口看不出来。）
- 审计：`check-chat-surface` 43 → 46 项 —— 滚动之后 ↑ 真的挪了光标、局部重绘与整块重画
  **逐像素一致**（把符号写反，这条立刻红：19 行像素不同）。`check-chat-*` 全绿
  （document 46、fold 63、presentation、questions 47）；
  `check-caret-repaint` 仍逐像素比对「局部重绘 vs 整块重画」，确认收窄之后画面没有变。

## 2026-11-02 — 行尾敲空格光标跟着走

- 用户报「输入框里敲空格光标不动，要再敲一个别的字空格才显现」。根因在排版层：
  断行时**行尾空白被裁掉**（`%TRIM-TRAILING-WHITESPACE`，行宽本来就不该算它），于是
  「空格之后」这个位置在版面里没有盒、`LAYOUT-CARET` 只能落到行尾那一格 —— 行尾的
  空格宽度是 0，光标自然不动；下一个字进来，空格不再在行尾，才「跳」过去。
- `LINE-BOX` 多一个 `TRAILING` 槽，装被裁掉的那串空白盒（不占行宽）；`LAYOUT-CARET`
  在普通盒里找不到位置时到里面去算 x。断行、复制行（`%CLONE-LINE`）两条路都带上它。
  行宽、两端对齐、命中测试都不受影响 —— 只多了一个「光标能落进去」的位置。
- 端到端实测（真 frame、真键盘事件）：输入框里敲 `a ␣ b ␣ ␣`，光标块 x 依次
  10 → 19 → 28 → 37 → 46 → 55，每一步都走一格。
- 同一处还有**行首**与**整行只有空格**两个情形：`%WRAP-BOXES` 在行首把空白盒直接丢掉
  （换行点那个空格确实属于上一行），于是输入框是空的、或在开头敲空格时，位置又落回 0；
  整行只有空白时更糟 —— 盒一个不剩，连行都没有，光标连 y 都没有。现在段落**第一行**的
  行首空白保留（换行之后的仍然丢），只剩空白的行也照样建行（高度从空白盒取）。
- 审计：`check-typeset-surface` 17 → 19 项 —— 行尾一个空格走一格、两个空格走两格。

## 2026-11-02 — 折叠行改成「标题 · 正文第一行…」、回合结束写「用时」

- 折叠**不再另起一行写「…（已折叠，Tab 展开）」**：那一行占地方又不带信息。现在摘要
  直接接在标题后面 —— `思考 · 让我先读一下 document-surface-hit-test.lisp，看看…`，
  和 dsh web 一样（用户 2026-11-02 要求）。
- 摘要按**面板宽度**截断并补省略号：先量「图标 + 标题 + 耗时」占多宽，剩下的宽度里二分
  找最长放得下的前缀。不能按「字数 = 剩余像素 / 一个字符宽」算 —— 中英混排时汉字是两格，
  按 ASCII 宽算会多出一倍、整行折到第二行。宽度量不出来时退回 48 字。
- 摘要是**淡色**（主题 `shadow` face），标题仍是粗体：一行里两件事，不能一个读法。
- 没有聊天外观主题（纯文本档）时，摘要接在角色行后面 —— 否则折叠起来只剩一个
  `Assistant (Reasoning)`，什么也看不出来。
- 回合跑完，状态行**一定**写「用时 N 秒」。以前只有完全没有其它统计（假后端）时才写，
  真回合只看到步数 / 速度 / token / 缓存 / 上下文 / 结束时间 —— 与 dsh web 的统计行不
  一致（用户 2026-11-02 报）。现在紧跟在步数后面：
  `3步 · 用时 45.6 秒 · 12.3 tok/s · 1.5k tok · 缓存命中38% · 上下文19% · 14:32`。
- 审计：`check-chat-document`「折叠只留第一行摘要（第二行与那行提示都不出现）」；
  `check-chat-surface` 42 → 43 项（摘要淡色、长摘要按面板宽度截断补省略号）；
  `check-chat-status` 加「收尾那行写用时」。

## 2026-11-02 — 提问的选择框看得出选中了哪一项

- 用户报「选择框没有光标选择，出现时像卡死一样，只能凭感觉敲 1,2,3 回车」。按键、回车、
  高亮状态其实都是通的（合成按键验过：↓↓ 回车取到第三项），看不见的是**高亮**：
  选择框那一行只带了 `:bold`，而等宽字体没有真正的粗体面时 `:BOLD` 画出来和常规一模一样
  （实测两行墨量 151 : 151）；行首那个 `▸` 在 26px 下只有 24 个像素，几乎看不出来。
- 高亮那一行现在铺**选区底色**（`DOCUMENT-SURFACE-SELECTION-INK`，与文字选中同一套颜色），
  并保留加粗。
- 迷你缓冲那一行加「当前：X」，挪一下高亮就跟着变 —— 第二条反馈通道，也方便判断按键到底
  有没有到。
- 审计：`check-chat-surface` 37 → 41 项 —— 高亮行铺了底色、底色跟着挪、以及**端到端**
  跑一遍真问答循环（摆出选择框 → 合成按键 ↓↓ 回车 → 答案是第三项）。

## 2026-11-02 — 点对话区能把光标放过去

- 用户报「鼠标点击不能把光标移动到对话框」。点击本身是好的（`DOCUMENT-SURFACE-CLICK`
  命中测试 + 设光标），坏在**焦点**：`DOCUMENT-SURFACE-PANE` 那条 `:before`
  （`CHAT-INPUT-LEAVE`）不看点的是哪块窗格，一律把 `FRAME-CHAT-INPUT-ACTIVE` 与
  `FRAME-CHAT-TRANSCRIPT-ACTIVE` 都摘掉；而 `DOCUMENT-SURFACE-CARET-SHOWN-P` 只在
  transcript-active 为真时才画对话区那根光标。于是点一下对话区：模型里光标动了，屏幕上
  不画，方向键也不再归它 —— 看上去就是「点不动」。
- `CHAT-TRANSCRIPT-SURFACE-PANE` 的 `:after` 现在把焦点接回来（只重画输入框与对话区两块，
  不整帧重画）；`CHAT-INPUT-LEAVE` 那条 `:before` 也跳过对话区，省掉一次多余的整帧重画。
- 顺带：`LAYOUT-POSITION-AT` 只在点**落在某个盒子里**时回答位置，对话区底下一大片空白
  因此点不动。新增 `DOCUMENT-SURFACE-POSITION-AT-PIXEL-NEAR`：行尾右边落到行尾、最后一行
  下面落到正文末尾（Emacs 的规矩），点击走它。
- 审计：`check-chat-surface` 34 → 37 项，新增三条 —— 点对话区之后焦点仍在对话区（光标
  画得出来）、光标落在点中的字上、点正文下面的空白落到正文末尾。把 `:after` 拿掉这三条
  里的第一条就红。

## 2026-11-02 — 光标移动不再留残影（局域重绘要擦底）

- 用户报「光标在对话区移动，滑过的地方光标不消失，显示的字像有重影」。原因是
  `DOCUMENT-SURFACE-MOVE-CARET` 在上一版从「整块重画」换成「只重画新旧两块光标矩形」
  （5~16ms → ~1ms）之后，`REPAINT-PANE-RECTS` 只裁剪、只跑显示函数：**擦底那一步属于
  `HANDLE-REPAINT`**，而它故意绕开了那条路（那条路对普通 pane 不通）。于是上一帧画在
  矩形里的像素原样留在屏幕上 —— 每挪一格留下一个蓝方块，正文又画在自己的残影上。
- `REPAINT-PANE-RECTS` 现在先按 `MEDIUM-BACKGROUND` 把重绘矩形填成窗格底色（与
  `HANDLE-REPAINT` 同源，`COMPOSE-OVER … +BLACK+`）再画。动画行内对象缩小/换帧时留下的
  脏像素一并修好。
- 有选区锚点时改回整块重画：光标一动，变的是 MARK..光标之间**整段**选区，只重画两块
  光标矩形会留下旧选区。
- 同一处还有第二个错：`DOCUMENT-SURFACE-CARET-RECT` 直接拿 `LAYOUT-CARET` 的 X，少加了
  左边 `+DOCUMENT-SURFACE-INSET+`（12 像素）的留白，矩形比真正画出来的方块左移一格：
  重画时**新**方块被裁掉右边一截，**旧**方块右边留下一条 10 像素的影子。往右移时下一个
  矩形恰好盖住那条影子，往左移时就留在屏幕上（用户反馈「从左往右没有残影，从右往左
  有」）。现在矩形与 `DOCUMENT-SURFACE-DRAW-CARET` 同源，都走
  `DOCUMENT-SURFACE-CARET-PIXELS`。
- 第三个错在**裁剪区设在哪个介质上**：`SHEET-MEDIUM` 对输出记录流出两种答案 —— 正在记录
  时给 record-context 的介质，`REPAINT-PANE-RECTS` 在 `:record nil` 下画时用的是窗格自己的
  那个。以前在 `:record` 还开着时取介质、设裁剪区，于是裁剪落在没人画的介质上，**等于没裁**：
  每按一次方向键就把整个窗格重画一遍，正文叠在自己的残影上，越动越粗（用户反馈「光标好了，
  文字仍有重影」）。现在裁剪区在 `:record nil` 之下设，且在 `REDISPLAY` 之外——
  `REPAINT-PANE-RECTS` 因此真的只碰那一小块。
- 擦底与裁剪覆盖**同一个矩形**（取所有矩形的包围矩形，比裁剪区左右下各多要一像素，填充
  矩形的半开边界不会漏一列）。以前两块相距较远时「只擦两端、却把中间也重画一遍」，中间
  照样叠影（审计实测 84 个像素）。
- 审计：新增 `check-caret-repaint`，三条断言 —— 旧格子不留光标蓝、新格子里画上光标、
  **连移四次之后逐像素不比整块重画更暗**（修好之前：旧格子 52 个蓝像素、正文多出成千个
  更暗的像素；修好之后：0 与 0）。已接进 `check-all.sh --full`；`check-document-surface`
  加一条「光标矩形盖住画出来的方块」断言（90 → 91 项）。
- 真窗复现（SDL offscreen + 镜像像素回读）：连按五次左移后再和整块重画比对，**变化像素 0**。

## 2026-11-02 — image 0.3.0：APNG 文档内播放

- `eikonal.image` 升到 **0.3.0**（核心与其余包仍 0.2.1，API 仍 11）：
  APNG chunk 解析、每帧重建成独立 PNG、按 offset/dispose/blend 合成、共享动画
  缓存（128 MiB / 16 个）、单动画 64 MiB / 2000 帧上限、坏文件/超预算退回静态首帧。
- 播放：第一次绘制启动时钟，无限循环回绕、有限循环停最后一帧，暂停/恢复/重播；
  `*image-animation-enabled*` 可全局关闭。
- 文档面：`eikonal.editor.base` 新增 `animated-inline-object-p` /
  `-frame-token` / `-next-delay` 协议与 `paint-typeset-layout :object-sink`；
  document surface / document window 只重画动画图片矩形（20fps 上限），
  不重排整页；APNG 第一次绘制默认异步解码。
- 命令：`image-toggle-animation-at-point`、`image-restart-animation-at-point`；
  `reload-image` 重置动画并回到第 0 帧。
- 测试：`eikonal.image` 新增 `check-image-apng`、`check-image-render`；
  eikonal 审计新增 `check-image-animation-render`。文档同步 `image.md` / `status.md`。
- 聊天直接复用：折叠状态/相邻分组本来就走核心 `eikonal.fold`（`fold-state` /
  `fold-group-adjacent`），审计加了「与直接调用结果一致」的钉子；状态行鲸鱼改为
  直接播 `eikonal.image` 解出的 `assets/running-whale.png`（28×28、60 帧、50ms，
  按状态墨色染蓝），没有 image 包/资源时才退回原来的向量帧。

## 2026-11-01 — 0.2.1 发布：撤销归属、tree 注解、保存权限、线程交接、插件生命周期

- 核心与九个包（markdown/math/image/link/smex/eikon/pdf/ebib/latex）的 `:version`
  统一为 **0.2.1**；内置主题与 typesetting 同步。运行时 API 仍是 **11**。
  发布说明见 [documentation/archive/releases/0.2.1.md](documentation/archive/releases/0.2.1.md)。
- 撤销：`undo-amalgamating-command-p` 认全三个打字命令（line view / document
  surface / 聊天输入框），连续打字重新合并成一个条目；会话撤销归属改记在
  `document-transaction-owner` 上，不再有每 session 的本地栈 —— 一条命令里多次
  `session-edit`（如 `M-r` 全部替换）不会再让后续 `C-_` 卡死。
- tree backend 的 run 内编辑（直接改 `session-edit`）会按 run 内偏移平移注解，不再
  把覆盖该 run 的 `:PRESENTATION` span 折叠掉；与 buffer backend 行为一致。
- `document-object-details` 对**文档里真正的对象**（`FORMULA`）生效，`:formula-path`
  不再永远为空；platform 节点摘要先问节点、再问对象。
- 原子保存保留原文件权限位（`0600` 不再变 `0644`），并通过 `truename` 更新符号链接
  指向的文件而不是替换链接本身；缓冲区与 tree document 共用
  `call-with-atomic-output-file`。
- 平台查询：`:buffer` / `:selection` / `:node-at-point` / `:document` 等帧局部 op
  在聊天桥里走 `editor-call-on-frame`，不再由回合线程直接读 Cluffer/document。
- 聊天：`chat-begin-turn` 落盘失败不再把会话卡在 `:RUNNING`；会话落盘的目录创建
  进入 handler-case。工具结果行跨拍保留工具名；消息耗时进入渲染缓存键。
- 插件生命周期：hook 快照改在 ASDF 加载**之前**取；没有快照时不再
  `clear-hook`（不误删用户 hook）；`unload-package` 即使没加载成功也调 teardown；
  eikon 的 teardown 撤 `:embedded-document`；markdown 精确摘掉自己挂的
  `before-save-hook`。清单 API 版本：math/image/link/markdown/pdf → 11。
- `document-node-capability` 不再硬编码 `:link` / `:image`：kind → 能力由插件在
  `register-document-object-kind … :capability` 时登记。
- PDF 围栏：没有页面文件时 root 回退到 cwd（不再 fail-open）；core 保留 page/dpi
  前置校验。
- 审计：新增 `check-session-undo`、`check-tree-annotations`；扩展
  `check-package-runtime`（hook 生命周期、失败加载、formula details）、
  `check-file-io`（权限/符号链接/原子失败）、`check-chat-store`（落盘失败）、
  `check-chat-harness`（两把锁）、`check-chat-input`（多行光标）、
  `check-chat-stream`（跨拍工具名）、`check-chat-render-cache`（耗时键）、
  `check-platform-page`（root 回退）、`check-extension-neutrality`（源码扫描、
  provider 错误文案、kind→能力登记）。

## 2026-11-01 — 插件扩展协议（阶段 0–5）：kind 自注册、API v11、face 归位、provider、resolver、legacy 表

- core 不再定义 `math-formula-object` / `image-object` marker，也不再内置
  `:math-formula` / `:image` kind；core 只剩 `:plain-text` / `:rich-text` /
  `:foreign`。公式和图片由各自包定义类、回答 `document-object-kind`，并在加载时
  调用 `register-document-object-kind` 登记；`unload-package` 时撤登记。
- 新增 `document-object-details` 泛型：platform 节点摘要把扩展自己的字段并入结果；
  math 用它在 `formula-node` 上给 `:formula-path`，core 不再
  `(find-package :eikonal.math)`。platform 摘要同时增加通用 `:object-kind`。
- `eikonal.pdf` 的 `pdf-page` 不再继承 core 的 `image-object`；它只是内部渲染对象，
  `pdf-image` 继续自带 `:pdf-image` kind。
- 运行时 API **10 → 11**；删除 `eikonal.api` / `eikonal.document` 的
  `math-formula-object` / `image-object` 导出。清单 API 版本不变，低版本包照旧加载。
- 审计更新：`check-document-model`、`check-foreign-objects`、`check-package-runtime`、
  `check-platform-query`；新增 `check-extension-neutrality`（core-only、kind 注册/
  卸载、details 默认实现）。`check-document-model` 断言 core 只有三类内置 kind。
- face 归位：`formula` 由 `eikonal.math` 加载时 `defface`，`markdown-*` 由
  `eikonal.markdown/faces.lisp` 定义；core 新增通用 `heading` / `strong`。
  `link` 保留为 core 的通用 UI 色（help/chat/包列表也用），link 对象和
  markdown-link 继承它。`help-title` 不再跨插件继承 `markdown-heading`。
- 平台工具：新增 `register-platform-provider` / `unregister-platform-provider` /
  `find-platform-provider`；`platform-render-page` 按 `:pdf-page` provider 分派，
  core 不再 `(find-package "PDF")`。PDF 包注册渲染函数，并在 teardown 撤登记。
- 旧构造名：`file-io` 删除 `link-package-loaded-p` / `%migrated-constructor-p`
  的 link 分支，改为 `*legacy-constructors*` 数据表
  （`register-legacy-constructor` / `legacy-constructor-target`）；旧 `.eik` 的
  `eikonal.document:make-link` 行为不变。
- resolver 统一：`eikonal.document` 新增 `inline-resolver-context` 与
  `register-inline-resolver` / `unregister-inline-resolver` / `inline-resolver` /
  `call-inline-resolver`；math/image/link 加载时注册 `:math` / `:image` / `:link`。
  markdown 只产出语法 payload，统一包 `inline-object`；chat 删除
  `*markdown-math-resolver*` / `*markdown-image-resolver*` / `*link-node-maker*`，
  改用 `call-with-markdown-context` 把会话目录传给 markdown，图片相对路径不再由
  chat 绑定 `EIKONAL.IMAGE` 包变量。
- 迁移规划与后续阶段见
  [documentation/extension-protocol.md](documentation/extension-protocol.md)。

## 2026-11-01 — 聊天外观改成可加载主题（P1–P3）

- 新增 `eikonal-chat-dsh` 主题（`code/themes/eikonal-chat-dsh/`）：**只设**
  `EIKONAL.CHAT:*CHAT-PRESENTATION*`，不碰配色，可以叠在 light/dark/contrast 或任何
  用户主题上。启动时 `LOAD-CONFIGURED-THEME` 自动叠上它；`disable-theme` 或
  `EIKONAL_CHAT_PRESENTATION=plain` 回到纯文本。
- presentation 数据覆盖：角色行（正文不画、过程行保留）/ 时间位置 / 用户气泡
  （圆角、内边距、82% 最大宽度、右对齐）/ 代码卡（语言头、圆角、底色、边框）/
  表格框（表头底色、外框）/ 过程行图标与标题·摘要 / 消息间距。
- 核心只加通用挂点，不认 dsh：
  - `code/chat/presentation.lisp`：`*chat-presentation*` 与访问器、过程行图标对象；
  - 摊平投影补 `:KIND` / `:TOOL` / `:TIMESTAMP` / `:CODE-LANGUAGE` /
    `:TABLE-ROW` / `:TABLE-HEADER`，角色行/内联时间按主题取舍；
  - `document-surface-pane` 加 background/foreground/paragraph-style 三个钩子；
  - `typeset-document` 加 `:paragraph-style`：按组限宽/右对齐/留间距，用户气泡的
    文字、光标、命中都在正确位置（不是画一层假背景）；
  - GUI 画气泡、代码卡、表格框、右侧时间、过程行图标；代码卡/表格右上角的
    “复制”按钮有 hover 高亮与点击命中区，推进 kill ring。
- `eikonal.markdown`：围栏代码带 `:CODE-LANGUAGE`，表格行带 `:TABLE-ROW` /
  `:TABLE-HEADER`（数据提示，不决定画法）。
- 修三个内置主题的 `custom-theme-set-faces` 在 `chat-code` 那行提前闭合：后面的
  `chat-code-header` / `chat-code-border` / `chat-table-*` 以前只是顶层引号表，
  根本没注册。
- 审计：新增 `check-chat-presentation` 17 项（气泡/代码卡/表格颜色、用户行右对齐、
  过程行图标、复制命中区、纯文本回落）；`check-theme` 39 → 43 项（聊天 face 真的
  注册、presentation 随主题启用/停用）。
- 完整 `make check`、`make audit` 84/84 全过。

## 2026-11-01 — 光标格查找按行区间定位

- `DOCUMENT-SURFACE-CARET-CELL` 以前每次重画都从头扫 `LAYOUT-LINES`；聊天长会话跟底
  时光标在文档末尾，等于每帧扫全篇。新的 `layout-line-range-for-node` 用二分 + 折行
  回溯给出节点可能覆盖的行区间，只扫那几行。
- `check-layout-perf` 加一条行区间断言（23 项），`check-document-surface` 90 项、
  `check-typeset-surface` 17 项仍全过。
- 完整 `make audit` 83/83。

## 2026-11-01 — 注释与文档跟上 T8d（去掉 view 层残留）

- `show-buffer` / `close-buffer` / `frame:windows` / `frame:buffers` / `set-buffer-mode` /
  `theme-refresh-view` / `make-chat-rack` 的 docstring 与注释还在描述已删除的
  `ATTACH-VIEW` / `BASE:VIEWS` / `HIDDEN-VIEW-OF` / `MAKE-VIEW-FOR-BUFFER`；改成
  session/surface 的说法。
- `main-surface.lisp` 文件头与 `open-main-document-surface` 的 docstring 改成 T8d 后的
  现状；后者原先有一个游离字符串（docstring 位置错位，函数实际没有 docstring）。
- `roadmap.md` 不再把 `mode-document-surface-class` / `:view-class` 写成当前 API；
  `status.md`、`dev/audits/README.md` 的审计数改为 83（82 `.lisp` + 1 `.sh`），
  `chat.md` 的对话区改成 surface-only。
- `manifest.lisp` 的 API 版本说明补到 v10。
- 完整 `make check`、`make audit` 83/83、`make packages`、`make workspace`、
  `make archive` 全过。

## 2026-11-01 — 回合线程登记先于子线程开跑

- 父线程持 `*CHAT-REGISTRY-LOCK*` 创建回合线程并先写好 `CHAT-SESSION-TURN-THREAD`；
  子线程第一步也要拿同一把锁，因此不会抢在登记之前开跑或收尾，`SHUTDOWN-CHAT` 不再
  可能读到 NIL 而漏 `join`。
- 收尾只在槽里仍是**自己**时清空，避免上一回合的线程把下一回合的登记清掉。
- `check-chat-input` 12 项全过。

## 2026-11-01 — 聊天关窗清理按正确的表键；删掉过时的 surface 开关

- `*CHAT-TRANSCRIPT-SNAPSHOTS*` 按转录缓冲区索引，但 `CHAT-FORGET-FRAME` 以前拿
  input buffer 和 frame 去 `remhash`，两个键都不存在，清理是空操作。现在按
  `FRAME-BUFFER-ORDER` + 输入框缓冲区逐块摘，并去掉重复的空循环。
- 删除 `*CHAT-TRANSCRIPT-SURFACE-ENABLED*`：旧自绘窗格已随 T8c-3③ 删除，这个开关
  置 NIL 只会让转录区空白，不是降级路径；`MAYBE-ENABLE` / `ENABLE` / 滚动命令的
  docstring 与 `documentation/chat.md` 同步。
- `check-chat-surface` 改为断言 surface 窗格默认已创建（30 项全过）。

## 2026-11-01 — editor-document 对 `.eikon` 报告真实脏状态

- `platform-document-summary` 的 `:modified` 以前只调 `BUFFER-MODIFIED-P`；它只接受
  buffer，tree document（`.eikon` / `.eik`）会报错并被 `IGNORE-ERRORS` 吞成 NIL，
  `editor-document` 工具因此对页面永远报「未保存 NIL」。
- 新增 `PLATFORM-DOCUMENT-MODIFIED-P`：buffer 走页面对比，tree document 走
  `TREE-DOCUMENT-MODIFIED-P` 的落盘快照，帮助/聊天投影给 NIL。
- `check-platform-query` 增加 tree document 干净/改过、buffer 存盘后/改过四条断言
  （100 → 104 项），完整 `make audit` 83/83。

## 2026-11-01 — CLIM 字符宽度缓存加上限

- `*CLIM-CHAR-WIDTH-CACHE*` 按 `(text-style . char)` 累积；多字号/多语言长会话会持续
  增长。超过 65536 条整表丢掉重算，与整段 measure-run 缓存同一策略。
- 完整 `make audit` 83/83。

## 2026-11-01 — 审计契约覆盖 shell，脚本数阈值提高

- `check-audit-contract` 现在同时扫描 `check-*.lisp` 与 `check-*.sh`；shell 脚本要有
  `exit 1` 失败路径，脚本总数阈值从 50 提到 80（当前 87 条）。
- 完整 `make audit` 83/83。

## 2026-11-01 — 覆盖聊天 live answer 的增量尾部

- `check-chat-surface` 25 → 30 项：live answer 增长时 document 复用、前缀节点保持 EQ、
  revision 增加、内容出现；清掉 live 后内容消失。
- 完整 `make audit` 83/83。

## 2026-11-01 — API 外部符号定义审计

- `check-package-runtime` 新增遍历 `eikonal.api` 全部外部符号的断言：每个符号必须
  是函数、变量或类（`GLOBAL-TABLE` / `FUNDAMENTAL-TABLE` 命令表指称除外）。
  之前 `VIEW-BUFFER` 这种“导出了但没定义”的符号只有人工扫描才发现。
- 检查数 142 → 143，完整 `make audit` 83/83。

## 2026-11-01 — 聊天 UI 临时表改弱键

- `*CHAT-INPUT-HISTORY*` / `*CHAT-TRANSCRIPT-SNAPSHOTS*`（缓冲区）、
  `*CHAT-QUESTIONS-CHOICE-RECORDS*`（窗格）、`*CHAT-TRANSCRIPT-FOLLOW*`（frame）
  改为 `:weakness :key`；关窗时 `CHAT-FORGET-FRAME` 仍显式摘掉对应项。
- 完整 `make audit` 83/83。

## 2026-11-01 — 键盘绑定审计的退出码汇总全部失败

- `check-keybindings` 的九组检查各自用局部 `failures` 计数，最后才看全局
  `*failures*`；只靠门禁 grep `失败数 = N` 兜底。现在每组收尾都把局部计数加到
  `*failures*`，退出码本身就能反映全部失败。
- 完整 `make audit` 83/83。

## 2026-11-01 — CLIM 整段度量缓存加上限

- `*CLIM-RUN-CACHE*` 的键是 `(text-style . string)`，长会话/长文档会积累任意多正文
  串；超过 8192 条就整表丢掉，只重算一次度量，不影响正确性。

## 2026-11-01 — 同级包 asd 依赖声明补齐

- eikon / ebib.ui / link / smex 的 `.asd` 补上源码直接使用的 `eikonal.base`、
  `eikonal.document`、`eikonal.chat`、`eikonal.package`、`eikonal.clim`、
  `eikonal.editor` 等系统；不再只靠 `eikonal.api` 的传递依赖。
- markdown 保持 `eikonal.api` / `eikonal.rich-text` 的最小 asd 边界（包运行时审计
  要求可安装语言包不依赖 base/editor 内部系统）；源码里的 `display-message` 改走
  `eikonal.api`，不再直接引用 `eikonal.esclados.minibuffer`。
- 各包测试与 `make packages` 全过（九包 + 跨仓审计）。

## 2026-11-01 — 聊天摘要缓存改弱键

- `*CHAT-SUMMARY-CACHE*` / `*PENDING*` / `*FAILED-AT*` 以消息对象为键，改为
  `:weakness :key`；会话回收后不再被全局摘要缓存拖住，访问仍在摘要锁下。
- 完整 `make audit` 83/83。

## 2026-11-01 — eikonal.api 依赖声明与实现对齐

- `eikonal.api.asd` 不再自称 dependency-free leaf：补上 `eikonal.base` /
  `eikonal.document` / `eikonal.chat`（packages.lisp 直接导入），与 `eikonal.editor`
  一起说明它确实拉 CLIM/编辑器栈。
- `make check` 与 `check-package-runtime` 142 项全过。

## 2026-11-01 — 聊天回合线程可 join；展开状态表改弱键

- `chat-session` 记录当前回合线程；退出时 `SHUTDOWN-CHAT` 等状态收尾后 join，
  还在跑的最多再等 2s。
- `*CHAT-EXPANDED-MESSAGES*` / `*CHAT-EXPANDED-GROUPS*` 改用 `:weakness :key`；
  会话被回收后，展开状态不再被强键一直拖住。
- 完整 `make audit` 83/83。

## 2026-11-01 — 聊天跨线程登记表加锁

- `*CHAT-SESSION-FRAMES*` / `*EDITOR-BRIDGES*` 的登记、摘除与查询统一走
  `*CHAT-REGISTRY-LOCK*`；回合线程和 frame 线程不再并发写同一张 hash table。
- 关窗清理也在这把锁下摘会话→窗口项。
- 删掉 `check-command-layer` 的恒真断言；完整 `make audit` 83/83。

## 2026-11-01 — 模式定义删掉视图/分析器兼容字段

- `define-mode` 不再接受 `:view-class` / `:view-maker` / `:analyzer-class`；再传会报
  未知关键字。T8 后视图/分析器层已删除，这三个字段一直没有消费者。
- `mode` 类删三个槽与 accessor；`describe-mode` / `mode-summary` 不再显示。
- 删 `mode-document-surface-class`（只代理 `:view-class`）；API 同步移除。
- 文档与审计同步；`make audit` 83/83、Markdown 95/95。

## 2026-11-01 — Markdown 包删掉旧语法视图

- `eikonal.markdown` 的 `markdown-syntax-view` / `markdown-view` 只剩未定义的
  forward-referenced 超类，T8d 后也没有消费者；连同 `MAKE-EIKONAL.CLIM.VIEW` 方法
  一起删除。
- `markdown-mode` 不再声明 `:view-class`；显示走 document surface。
- 审计改为断言不再声明；Markdown 96 项全过。

## 2026-11-01 — 关窗时的重画不再把 frame 线程带崩

- 关窗竞态里 gadget 的 `HANDLE-REPAINT` 可能已经 ungraft；`REPAINT-SHEET` 现在在
  检查与绘制之间按 "Sheet ... is not grafted." 放弃本次重画，其他错误照常抛。
- `MENU-BUTTON` / `MENU-BUTTON-SUBMENU` 的重画同时检查 graft 与 port。
- `check-document-surface` 连跑 20/20、`check-main-surface` 5/5。

## 2026-11-01 — 聊天刷新改为增量复用 document / 版面

- 摊平投影按消息缓存已打 `:MESSAGE` 的节点（`*FLAT-NODE-LIST-CACHE*`）；消息内容、
  下标、折叠状态没变时复用同一批节点对象，不再每次刷新复制整篇。
- `CHAT-SESSION-DOCUMENT` 新增 `:DOCUMENT`：给了就原地同步节点；
  `SIMPLE-DOCUMENT` 新增 `SYNC-DOCUMENT-NODES`，只删除/插入非 EQ 的尾巴。
- 主聊天 surface 按会话缓存 document。没有新内容时刷新不增 document revision，
  `TYPESET-DOCUMENT` 直接命中同一 layout；流式时只重排变化的尾部。
- `check-chat-surface` 22 → 25 项，新增 document / revision / layout 复用断言。

## 2026-10-31 — 聊天/编辑区字体回到 26px（T8d 迁移回归）

- 老 `text-pane` 的 `default-initargs` 里有 `:text-style *default-text-style*`
  （`:FIX :ROMAN 26`）；surface 取代它时漏了这条，所有 document surface（聊天输入框、
  对话区、主编辑区、只读文档窗口）都落到 CLIM 的默认 `:SANS-SERIF :ROMAN :NORMAL`
  （字号表里 `:NORMAL` = 18）：比老界面小 31%，字体族也从等宽换成了无衬线。
  用户报「聊天框的字体比老界面小了很多」。
- `document-surface-pane` 补上 `:text-style *default-text-style*`。26 同时是行高
  来源 —— 聊天输入卡片的三行高（`*CHAT-INPUT-HEIGHT*`）本来就按它算，18px 时卡片
  里空一大截。
- 审计：`check-chat-input` 11 → 12 项、`check-document-surface` 89 → 90 项，新增
  「正文是 :FIX / 26px」断言；body-font / heading-font / font-metrics / help / IME
  全绿。

## 2026-10-31 — 修编辑区宽度与光标（T8d 迁移回归）

- **编辑区宽度**：C-x e 打开编辑区时 surface 的 region 还是占位值（0/100），
  `COMPOSE-SPACE` 把它当 max 缓存、布局再把 `change-space-requirements` 的 1039 夹回
  去：编辑器只剩 100 像素宽，正文按 76 像素折行，右边留一大片空白。`SYNC-PANE-WIDTHS`
  现在在重排前按**槽位**把 surface 的 region 摆好并清父级空间要求缓存（与 PLACE-WINDOWS
  同一套分槽算法，分窗也成立）；`check-window-switch` 加五条断言（45 → 50 项）。
- **方块光标**：document surface 的光标从「白色 2px 竖条」恢复成**实心方块 + 反白字**
  （主题 `cursor` face 的 `:background` / `:foreground`，上下留 10% / 5%），格子宽用
  实际排版宽度；空文档按字体 ascent/descent 画光标。原来用 `:foreground`（白）画在白底
  上，等于没有光标。IME 合成串里的光标也改用同一个蓝色。
- **光标按焦点显示**：`DOCUMENT-SURFACE-DISPLAY` 以前无条件画光标，聊天对话区 / 输入框 /
  编辑区会同时亮好几根（聊天面板左上角那块孤零零的蓝方块就是对话区的光标）。新增
  `DOCUMENT-SURFACE-CARET-SHOWN-P`，与 `CARET-SHOWN-P` 同一套规则：字打给谁就只画谁；
  聊天输出面板激活时光标属于对话区那块 surface（迁移后没有别人替它画了）。
- **文档末尾**：`(count, 0)` 是合法位置（行尾/篇末），不再被夹回 `(0,0)`。旧行为下打完
  一个字再打下一个会插到开头（`a`、`b` 得到 `ba`），光标也一直停在最后一个字上。现在
  末尾折成最后一个文字节点的末尾（换行之后仍保留 `(count,0)`，新行不会打成上一行的
  结尾）；`typesetting:layout-caret` 给换行节点/篇末回行尾几何。
- 审计：`check-document-surface` 80 → 89 项（打字顺序、末尾/换行光标、方块颜色、空
  文档）；`check-typeset-surface`、`check-window-switch`、聊天/IME/isearch/help 全绿。

## 2026-10-31 — 0.2.0 发布：旧栈删完、K1 公式写路径、A2/I5 收口

- 核心与九个包版本统一 **0.2.0**；运行时 API **9**；
- M0/T8 完成：聊天输入框/主编区/分窗/帮助/包列表/dired 全是 document surface；
  `view/fundamental`、行缓存视图、文本窗格类、视图工厂全部删除（合计约 5000 行）；
- K1：公式结构编辑走 document 事务，行内公式带子盒路径、作断点单元、增量重排；
- A2：Info 索引段 + `q` 退出；I5：Markdown 本地图片对象化 + 异步解码；
- 发布说明见 [documentation/archive/releases/0.2.0.md](documentation/archive/releases/0.2.0.md)。

## 2026-10-31 — I5 第 2 步：图片异步解码

- `eikonal.image`：图片对象可 `:async`（后台线程解码）；度量走**文件头**，异步对象第一次
  绘制只画占位；解码完成置 `:DONE` 并请求编辑器重画一次；
- `eikonal.markdown`：本地图片默认 `:async t`（老版本回落到同步）；
- 新测试 `check-image-async`（7 项）。

## 2026-10-31 — A2 收尾：Info 索引段 + q 退出

- 目录页新增「* 索引（手册 — 节点）」段：每本手册前 6 个节点、总数封顶 300 行；
  索引行的 RET 直接打开对应节点；
- Info 窗口里 `q` 关窗（`com-info-quit`）；
- `check-info` 16 → 21 项。

## 2026-10-31 — T8d-3 / T8 完成：删除视图胶水（API v9）

- 删除 `line-cache`、`eikonal.clim.view`、`text-pane` 与 `attach-view`/`update-view`
  层；字号常量抽到 `base/ui-scale.lisp`；
- 显示只剩 document surface：`show-buffer`/`set-buffer-mode`/`close-buffer` 全部按
  session/buffer-order 工作；
- API 去掉 `make-eikonal.clim.view` / `line-cache-view`，运行时 API **8 → 9**；
- 旧栈（T8 / M0）收口：聊天、输入框、主编区、分窗、帮助/包列表/dired 全是 surface。

## 2026-10-31 — T8d-2：删除 fundamental 渲染器（API v8）

- `view/fundamental`（~2040 行）删除；分窗只走 surface，`set-buffer-mode` 对 surface
  重建 session；
- API 移除 `fundamental-view` / `line-cache-view` / `text-style-function` /
  `invalidate-layout`，运行时 API 版本 **7 → 8**；
- 退役只测旧渲染器的 10 个审计，IME 审计改测 surface 组合态；
- `eikonal.math`：`formula-commit-edit` 的 ftype 跟上 `&key`（否则 ASDF 的 :error
  失败行为中止整个 math 加载）。

## 2026-10-31 — T8d：主窗格从创建起就是 document surface

- 主编区布局直接造 `document-surface-pane` + `text-mode` 可编辑 session；不再挂
  fundamental 视图，也不再套 scroller；
- frame 单独一块流窗格作标准输出；surface 的 `compose-space`/`resize-sheet` 跟 viewport、
  最小尺寸 0；
- `frame:windows`/`frame:buffers` 补上无视图的主窗格与 `buffer-order`；
- 按键表按 session 模式选（`help-mode` → `help-table`）；只读 session 用缓冲区自己的
  模式（帮助页的 q/RET/链接因此恢复）；
- `open-main-document-surface` 统一返回窗格；`.eikon` 树文档直接开进主 surface；
- typesetting justify 不再对没有空白的行除零。

## 2026-10-31 — M2/I5 第 1 步：Markdown 本地图片对象化

- `eikonal.markdown` 的图片解析器新增默认回落 `MARKDOWN-LOCAL-IMAGE-RESOLVER`：
  路径存在且 `eikonal.image` 已加载 → 返回 `image-object`；http(s)/不存在仍是文本；
- 审计 `check-markdown-images`（4 项，已进 `check-all`）：本地 PNG 变行内对象、
  对象类型正确、http 与不存在路径保持文本。

## 2026-10-31 — T8b-2c 完成：聊天输入框改成可编辑 document surface

- 输入框是 `document-surface-pane` + `chat-input-mode` 的可编辑 session；占位由显示函数画；
- 修掉四个「把每个窗格都当文本窗格」的旧假设：`current-view`（surface 返回 NIL）、
  `move-cursor-to-viewport`/`move-viewport-to-cursor`（surface no-op）、
  `previous-command`（surface 无 pane-mixin 槽）；
- surface 光标变化同步 cluffer point；`chat-input-set-text/clear` 同步 surface 光标；
- `check-isearch` 改读 surface 选区/光标（21 项）。

## 2026-10-31 — A2 第 5 步：`i` 手册内搜索

- `info-search`（纯函数）扫全部节点，返回 `((节点 . 命中行) ...)`；
- Info 窗口 `i` 问词、列出命中（`mode :search`），RET 打开命中节点；
- `check-info` 14 → 16 项（命中节点、结果页行解析）。

## 2026-10-31 — A2 第 4 步：`g` 跳节点与 `l` 后退

- `info-step-node`（纯函数，回绕）与 `info-push-history` 分开可测；
- Info 窗口新增 `g`（问节点名跳转）与 `l`（后退栈）；打开手册/跟随菜单都会记后退点；
- `check-info` 12 → 14 项（节点顺序回绕、后退栈）。

## 2026-10-31 — A2 第 3 步：`.info.gz` 支持

- `info-manual-files` 同时认 `*.info` 与 `*.info.gz`（名字去掉两层后缀，重名去重）；
- `info-read-raw`：gz 用 `gzip -dc` 解压（无 gzip 或失败给空串，不抛异常）；
- `check-info` 10 → 12 项（列出 .gz 手册、压缩文件读得出正文）。

## 2026-10-31 — A2 第 2 步：Info 节点导航

- `info-split-nodes` 按 `^_` 切节点（第一个节点没有前导 `^_`，按 `Top` 处理），取
  `File: …, Node: 名字` 里的节点名；
- Info 窗口有自己的命令表 `info-table`（继承只读 surface 表）：`RET` 跟随菜单行或目录行、
  `n`/`p` 顺序翻节点；`info-line-target` 是纯函数（菜单行→节点、目录行→手册）；
- 审计 `check-info` 5 → 10 项；
- 索引搜索、`.info.gz` 仍未做。

## 2026-10-31 — A2 第 1 步：最小 Info 阅读器（`C-h i`）

- 新增 `code/gui/clim-esa/info.lisp`：扫 Info 目录（`INFOPATH` 或系统默认）里的
  `*.info`，`C-h i` 在只读 document 窗口列出手册，`M-x info-open 手册名` 打开一本；
  Info 文件的 `^_`/`\x1f` 节点标记换成可读分隔线；
- 审计 `check-info`（5 项，已进 `check-all`）；
- 节点跳转/索引/压缩 `.info.gz` 留到下一轮。

## 2026-10-31 — K1c-2b：子盒命中原语

- `inline-object-sub-boxes` / `inline-object-sub-box-source-at`（base + api 导出）：
  按对象的子盒几何做命中，返回子盒 `BOX-SOURCE`；公式点击仍走现有 `n-source` 路径；
- `check-layout-perf` 18 → 22 项。

## 2026-10-31 — K1c-2b 第 2 步（core 侧）：版面接住子盒树

- `typeset-object-box` 新增 `children`（导出 `typeset-object-box-children`）：provider
  返回 hbox 时子盒挂到版面节点上，整盒几何不变；
- inline-object 分支不再要求 CLIM stream，headless 排版也能拿到子盒树；
- `eikonal.math` 的 provider 返回带子盒的 hbox（`7dbdb67`）；
- `check-layout-perf` 14 → 18 项；`eikonal.math` `make test` 全过。

## 2026-10-31 — K1c-2b 第 2 步（math 侧）：公式子式盒带路径

- `eikonal.typesetting` 的 `BOX` 结构新增 `SOURCE` 槽（`BOX-SOURCE`），经
  `eikonal.api` 导出；core 只透传；
- `eikonal.math` 新增 `FORMULA-SUB-BOXES`（`(PATH . BOX)`，几何取自 TeX 盒）；
  测试 `check-formula-inline` 4 项；
- 下一步：provider 返回子盒树 + core 绘制/命中递归。

## 2026-10-31 — K1d：模式不支持行内对象时明确报错（eikonal.math `3d38046`）

- `formula-commit-edit` 不再在 `:insert-object` 被拒时悄悄退回 object-edit；
- 没有 session 的预览/测试路径不变；缺包对象不受影响；
- 文档：formula-nodes.md §3.8、backlog、status 同步。

## 2026-10-30 — K1b-2c：结构编辑改成值式提交（eikonal.math `3e0b00f`）

- 结构命令（replace / insert / delete / wrap / clear-cell / replace-content）用
  `formula-edit-set-expression` 交新表达式，不再原地改公式对象；
- `formula-commit-edit` 支持 `:after`：有 session 换节点（旧对象不动、无需回滚），
  没有 session 才把新表达式装回旧对象走 object-edit；
- 焦点移到提交之后，按进文档的新对象校验路径；
- 验证：`eikonal.math` `make test` 639 项全过；eikonal `make check` 绿；
  `check-layout-perf` 14/0、`check-document-surface` 80/0。

## 2026-10-31 — 平台自省 E6 第一条路径：子进程 cold build

- `platform-self.lisp`：`lisp-build` 在一次性 SBCL 子进程里编译（只允许 `eikonal*`，
  `force` 可选），当前 image 不含 `compile-file`；装载仍走 E4a 的 `lisp-load-system`
  与审批，失败就丢弃、重启（E4a 破坏性演练已证明）。
- dsh 新增 `lisp-build` 工具；新审计 `check-platform-self`（4 项）。
- 闭环演练 `check-self-hosting`：改动 → 子进程 cold build → 文件级装载 → `make check`
  回归 → 还原；3 项。整系统 `asdf:load-system` 会在同一 image 里命令重复注册
  （`COMMAND-ALREADY-PRESENT`），所以装载按文件级或换新 image。

## 2026-10-31 — 平台自省 E5 Tier A：脚本化评测

- `check-agent-eval`：11 个任务在真实离屏 frame 上断言平台状态与错误码；每次落
  JSONL（task/tier/pass/fingerprint），指纹是 SHA-256(api 版本 + 工具表 + 白名单)。
- Tier B 基线：`dev/eval/tier-b.lisp` 15 任务 × 3 次，deepseek-flash 45/45 通过
  （任务偏简单，属天花板）；JSONL 记录与 SHA-256 指纹已落。
- 第二臂 `TIERB_ARM=no-tools`（minimal 树移除 bash 行）：0/45；McNemar 精确双侧
  p = 5.7e-14。只证明任务需要工具，平台工具 vs 仅文件的臂还没做；检验脚本
  `dev/eval/pairwise.py`。
- 「editor-* vs 仅 bash」pilot：`dev/eval/tier-b-editor.lisp` 6 题，platform 臂 5/6
  （~65s），file 臂 3/4 完成（E3 321s、E4 560s，E5/E6 超时）。平台工具在编辑器
  问题上明显更快，但还不是配对检验。
- 6 题 × 3 次（60s/进程）：platform 14/18 vs file 11/18，b=3/c=0，McNemar p=0.25，
  通过率无显著差异；耗时受拆 frame 挂起污染，待修。

## 2026-10-31 — 平台自省 E4a：宿主运行时受限写

- `platform-write.lisp`：`lisp-compile`（DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC + 包闸）、
  `lisp-eval`、`lisp-load-system`；部署闸 `EIKONAL_AGENT_RUNTIME_WRITE` 默认关，
  符号身份禁用表拦 `sb-ext:exit`/`uiop:run-program`/`bt:make-thread` 等，
  `read-command-argument` 关掉 `*read-eval*`。
- dsh 新增 3 个工具；`lisp-eval`/`lisp-load-system` 由 `tools/pre-execute` 一律审批。
- 新审计 `check-platform-write`（11 项：部署闸、算子/包/符号闸、`#.`、load-system）。
- 破坏性演练 `check-runtime-recovery`：一次性进程毒化 `buffer-text`，新进程验证恢复（2 项）。

## 2026-10-31 — 平台自省 E3：宿主运行时只读

- `platform-runtime.lisp`：describe / arglist / callers / macroexpand / class / system，
  同进程直接问 SBCL 内省；非 SBCL 时整族不可用。
- dsh 新增 6 个 `lisp-*` 工具；`find-function-callers` 实测可用（不需要退到 grep）。
- 新审计 `check-platform-runtime`（15 项）。

## 2026-10-31 — 平台自省 E2：命令即动作

- `platform-call-command`：14 条白名单、按 ptype 转换参数、经 frame 线程执行
  `(execute-frame-command frame (cons command args))`，与 M-x 同一条路径；`PLATFORM_BUSY`
  与 15 秒等待。
- dsh 新增 `editor-call-command` / `editor-undo` / `editor-redo`；`tools/pre-execute`
  监听按命令元数据返回 `:ask`（首批只有 `revert-buffer`）。
- 新审计 `check-platform-command`（10 项，真实离屏 frame）。
- 实测修掉三处旧问题：`com-comment-line`/`com-uncomment-line` 把 BUFFER 当位置参数传、
  `com-toggle-read-only` 调了未限定的 `toggle-minor-mode`、`set-font-size` 在移植里
  调未实现的 `(setf pane-text-style)`（已移出白名单，等 CLIM 补齐）。

## 2026-10-31 — 平台自省 E1b：查询面服务化（API v10）

- 抽 `code/gui/clim-esa/help-data.lisp`：把 C-h 的数据函数（命令来源/符号查找/
  键位扫描/模式所在缓冲区）从 `help.lisp` 分出，渲染层不再持有数据。
- 新增 `platform.lisp` + `eikonal.api` v10 导出：命令、键位反查、模式、缓冲区、
  选区、节点、文档摘要都走同一份数据；`editor-bridge` 加一个 `query` 槽
  （`editor-query`），不按查询种类加槽。
- dsh 侧新增 8 个只读工具：`editor-commands` / `editor-command` / `editor-where-is` /
  `editor-mode(s)` / `editor-selection` / `editor-node-at-point` / `editor-document`。
- 新审计 `check-platform-query`（66 项）：数据、10 条命令的同源字段、9 个工具接线。
- E1c：`editor-page` 把 PDF 指定页渲染成 PNG 并返回路径，图片交给现有 `read_image`
  提交（复用附件存储与图像门禁）；新审计 `check-platform-page`（6 项，真实渲染）。

## 2026-10-30 — 审计契约：红着就必须是红的

- `dev/check-all.sh` 的 `run_audit` 现在同时看**退出码**和**输出**：出现
  `@@@ 失败` / `失败数 = N`（N>0）/ `@@@ FAILED` 都算失败，最后打印
  `=== AUDIT-FAILURES: ... ===` 并以 1 退出；
- 新增静态审计 `check-audit-contract`：每个 `dev/audits/check-*.lisp` 必须有失败退出
  路径（`uiop:quit` 或消费 `report-audit` 的返回值），36 个脚本补上退出；
- 修掉 `check-package-runtime` 里一直红着的「API 版本是 6」（现为 7），并让它非零退出；
- `check-keybindings` 补上全局失败计数（它自己的 `failures` 之外）。

## 2026-10-30 — K1c-2b 第 1 步：core 的盒打包原语

- `eikonal.typesetting` 新增 `hbox-from-boxes` / `vbox-from-boxes`（子盒位置与
  宽/高/深由 typesetting 算好），经 `eikonal.api` 导出 `make-hbox`/`make-vbox`；
- `check-typesetting-parity` 6 → 11 项；`check-package-runtime` 加 API 导出检查；
- 顺手修掉一条**一直红着但没被门禁发现**的断言：`check-package-runtime` 还写着
  `runtime-api-version` 是 6（API v7 早就是 7），并让这个审计在有失败时非零退出
  （`CHECK-ALL` 只看退出码）。

## 2026-10-30 — K6：surface 上的查询替换（M-r）

- `com-query-replace` 先问 `current-document-session`：在 document surface 上对
  session 的 document 纯文本搜索、用 `SESSION-EDIT :REPLACE-TEXT` 落改动（与编辑事务、
  撤销同一套），不再依赖 `current-buffer`（surface 上是 NIL）；
- `answer` 的 y/n/! 语义与 buffer 版一致；替换后刷新 surface；
- `check-isearch` 16 → 21 项（`:ALL` 两处、`:YES` 一处、`:NO` 不换、正文校验）。

## 2026-10-30 — 真正回退 T8b-2c，门禁恢复

- `cc081b3` 的回退没有生效（`git checkout HEAD --` 把 T8b-2c 版本写了回来）；`312f744`
  从 `2ffab83` 取回 `chat.lisp`/`chat-input.lisp`/`chat-commands.lisp`/`gui.lisp` 与
  `check-isearch`，聊天输入框回到 text-pane + fundamental 视图；
- 移除已删除的 `check-chat-input` 注册；
- 回退后：`make check` 绿；`make audit` **CHECK-ALL-OK**；`check-isearch` 16/0；
  `check-window-switch` 45/0。

## 2026-10-30 — T8b-2c：聊天输入框改成可编辑 document surface

- 输入框不再是 text-pane + fundamental 视图：`chat-input-pane` 改为
  `document-surface-pane`，装 `chat-input-mode` 的可编辑 session；占位提示由显示函数画；
- `chat-input-table` 自带插字/退格/左右/C-a/C-e/C-k/C-y/C-_ 命令（只作用于输入框 session），
  回车发送、上下历史、Escape 照旧；焦点在输入框时查这张表；
- 修 bug：`document-surface-position-from-flat` 的整篇末尾不再折回 (0,0)（单节点文档
  的 C-e 会跑回行首）；
- 新审计 `check-chat-input` 11/0，已进 `check-all`。

## 2026-10-30 — T8b-2a 清理：删源码镜像缓冲区工厂（约 85 行）

- line view 改成 session 之后，`make-*-source-buffer` / `refresh-*-source-buffer`
  与 `open-main-document-surface` 里的死回退分支、`main-surface-original-buffer` 槽
  一并删除；
- `check-main-surface` 77/0、`check-window-switch` 45/0、`check-buffer-switch` 36/0。

## 2026-10-30 — K6：surface 上的 C-x C-w（另存为）

- `document-editor` 表新增 `C-x C-w` → `com-document-editor-write-file`：问路径、把
  surface 的 buffer document 存过去（`document-surface-write-file`）；tree document
  明确回「不能另存」；
- `check-document-surface` 76 → 78 项（写盘内容、tree document 拒绝）。

## 2026-10-30 — T8b-2a：line view 改成「同一块 surface 换只读 session」

- `Esc` / `C-c C-r` 不再换回 text-pane，也不再复制只读源码缓冲区：把主窗格的 session
  换成同一份 document 的只读 session；`C-x C-v` 换回；
- `show-buffer` 在主窗格是 surface 时换 session（只读缓冲区用只读 session）；
- 命令表按主窗格 session 选（可编辑 `main-document-surface-table` / 只读
  `document-surface-table`）；
- `check-main-surface` 改写为 77 项；`check-window-switch`/`check-buffer-switch`/
  `check-help`/`check-dired`/`check-isearch` 全绿。

## 2026-10-30 — K6：surface 上的撤销/重做

- `com-undo` / `com-redo` 先问 `current-document-session`：在 document surface 上
  走 session 自己的 document 历史（与编辑区同一套事务），不再去读 `current-buffer`
  （surface 没有 buffer，原来按 C-_ 什么也不会发生）；
- 线视图/编辑区路径不变（`view-document-session` 对文本窗格返回 NIL）；
- `check-document-surface` 73 → 76 项；`check-undo` 63/0。

## 2026-10-30 — T8b-2 底座：`document-surface-set-session`

- 新增 `document-surface-set-session (pane session &key caret scroll)`：同一块 surface
  窗格换 session（丢版面缓存、恢复光标/滚动、重画），给「line view = 同一块窗格换只读
  session」用；
- `check-document-surface` 68 → 73 项；
- 文档：T8 里写清 T8b-2 的可行性结论（只剩 surface 化一条路）与 a/b/c/d 分步。

## 2026-10-30 — T8c-3③：删掉聊天旧自绘窗格（约 2704 行）

- 删 `chat-transcript-view.lisp` + `chat-transcript-caret.lisp`（约 2704 行）与 asd 组件；
- 新增 `chat/chat-surface-support.lisp`：刷新/焦点/面板锁/选区墨色/镜像入口/会话锚点
  的 surface 唯一实现；
- 删旧窗格类、`install-chat-transcript-buffer-pane`、frame 槽
  `chat-buffer-pane`/`chat-buffer-buffer` 及其过滤与缓存分支；
- 审计跟进：`check-ime` 改用 `text-pane`、`check-chat-frame-cleanup` 去掉旧窗格断言、
  `check-chat-surface` 断言旧窗格的槽/类不存在。

## 2026-10-30 — T8c-3③：聊天 isearch 迁到 surface

- `isearch-history-document` 在聊天 surface 的摊平文本上搜索：命中落成光标 + 选区，
  取消恢复原光标/选区；不再依赖旧窗格的输出记录盒子；
- `isearch-pane` 在面板焦点下返回 surface；
- `check-isearch` 16/0（历史搜索四条断言全过）。

## 2026-10-30 — T8c-3③前奏：聊天转录区从第一帧就是 surface

- `install-chat-transcript-pane`：surface 窗格 + 裁剪 scroller 从创建 frame 起就装好，
  没有会话时是空白占位；
- `enable-chat-transcript-surface` 不再做「摘旧窗格、塞 surface」的窗格手术；
- `check-chat-surface` 的旧窗格断言改成「没有旧自绘窗格」。

## 2026-10-30 — T8c-3②：删旧聊天窗格的命令与键绑定

- 删 `chat-transcript-table` 与全部 `com-chat-transcript-*` 命令/绑定（约 240 行）；
- 用户入口保留并改成走 surface：`C-c C-u/n/e` 滚动/回底（`chat-surface-scroll-by`）；
- `gui.lisp` 不再回落到旧命令表；`check-keybindings` / `check-window-switch` 跟着改。

## 2026-10-30 — T8c-3①：旧聊天窗格审计改写成 surface 版

- `check-chat-transcript-pane`：732 行 / 81 项 → 约 170 行 / 15 项；只保留在新路径上仍
  成立的行为（窗格几何、跟底、只读 session、摊平投影、字符级光标/选区/复制），
  旧自绘窗格专属断言随窗格一起删；
- 改写后不需要窗口，跑一次约 2 秒。

## 2026-10-30 — surface 的行/词/段移动（C-a / C-e / C-左 / C-右 / C-上 / C-下）

- `document-surface` 新增通用移动：行首行尾、逐词、逐段；按 document 纯文本判定，
  绑定进 `document-surface-table`，聊天 surface / 帮助 / document 窗口共用；
- 聊天面板因此补齐旧自绘窗格的方向键便利（C-a/C-e、C-左/右、C-上/下）；
- `check-document-surface` 61 → 68 项（行/词/段的 7 个断言）。

## 2026-10-30 — T8c-2②：主聊天 surface 切到摊平投影

- 主聊天 surface 的 document 改为摊平投影：光标/选区按**字符**走；
- Tab 折叠按 `:MESSAGE` 属性找消息、翻完光标回原位；`C-c C-w` 复制整条消息
  （新增 `document-surface-unit-range` 泛型）；
- 修 `C-c C-f` 调用不存在的 `refresh-chat-transcript-surface`（应为
  `chat-transcript-surface-refresh`）；
- 修无 `eikonal.markdown` 时正文为空（退化块读 `:TEXT`，实际是 `:RUNS`）；
- `check-chat-surface` 11 → 18 项。

## 2026-10-30 — T8c-2①：聊天的摊平投影

- `chat-session-document :flat t`：消息的显示行提到顶层、带 `:MESSAGE`/`:ROLE`；
  `chat-flat-message-at-position` / `-at-offset` 反查消息下标与消息内偏移；
- 折叠免费：`message-node-children` 已按折叠形态给节点（思考消息摊平后只剩摘要）；
- `check-chat-document` 增 8 项（38 → 46）；GUI 未切换，纯增量。

## 2026-10-30 — A6：缺包对象占位接 `error` face

- `foreign-object-ink` 走 `error` face（主题没给才退回红色），此前是写死的 `+RED+`；
- `check-theme` 增 1 项（39）：face 改色后占位墨色跟着变；
- 文档：theme.md §5.3、T8 的 M0 方案比较（摊平聊天投影 / document 嵌套位置）。

## 2026-10-30 — K1c-2a：对象自带行内盒的协议

- core 新增 `INLINE-OBJECT-TYPESET-BOX`（`eikonal.api` 导出）：对象可以给出自己的
  行内盒，`typeset-node` 优先用它，否则回落 `INLINE-OBJECT-METRICS`；
- `eikonal.math` 为 `formula` 特化，返回 TeX 盒；`check-formula-nodes` 增 2 项，
  断言 typeset 出的盒与 `formula-typeset-box` 宽/高/深逐项相同；
- `check-chat-surface` 等 frame 进入 `:enabled/:shrunk` 再动布局，修掉审计在启动
  期间偶发的 Mirror Lock 争用崩溃（3/3 稳定）。

## 2026-10-30 — K1c-1：公式断点单元与公式编辑的增量排版（审计）

- `check-layout-perf` 新增 4 项：行内公式在窄宽度下作断点、2000 段含公式首次排版
  23ms、**改一条公式后重排 3ms**（节点替换、对象身份变化）、段落数不变；
- 结论写进 `formula-nodes.md §3.5`：断点单元本来就成立（非文本盒即断点），
  段落缓存按节点身份失效；真正的「公式子树出盒」还缺 core 的盒提供者协议（K1c-2）。

## 2026-10-30 — K1b-2b：撤销后编辑状态自己重新对文档

- `formula-edit-state` 增加 `node-index`；`formula-edit-state-formula` 改为读取时解析
  （文档里那个节点上的对象优先），文档 undo/redo 之后状态不再指向过期对象；
- `formula-edit-state-refresh` 清掉失效的焦点路径；退出编辑清下标；
- `*formula-edit-document*` 动态覆盖，供无 session 的审计/批处理；
- `check-formula-nodes` 37 项（+4：提交后解析、撤销后解析回旧对象、路径收敛、重做）。

## 2026-10-30 — K1b：公式编辑提交成节点事务

- `with-formula-edit` 收尾走 `formula-commit-edit`：新对象替换文档节点（一次
  document 事务）、旧对象表达式退回编辑前、编辑状态跟到新对象；
- 模式没有 `:inline.object` 能力时捕获 `document-operation-not-allowed`，退回旧的
  object-edit 闭包路径（不因换节点失败而让编辑失败）；
- `check-formula-nodes` 33 项（新增 7 项：提交后文档/状态/旧对象/撤销、未改动不换节点、
  能力退化分支）。

## 2026-10-30 — K1a：公式的只读节点树

- `eikonal.math` 新增 `formula-nodes.lisp`：`formula-node` 包住现有公式对象，
  `node-children` 按文本顺序给出 `[算子, 参数…]`，算子路径是 `:HEAD`；
- 文本坐标由表达式派生（`(+ a b)` → `"(+ a b)"`），偏移 1/3/5 指到 `+`/`a`/`b`；
  API：`formula-node-path-at-offset` / `-expression-at-offset` / `-node-at-path` /
  `-offset-of-path`；
- 版面不动：`formula-node-box` 仍取公式对象的 TeX 盒（审计断言逐项相同）；
- 测试：`eikonal.math/tests/check-formula-nodes.lisp` 18 项，随 `make test` 跑。

## 2026-10-30 — 只读 surface 的 C-x h / C-c C-w

- `document-surface` 新增 `C-x h` 全选与 `C-c C-w`「有选区复制选区、没有就复制光标
  所在的节点」；聊天面板（只读 session）因此能整篇复制、整条消息复制；
- 审计 `check-document-surface` 增 4 项（57 → 61）；
- 复核结论写进 T8：聊天 surface 的字符级光标/选区依赖 **document 嵌套位置**，
  不是删旧窗格时顺手能补的；T8c 拆成 c-1 / c-2 / c-3 三步。

## 2026-10-30 — 聊天：模型提问的选择框进 surface

- `chat-session-document` 新增 `:extra-nodes`（不写进会话的临时节点）；
- 主聊天 surface 把当前这一问的选择框（`▸` 高亮、多选打勾、「自己写…」）做成
  document 节点接在对话末尾；surface 模式下换高亮直接重建 surface；
- 审计：`check-chat-surface` 增加 5 项（框出现、选项齐全、高亮跟随、答完收起），
  11 项全过；
- 这是删旧聊天窗格（T8c）前补的最后一个可见缺口：此前 surface 下方向键改状态，
  屏幕上没有任何反馈。

## 2026-10-30 — 0.2.0 起步：T8 表迁移与行缓存并入 base

- T8a：`fundamental-table` 从 `eikonal.editor.fundamental-view` 移到
  `eikonal.editor.base`（帮助/补全/聊天输入框/模式兜底共用），面板不再依赖待删的
  视图系统；
- T8b-1：`eikonal.syntax.fundamental` 整个系统并入 `eikonal.editor.base`
  （`line-cache.lisp`），`view/fundamental` 只剩绘制与行版面；
- **破坏性变更**：`eikonal.api` 不再导出 `VIEW`（原
  `eikonal.syntax.fundamental:view`），改导出 `LINE-CACHE-VIEW`；运行时 API 升到
  **v7**。受影响：`eikonal.markdown`（视图基类）、`eikonal.math`（测试）、
  `eikonal.link`（版本断言）。

## 2026-10-31 — 文档整理：进度快照、迁移资料归档、0.2.0 规划

- `status.md` 头部重写为 0.1.9 快照（版本、门禁、已落地/剩余、归档入口）；
- T1–T9b、D1、迁移总规划、旧聊天视图设计、Second Climacs 手册打包为
  `documentation/archive/2026-10-document-migration.tar.gz`（67 KB，44 项），
  外层留索引；相关链接全部改指索引；
- `tasks/README.md` 只保留 T8 与 post-T9-backlog；`plan-2026-11.md` 重写为
  **0.1.9 之后：0.2.0 规划**（T8 → K1 → 图片/排版 → 运行时 → 发布）；
- 文档索引 `documentation/README.md` 同步（归档行、plan 行、任务行）。

## 2026-10-31 — 0.1.9 发布

- 核心（typesetting、主题清单）与九包（markdown/math/image/link/smex/eikon/pdf/ebib/
  latex）版本统一为 **0.1.9**；发布说明见
  [documentation/archive/releases/0.1.9.md](documentation/archive/releases/0.1.9.md)。
- 门禁：`make release-check`（check → audit 82 → packages → workspace → archive）
  全部通过；dired、聊天 surface、图片页宽自适应、CJK 间距、最优断行/两端对齐
  等本轮能力一并进入该版本。

## 2026-10-31 — dired：C-x C-f 打开目录

- `open-path` 遇到目录转到 `open-dired`（dired 未加载时保留旧的目录锚点标签页）；
  `C-x C-f`/`C-M-o` 打开目录现在都进 dired。`check-dired` 38 项。

## 2026-10-31 — typeset：可选 CJK/拉丁间距

- `:cjk-spacing T`：CJK 与拉丁/数字混排处切开文本盒并插 4px 零字符间距；surface 有
  `*document-surface-cjk-spacing-p*`（默认关）。测试 78 → 83 项。
- 顺带修段落缓存键：`(:line-break/:justify/:cjk-spacing)` 以前不在键里，同一文档
  切换开关会命中旧段落行。

## 2026-10-31 — 图片页宽自适应

- `eikonal.image` 新增 `*AUTO-FIT-WIDTH*`：图片没有显式 `:width`/`:max-width` 时按
  排版栏宽等比缩小；typeset 量盒时绑栏宽、画盒时绑盒宽，盒与图案同尺寸。
- 测试：SVG 100×50 在栏宽 20 下出 20×10，显式 width 仍优先（image 44 项）。

## 2026-10-31 — 聊天 surface 默认开（运行时验证）

- 新增 `check-chat-surface`（离屏 frame，6 项）：`*chat-transcript-surface-enabled*`
  默认 T、启用后 surface 激活、旧窗格被 disown 且不在 scroller 里、surface 在同一
  scroller 子树、默认跟底、追加消息后 document 更新。
- 更正 status：surface 自动切换在 T5c 已默认开（此前文档仍写"默认 NIL"）。

## 2026-10-31 — dired P3：C-x C-j 跳转

- `dired-jump`：dired 里跳到父目录并落在当前目录；文件缓冲区跳到父目录并落在该文件；
  `C-x C-j` 全局绑定，`C-x C-d` 作为 dired 别名。
- `check-dired` 扩到 37 项。

## 2026-10-31 — dired P2 完成：立即文件操作

- `D` 立即删除标记（无标记删当前）、`C` 复制到目标目录、`R` 改名/移动（多选时
  目标必须是目录）、`+` 建目录；结果在迷你缓冲汇总，失败带第一条原因。
- 复制/改名拒绝已存在的目标与目录复制；`check-dired` 扩到 34 项。

## 2026-10-31 — dired P2（前半）：标记与批量删除

- 标记按条目名存在 `dired-document`，行首显示标记列；`m`/`u`/`U`/`t`（只反转 `*`）、
  `d` 打 `D` 旗标、`x` 执行删除。
- 删除只碰文件/符号链接与空目录；删前 `yes/no` 确认，失败项计数汇总。
- `check-dired` 扩到 30 项。

## 2026-10-31 — dired P1：排序、详情与隐藏开关

- `s` 轮换 name→size→mtime、`S` 反向、`(` 详情/简略、`.` 显示/隐藏 dotfiles；
  状态显示在标题第二行，`g` 与 `^` 都保留状态并把光标落回原条目/子目录。
- 详情行含权限串、大小与 mtime；简略行仍是 `d name/`、`l name -> target`。
- `check-dired` 扩到 25 项。

## 2026-10-31 — dired P0：可用的目录列表

- `dired-mode` + `dired-table`：RET 打开目录/文件、`^` 父目录、`g` 重列（保留光标/
  滚动）、`q` 退出、`n`/`p` 在条目间移动；`M-x dired` 与 `C-x d` 入口。
- 列表用只读 document surface 显示，复用光标/滚动/选区/搜索。
- `check-dired` 扩到 19 项（含离屏 frame、命令表绑定、刷新后节点数）。
- P1（排序/详情/隐藏）与 P2（标记/文件操作）仍待做。

## 2026-10-31 — dired P0（前半）：文件系统层与 document 构造

- 新文件 `code/gui/clim-esa/dired-ops.lisp`：UIOP 列目录（含 dotfiles）+
  `sb-posix` lstat 拿类型/大小/mtime/链接目标；目录优先、按 name/size/mtime
  排序与反向；行格式 `d name/`、`l link -> target`、`- name`。
- `dired-build-document`：标题 + 每条一行，节点下标 → 条目的映射；
  `check-dired`（12 项）登记进 `make audit`。
- 设计更新：dired 改用 document surface，不再依赖待删的 fundamental view。

## 2026-10-30 — typeset：可选两端对齐

- `typeset-document` 支持 `:justify T`：段内除末行外，把空白间隙拉开到版心宽
  （`%clone-line` 调整盒 x，不改盒宽/字符）；顶部段落与块内段落都按段处理。
- 默认 NIL，surface 行为不变；缓存键包含该开关。
- 测试 2 组（对齐行右缘、保字、默认关闭），typesetting 72 → 78 项。
- surface 暴露 `*document-surface-line-break*`（:greedy/:optimal）与
  `*document-surface-justify-p*`，切换会重排；默认仍是贪心、不对齐。

## 2026-10-30 — typeset：可选最优断行（Knuth-Plass 风格）

- `typeset-document` 支持 `:line-break :optimal`：合法断点为空白两端、CJK 字符
  边界与行内对象两侧；DP 最小化非末行的行尾余量平方和，断点过多或单盒超宽时
  退回贪心。默认仍是 `:greedy`，surface 行为不变；缓存键包含断行策略。
- 新增 `line-break` 测试 5 组（保字、行宽、最优不劣于贪心、默认贪心、CJK），
  typesetting 测试 55 → 72 项。

## 2026-10-30 — typeset 绘制只走视口

- `paint-typeset-layout` 增加 `:clip-y0` / `:clip-y1`；document surface 与
  document 窗口按滚动量 + 窗格高度只画可见行。20k 行整篇 paint 1110ms，
  只画视口 2ms。
- `check-layout-perf` 扩到 10 项：新增"20k 行只画视口"与"800 条聊天消息首次
  排版（CLIM 度量）"门禁；后者实测约 14ms。

## 2026-10-30 — post-T9 C1：typeset 性能门禁进 audit

- 新审计 `check-layout-perf`（8 项）：20k 行首次排版 <2s、改一行 <400ms、
  缓存 100 次 <200ms、caret/视口各 1000 次 <200ms、5000 条注解 <1.5s、
  120 条聊天消息 <500ms；阈值按本机 2026-10-30 数字的 10 倍量级，抓数量级回退。
- 删除已随兼容层失效的 `dev/bench/layout-bench.lisp`；`dev/bench/typeset-bench.lisp`
  仍是手工基准（口径同上）。

## 2026-10-30 — document-first T8（解阻）：surface 只剩 typeset

- 对象点击坐标问题查清：命中代码按 pane 坐标（`box-x` + inset）是对的，迁移后的
  审计少加了 inset；复现后审计改走 typeset API，`check-document-surface` 57 项 0 失败。
- 删 `*document-surface-typeset-p*` 开关；`document-surface` 与 `document-window`
  不再有 `draw-document` 回退，`document-window-link-at` 只走 typeset。
- `check-typeset-surface`、`check-document-editor-window` 迁到 typeset-only；
  `make check` 与四个 surface/窗口审计全绿。
- 修一个迁移漏掉的几何错误：`text-box` 的 node-index 曾是段落局部，第二行起都不是
  document 下标，多行 caret 返回 NIL、点击落回第一行；现在按 document 下标记。
- typeset 现在按注解 span 套样式：text-box 在注解端点切开、节点属性与注解属性合并，
  paint 用 ink/底色/删除线；补了块内行的绘制。`check-render-nodes` 迁到 typeset，
  27 项全过（注解红字/黄底、节点属性、块墨迹）。
- 之前记录的样式缺口已关；旧 `layout-document` / `draw-document` 兼容层已删
  （连同导出与 `eikonal.api` 的 `draw-document`），命中结果框留在 surface；
  `check-document-layout` 删除，其余审计迁到 typeset。
- 旧栈（fundamental view/syntax、聊天旧窗格）待删。

## 2026-10-29 — document-first T5b（进行中）：默认切 typeset

- `*document-surface-typeset-p*` 默认 T；可编辑 surface 也走
  `eikonal.typesetting`，编辑仍由 `session-edit` 写 document。
- 旧路径保留为显式回退；`check-document-surface` / `check-document-window` /
  `check-document-editor-window` 在开关 NIL 下继续通过。
- 新审计 `check-layout-incremental`（7 项）：改最后一行只重排该段、滚动不重排、
  视口 `boxes-in` 只返回视口盒；`check-typesetting-parity` 改为冻结 fixture；
  全量审计 78 个、0 失败。
- 旧 `layout-document` 重排已删，改为 `document-layout-compat`；`draw-document`
  已切 typeset，旧 `%run-breakpoints`/`%flush-document-line`/侧信道删除。
- 文件 buffer 的 line view 已改只读源码快照，`C-x C-v` 从源码恢复原 surface；
  内存 buffer 仍暂回原 buffer，留给 T7。
- 仍待最后消费者迁移，见
  [tasks/T5b-surface-consumers.md](documentation/archive/2026-10-document-migration.md)。

## 2026-10-29 — document-first T5a 只读 typeset surface

- 新增 CLIM 度量/绘制后端 `typeset-metrics`、`typeset-paint`：`measure-run` 按
  `(style, char)` 缓存，`paint-box` 只按盒几何绘制、不再回调度量。
- 只读 document surface 与 document-window 在
  `*document-surface-typeset-p*` 打开时走 `eikonal.typesetting`；默认 NIL，旧
  `layout-document`/`draw-document` 路径完整保留。
- 链接/文本命中、caret、选区、滚动都按 layout 类型分派；caret 与旧实现 x/y 差 0px。
- 新审计 `check-typeset-surface`（10 项）；全量审计 77 个、0 失败。
- 详见 [tasks/T5a-surface-core.md](documentation/archive/2026-10-document-migration.md)。

## 2026-10-29 — document-first T4 排版内核

- 新增独立系统 `eikonal.typesetting`：盒模型、度量协议、贪心断行、垂直流、行/块
  索引、caret/命中/选区查询、段落缓存与 `layout-invalidate`；只依赖
  `eikonal.document`，不依赖 CLIM。
- 测试系统 55 项 fiveam：固定度量/CJK、折行、行内对象、块 vbox、缓存身份、随机编辑
  后增量与从零逐盒相等；`make check` 现在包含 `make typesetting-test`。
- `check-typesetting-parity` 与 `dev/bench/typeset-bench.lisp`：20k 行首次 149 ms、
  改一段 17 ms、caret/viewport 查询 1000 次 < 1 ms；5000 注解 layout 18 ms。
- 详见 [tasks/T4-typesetting-core.md](documentation/archive/2026-10-document-migration.md)。

## 2026-10-29 — document-first T1 止血与基线

- 修复只读 surface 点击文本崩溃：`document-layout-link-at` 改用 `render-context-link`，
  不再把 `render-context` 结构体当 plist。
- 版面缓存键加入 document 身份：流式刷新换 revision=0 的新 document 时不再命中旧几何。
- `invalidate-layout-tops` 只在缓冲区变短时清理陈旧行，普通键入不再每次扫整张
  `metric-table`（20k 行键入约 27 ms，本机）。
- `dev/bootstrap.lisp` 支持 `EIKONAL_FASL_DIR`，多个窗口可各用独立 fasl 缓存。
- 新增 `dev/bench/layout-bench.lisp` 与 `dev/bench/baseline-2026-10-28.sexp`；
  T1 验收见 [tasks/T1-stopgap.md](documentation/archive/2026-10-document-migration.md) 的“结果”。

## 2026-10-28 — 0.1.1 收尾修复（门禁/样式/核心提示）

- 修复 `eikonal.clim` 的 SDL2 teardown：同步 teardown 请求在事件循环已停止时只记
  debug，不再从销毁线程发未处理错误。后台 `make audit` 不再挂在
  `check-main-surface`，`DESTROY-WINDOW` 收尾噪声消失。
- 清理 `check-style --tracked` 的全部结构问题：重复包导出/导入符号、单独成行的
  右括号、注释中英混用。
- 核心 legacy 打开提示改用格式的 `suggested-extension`，不再硬编码
  `M-x eikon-save-as` / `.eikon`。
- 验证：`make check`（21 项，style 0 问题）、`make audit`（74 个，后台运行）、
  `make workspace`（186+22）、`make packages`（六包 + 三审计）、归档六包全通过。

## 2026-10-28 — 0.1.1 收尾：包依赖锁文件 + Markdown 表格结构

- `eikonal.markdown` 新增表格结构编辑（`M-x markdown-table-insert-row-above` 等）：
  插/删行、插/删列、对齐循环；表头/分隔行/最后一列保护；每条命令一次 document
  事务、一次撤销；只改必要的源码 span，未碰到的字节逐字不变；缩进、无首尾竖线、
  转义竖线/空单元格都覆盖。新增 `check-markdown-table-structure`（117 项），
  `make packages` 跑 markdown 的 4 个测试文件全过。
- 0.1.1 门禁：`make check`（21 项）、`make audit`（74 个审计 / 77 个脚本）、
  `make workspace`（186 核心 + 22 宿主）、`make packages`（六包 + 三审计）、
  `./dev/build-package-archive.sh`（六包归档安装）全部通过。`run.sh` 三条冒烟：
  默认 `mode=ALL loaded=9`、`EIKONAL_PACKAGES=0` 无包且核心语言中立、
  `AUTO_LOAD=none` 为 `mode=NONE loaded=0`。
- 发布候选说明见
  [documentation/archive/releases/0.1.1.md](documentation/archive/releases/0.1.1.md)；包版本与
  `v0.1.1` 标签等最终确认后再打（核心无版本号）。
- `eikonal.package` 新增 `package-lock.sexp`（默认
  `~/.eikonal.d/packages/package-lock.sexp`）：
  - `:format` / `:generated`（本地时间 + 时区）/ `:packages`，每条按包名排序，
    含 `name` / `version` / `systems` / `requires`；空安装目录写 `:packages nil`；
  - 写文件走同目录临时文件 + rename；安装、重装、升级、删除成功后自动刷新，
    写失败只 warn，不回滚已成功的事务；
  - 启动 `package-startup` 在自动加载前检查：缺锁提示「未生成锁文件」；版本/依赖/
    系统漂移、缺包、禁用包写显式 `WARNING` 行，但不阻断启动；`run.lisp` muffle
    warning 条件，因此报告直接写标准输出；
  - 新增 `M-x package-write-lock` / `M-x package-verify-lock`（后者在有差异时打开
    报告窗口）；`describe` 与包列表不变；
  - 第一版只做已安装快照，不参与依赖求解，也不钉死版本。
- 新增 `check-package-lock`（37 项）：格式/round-trip、排序稳定、原子写失败保留
  旧锁、版本/依赖/系统漂移、缺包、锁里缺记录、禁用包、安装/升级/删除自动刷新、
  启动 `missing`/`ok`/`stale`/`invalid` 且不阻断；已接进 `make audit`。
- 文档：`package-system.md` 新增锁文件与启动检查；`status.md` 能力矩阵与缺口同步；
  `dev/audits/README.md` 更新计数（77 个脚本，74 个进 `--full`）。

## 2026-10-27 — 0.1.0 发布

- 六包 `0.1.0` 发布：markdown / math / image / link / smex / eikon；核心 +
  可选 latex/ebib/pdf 同目录发现。发布说明见
  [documentation/archive/releases/0.1.0.md](documentation/archive/releases/0.1.0.md)。
- 门禁：`make check`（21 项）、`make audit`（73 个 headless 审计）、
  `make workspace`、`make packages`（六包 + 三审计）、`build-package-archive.sh`
  （六包归档安装）全部通过。
- 默认 `.eikon` v3；`.eik` v1/v2 只读；核心不加载包；默认 `run.sh` 从
  `EIKONAL_DIRECTORY` 自动加载带清单的运行时包。

## 2026-10-27

- 默认加载本目录所有 eikonal 包。
  - `run.sh` 默认 `EIKONAL_PACKAGES=1`、`EIKONAL_PACKAGE_AUTO_LOAD=all`、
    `EIKONAL_PACKAGE_PATH=EIKONAL_DIRECTORY`；`run.lisp` 加载包系统后调用
    `package-startup`。
  - `auto-load :all` 不再只看已安装包，还包含本目录/环境路径里带清单的运行时包；
    递归 `:requires`，禁用包跳过。只发现 `eikonal-package.sexp`，不扫任意 `.asd`/tests。
  - 退出开关：`EIKONAL_PACKAGES=0` 完全不加载；`AUTO_LOAD=none` 只初始化；
    `AUTO_LOAD=selected` 只看 selected。`make check` 显式禁用包，核心断言不变。
  - 新增 `check-auto-load`（11 项，selected/all/禁用/缺依赖 skip/不加载 harness），由
    `make packages` 调用；无窗探针验证默认 9 包（六包 + latex/ebib/pdf）加载。

## 2026-10-27

- P6 跨包联调：latex/ebib/pdf 与 `.eikon`。
  - latex 导入默认写 `.eikon` v3（`default-eik-path`），仍能读旧 `.eik` 页面；
    `latex-import-file` / `latex-export-file` 与 `.bbl` 回归。
  - pdf 新增 `pdf-image` 引用对象（path/page/dpi，懒渲染，缺后端/文件占位，
    `make-load-form` 只写引用），与 `.eikon` 往返。
  - 新增 `check-eikon-cross`（11 项）：latex 导入/导出、六包对象 + pdf-image 同页
    往返、缺 PDF 占位、ebib/ebib.ui 加载；由 `make packages` 在包测试后调用。

## 2026-10-27

- P5 收尾：Markdown 表格边界、image P0/P1。
  - markdown：表格单元格切分识别转义 `\|`、空单元格、首尾竖线可有可无；分隔行/
    对齐更完整；序列化转义竖线；结构编辑与解析共用同一套单元格区间。
    新增 `check-markdown-table-edges`（48 项，目标 3 的 40+）。
  - image：字节格式分派（png/jpeg/gif/bmp/tiff/xpm），未知格式回落占位；
    路径解码缓存按文件写时间键 + FIFO 上限 32，`refresh-image-object` 清缓存；
    新增 `check-image-cache`（16 项）。

## 2026-10-27

- P4 link 行为 P0–P3：统一打开入口、surface/聊天命中、链接编辑与导航。
  - 新增 `eikonal.editor.base:open-link` / `open-link-externally` /
    `link-value-at-position`；`document-window-open-link` 改为兼容包装。
    默认复制到 kill ring；钩子只收字符串；外部打开只接受 http/https/mailto 或存在文件。
  - `document-layout-link-at` / `document-surface-link-at`：文本框 `:LINK` 与
    link-object 共用一套命中；只读 surface/聊天点击即打开，可编辑仍放光标；
    `C-c C-o` 在 document surface / 主编辑区 / 聊天 surface 打开。
  - link-object 绘制与 renderer 链接色走 `link` face；`inline-object-click` 只读打开，
    可编辑提示 `C-c C-o`。
  - `.eik`/eikon：`edit-link-object` + `M-x eikon-edit-object` 改 label/URL/title，
    作为 document 对象编辑进事务；eikon 的 open-link 方法覆盖链接/嵌入文档/公式/图片。
  - link 包新增 `M-n`/`M-p` next/previous 导航（按节点顺序，每窗 view state），
    以及每窗后退/前进历史（`M-x link-back` / `link-forward`；`*link-opened-hook*`）。
  - 新增 `check-link-open`（核心 8 项）与 link 包 `check-link-open`（8 项）。

## 2026-10-27

- P5.1B/1C 聊天 surface：主聊天转录区只剩只读 document surface。
  - 删除 `M-x toggle-chat-transcript-surface` 用户桥；有会话后自动启用 surface，
    不再提供切回旧自绘窗格的入口。
  - 滚动/选中/复制走 `chat-surface-table`（只读 document surface），Tab 折叠、
    `C-c C-f` 跟底保留；`C-c C-p` 焦点在 surface 上落光标。
  - 旧自绘窗格只作为首次会话前的占位；聊天命令不再依赖它。
  - `check-chat-document` 增加 surface 表/旧切换命令移除回归。

## 2026-10-27

- P3 包系统：内置归档、递归依赖、卸载保护与推荐包集。
  - 内置归档只扫描 `code/themes/`；去掉 `code/builtin-packages/` 发现假设与
    `builtin-package-directory` 的旧路径。
  - 安装复制跳过 `.git/`、`_eikonal-fasl/`、`dist/`。
  - `load-package` / `package-load` 先递归加载 `:requires`（eikon → link/math/image，
    latex → ebib）；`:selected` 自动加载同样带出依赖。
  - `package-unload` / `unload-package` 检查已加载依赖者，被依赖时拒绝，需 `:force`。
  - 推荐包集 markdown/math/image/link/smex/eikon；`M-x install-recommended-packages`。
  - 新增 `check-package-workspace`（六包发现/递归依赖/卸载保护），由 `make packages`
    在包测试后调用；`check-packages` 覆盖复制跳过与推荐集。

## 2026-10-27

- rich-text 收口：help/chat/包列表/补全/状态行的内容样式统一到 face 表。
  - `eikonal.rich-text` 新增 `content-face-ink` / `content-face-background` /
    `content-face-text-style` / `content-face-underline-p`；UI 不再直接写内容
    `:ink`/`:text-style`。
  - help 标题（`help-title` face）、链接（`link` face）、错误行（`error` face）
    改成 decoration；聊天错误色、状态行链接/次要色、补全浮层、包列表表头/状态列
    都从同一套 face 解析。
  - 新增 `check-rich-text-closure`（15 项）；`check-help` / `check-rich-text*` /
    `check-theme` / `check-packages` 回归全过；审计 72 个脚本全部进 `--full`。

## 2026-10-27

- 拆包 P2.6（eikon）：第六个包落地，`.eikon` 成为默认文档格式。
  - 核心新增通用 `TREE-DOCUMENT` 基类与 `REGISTER-DOCUMENT-FORMAT` 注册表；
    删除 `code/base/eik-document.lisp`（`eik-document` / `eik-mode` / `.eik` 分派）与
    API 里的 eik 导出。核心不再认识具体后缀；`.eikon` / `.eik` 由 eikon 包注册。
  - `eikonal.eikon`（`../eikonal.eikon/`）：`eikon-document`、`eikon-mode`、
    页面 v3（`;;; eikonal-version: 3`，v1/v2 照读）、块元素、公式/图片/链接对象
    往返、嵌入文档引用（path/title，只读预览，`C-c C-o` 打开，
    `M-x eikon-import-document` 铺平插入）、缺包 `foreign-object` 逐字保真。
  - `.eik` 只读 legacy：打开时提示另存为 `.eikon`，不静默改名；
    `M-x eikon-save-as` 是迁移入口；`.eikon` 后缀大小写不敏感。
  - 命令：`C-c C-m` 公式、`C-c C-l` 链接、`C-c C-i` 图片、`C-c C-d` 文档引用、
    `C-c C-o` 打开、`C-c C-e` 编辑对象、`C-c C-t` 表格、`C-c C-h/j/q/k`
    标题/列表/引用/代码；保存/只读/line view 走核心通用命令。
  - 全部带属性的内容仍走核心 `eikonal.rich-text`；没有第二套内容样式。
  - 测试：eikon 仓 `check-eikon-format`（20）、`check-eikon-mode`（68）、
    `check-eikon-surface`（19）；核心 `check-file-io`、`check-main-surface`、
    `check-foreign-objects`、`check-structure` 改走通用格式与 `.eikon` 回归；
    `check-eik-mode` 从核心迁到 eikon 仓并删除。
  - 文档：README / status / remaining-work / package-split-plan / eikon-mode /
    package-migration / math roadmap §10 / MIGRATION / COMPATIBILITY。

## 2026-10-27

- 拆包 P2.5（W5）：link 数据层出树，核心 API 升 **v5**。
  - `eikonal.link`（`../eikonal.link/`）拥有 `link-object` / `make-link` /
    `make-link-node` / print / load-form / `:link` kind 登记 / CLIM 度量、绘制、
    presentation、插入 / document 查询 / 每窗命中状态 / 聊天节点 provider。
  - 核心 `*builtin-document-object-kinds*` 去掉 `:link`、加 `:foreign`；包通过
    `register-document-object-kind` 登记自己的 kind。`eikonal.document:make-link`
    保留为兼容入口（link 包存在时转发），`eikonal.api` 移除全部 link 导出。
  - 聊天新增 `*link-node-maker*`；优先 maker、其次运行时查
    `EIKONAL.LINK:MAKE-LINK-NODE`、最后回退 text-run + `:LINK`。没有 link 包时聊天
    仍是纯文本链接。
  - 缺失的 `link-object` 状态按窗放置：`document-view-state` 新增包私有状态槽
    （`view-state-package-state`），link 的命中/选中/编辑草稿/历史挂在每窗一份；
    没有全局 `*active-link*`。
  - 新增缺包占位 `foreign-object`（`:foreign`）：`load-document-from-stream` 按顶层
    形式读取，只有 package-not-exist / 搬迁构造名才回退；括号/字符串/注释/字符/
    `|...|` 感知扫描器截取原文，缺包 token 改成 `eikonal.foreign::|ph-<id>|`，
    嵌套调用各有 id、外层 source 始终原文。保存时 `literal-form` 逐字写回，
    `check-foreign-objects` 覆盖字节级相等；`+document-file-type+` 仍为 `.eik`；
    eikon/`.eikon` 重新纳入 P2.6。
  - 测试：`eikonal.link` 4 个包测试（对象/状态/聊天/占位）；核心
    `check-foreign-objects` 30 项；link 段从 `check-document-model` /
    `check-document-eik` / `check-eik-mode` / `check-chat-*` / `check-main-surface`
    迁走或改用核心对象；`check-structure` 断言核心不加载 `eikonal.link`。
    审计脚本 79 → 80，`--full` 71 → 72。
  - 与 W4（smex 抽包）在同一天合并：API v5 的 smex/M-x 面由 W4 提供，本提交
    只加 link/占位面；两者在 `code/api/packages.lisp` 并存。

## 2026-10-26

- roadmap Phase A：mode 的 document 能力层与 session 骨架落地。
  `mode-document-capabilities` / `-editable-p` / `-surface-class` / `-parse-document` /
  `-serialize-document` / `mode-allows-operation-p` 给每个模式声明「允许哪些节点、
  哪些操作、怎么解析/序列化、用哪个 surface」；操作→能力是白名单，未知操作拒绝。
  `document-session` 把 document + mode + backend（`:buffer` / `:tree` / `:builder`）+
  view state 绑在一起，命令只调 `session-edit`：先检查能力（只读另算），再在 document
  事务里插入/删除/替换，最后更新光标/选区；被拒绝的操作在打开事务前报
  `document-operation-not-allowed`，mode 已声明但本阶段还没实现的结构操作报
  `document-operation-unsupported`，两者都保证正文不变、没有空撤销条目。Phase A 只实现文本操作；
  `markdown-mode` 已声明行内标记与块能力并接上 `:markdown` codec，公共 API 升到 v4。
  审计：`check-document-capabilities` 91 项。
- roadmap Phase B：可复用的 `document-surface-pane` 接 `document-session`（buffer /
  tree backend），按 document revision / 宽度 / 注解数缓存版面，滚动只改绘制原点；
  光标、mark/选区、选区复制、布局命中、滚轮都收进窗格。行内对象点击先走
  `session-object-at`：mode 允许 `:object.edit` 时交给 `inline-object-click`，否则只
  选中对象。可编辑与只读共用窗格类，frame 按 `document-surface-editable-p` 选命令表；
  只读表不绑编辑键，但 `:select` / `:copy` 不受可编辑门限制（只读面板也能选/复制）。
  `open-document-session` 是新入口，`open-document-editor` / `show-document-editor`
  保留为 buffer/document 的兼容入口；编辑命令改走 `session-edit` / `session-undo` /
  `session-redo`。旧 `check-document-editor`、`check-document-editor-window` 仍全过；
  新增离屏审计 `check-document-surface` 41 项。
- roadmap Phase C：`text-mode` 落地。`.txt` / `.text` 与没有后缀的文件自动进 text-mode；
  能力只有 `:text.edit` / `:selection` / `:copy`，codec 是纯文本 ↔ text-run + line-break；
  行内对象、块、行内标记和结构操作都在能力表之外，`session-edit` 在打开事务之前拒绝。
  打开含对象的缓冲区时进入 text-mode 会把它设成只读并给显式诊断，存盘钩子也会拒绝，
  不会把对象静默写成字符串；未知后缀不回落（只有无后缀才当纯文本）。顺带补上
  `M-x toggle-minor-mode` 的用户入口（命令层迁移时漏掉的 wrapper）。
  审计：`check-text-mode` 57 项；`check-file-io` / `check-runtime-registry` /
  `check-document-surface` 不回归。
- roadmap Phase D：`eik-mode` / `eik-document` 落地。`.eik` 以 tree document 为内容
  真相（不再是「把页面元素插进 Cluffer」）：页面元素 ↔ 节点 codec 保住字符串、`:LINE`、
  链接/公式/富文本对象；页面 v2 支持 `MAKE-BLOCK-PAGE` 块与嵌套，v1 flat 页面照读；
  只读 header 进 session 的只读门。`open-path` 打开 `.eik` 时直接开 document surface，
  `C-x C-s` 原子写回文件；行内对象点击/键入交给 `inline-object-click` /
  `inline-object-insert-character`（公式可点入结构编辑器）。新增 `check-eik-mode` 59 项
  （含离屏 surface/公式点击）；审计数 75→76。
- roadmap Phase E：Markdown 结构编辑。源码 span 是 truth；bold/italic/code、标题
  set/promote/demote、列表/任务、引用、围栏与链接命令只改当前块/选区的源码 span，统一
  走 `session-edit`，未碰到的区域逐字不变；任务复选框从直接 document-replace 迁到
  session-edit。新增 `check-markdown-structure` 33 项；公共 API 补 mark/site/cursor
  位置访问。审计数 76→77。
- roadmap Phase F 第一步：`C-x C-v` 把主编辑区**当前窗格**临时换成
  `document-surface-pane`（`:buffer` backend），`Esc` / `C-c C-r` 回 line view；
  `C-x C-d` 仍可把当前 txt/md 缓冲区开在独立 document surface 窗口。切换时
  point/mark/滚动迁进 view state；surface 里编辑与 `C-x C-s` 写回 buffer
  （document-editor 的保存命令现在也认 buffer），回 line view 时把光标写回 point。
  txt/md 经 `SHOW-BUFFER` / 打开文件默认走 surface（回退后 auto 关闭）；surface
  命令表补 `C-y` kill-ring 粘贴与 `C-s`/`C-r` document 搜索（命中变选区）；
  `.eik` 打开时也在主窗格装 tree session（对象不进 Cluffer，C-x C-s 原子写回）；
  回 line view 时刷新一份只读源码缓冲区，C-x C-v 复用同一棵树。surface 的光标绘制
  接上 preedit 与 IME 候选框定位；txt/md/eik surface 都支持分窗，每窗用同一
  document 的新 session（复制 view state），回 line view 时一起摘掉。surface 补
  回车/C-k/C-w/C-y/C-d/C-x u，选区端点归一化成 fragment 合法边界；没文件但
  名字普通的用户缓冲区也默认走 surface，C-M-0 能关分窗 surface。没绑定的非 ASCII/
  IME 提交字符路由到 `com-document-editor-insert`；surface 的 IME 组合状态有离屏审计；
  回 line view 时把 surface 滚动量写回 line view；C-M-1 在额外 surface 上会把它提升
  为主 surface。新增 `check-main-surface` 70 项（含真实主 frame、默认打开、surface yank，
  离屏）；审计数 77→78。
- 目标 1 第一步：主聊天面板增加只读 document surface 桥：
  `make-chat-transcript-surface-session`、`chat-transcript-surface-pane` 与
  `toggle-chat-transcript-surface`；刷新钩子在 surface 激活时重建 session。旧自绘窗格
  保留为回退，过渡层尚未删除；surface 激活时按键查 `chat-surface-table`（继承只读 surface，Tab 折叠当前消息、C-c C-f 跟底）。`check-chat-document` 扩到 37 项。
- 目标 4：surface 每窗独立 undo/redo 栈。`session-edit` 把命令事务记进 session；
  `session-undo` 只在它仍是全局栈顶时撤销（避免误撤别的窗格），编辑历史不再由一个
  窗格替另一个窗格回退。`check-document-surface` 扩到 52 项。
- roadmap E 收尾：Markdown 表格从“只识别”补到单元格编辑：`markdown-set-table-cell`
  只替换单元格内容，`C-c C-e` 编辑当前单元格，上/下一个单元格移动；`check-markdown-structure`
  37 项（新增单元格定位/内容替换/移动）。
- roadmap Phase G 第一步：新增 `read-only-document-mode` 与
  `open-read-only-document-session`，把主题列表从 `document-window` 迁到只读 document
  session（可选中/复制/滚动，无编辑键）。`check-theme` 扩到 40 项；帮助/包列表/聊天
  转录仍走旧视图。帮助 document 视图也迁到只读 session，新增 `help-document-table`
  保留 Tab/Return/l/r 链接；包菜单默认入口改成只读 document session（旧行视图保留为
  `package-menu-show-line` fallback）；`check-help` 65 项、新增
  `check-package-document` 8 项；聊天 document 视图也迁到可刷新只读 session
  （builder 每 0.5 秒重建）；审计 79 个。
- document-first 骨架与阶段计划落盘：[roadmap.md](documentation/roadmap.md)：现状核对、
  mode 能力分层、document session、Phase A–G、审计与风险。
- 命令层 P1-P3：新增 `define-user-command` / `define-internal-command` 与命令可见性；
  M-x、C-h 候选、C-h b 和 `find-command-by-name` 不再列出内部命令；`bind-user-key`
  拒绝内部命令。`find-file`、`undo`/`redo`、C-h 一族、包管理与包菜单、主题、isearch/query-replace、
  文件/窗口开关、kill-ring/document 入口、聊天用户动作、`save-buffer`、M-x、
  注释/缩进、补全/模式入口已迁到无 `com-` 用户命令，原 `com-*` 保留为内部实现。
  核心命令表现在由 `FINALIZE-CORE-COMMAND-VISIBILITY` 收口：`DEFINE-COMMAND` 默认
  internal，未显式定义的用户命令不再漏进 M-x；Markdown / image / rich-text / math
  包命令也迁到用户层。审计：`check-command-layer`、`check-markdown`、`check-math-*`。
- document 节点布局：新增 `layout-document`，按节点量文本框/对象框/块框，支持软换行与
  像素 ↔ `(节点下标, run 内偏移)`；`check-document-layout` 14 项。
- 可编辑 document 窗口：`M-x show-document-editor` 把当前缓冲区按节点视图打开，光标、
  点击、字符插入/Backspace/Delete 跨节点、undo/redo 都通；文本 run 作为节点写回缓冲区
  （不是副本），行内对象/块暂时原子。`check-document-editor` 16 项 +
  `check-document-editor-window` 9 项（离屏 frame/display/命令）。主编辑区仍按
  Cluffer 行。
- 光标收口：聊天折叠摘要行改用 `(消息下标 . -1)` 零宽哨兵，修掉把第 9 项当 META
  导致折叠行无光标、点击摘要落错偏移、跨折叠复制混入摘要字的问题；点击/选区/光标
  统一按 run 实际字宽反算，混合粗体/代码/汉字时不再对不上；面板光标按焦点门控，
  视图重建后重新锚定屏幕行。编辑器 IME 组合串按光标所在 segment 的样式绘制。
  公式结构光标只在当前视图的活跃公式上画。回归：`check-chat-transcript-pane` 81 项、
  `check-formula-structure` 76 项。
- 直接点进公式：文本窗格按布局把点击解析到行内对象（`view-inline-object-at-pixel`），
  公式的 `inline-object-click` 用像素→表达式路径的命中测试聚焦被点的子式（点分数
  分子里的 b 就是 `(0 1)`，不必先按 `C-c C-e`）；点文字仍走普通光标。聚焦后可以直接
  敲字符（`1` `2` 接成 12，`a+b` 解析成加法，`x^2`/`x_1` 成上下标，`a/b` 成分数，
  字母/多字母接成变量/文本）和退格（空掉的格子留可见空槽，不拆分数参数）；
  公式修改现在作为 `document-object-edit` 记进命令的 document 事务：`C-_`/`C-?`
  走同一条 document 历史（连续键入合并成一步），公式自己的栈只作回落；顺带修正
  `formula-source-box` 的 vlist baseline 与 shift 几何，真实盒光标不再上下颠倒。
  回归：`check-formula-structure` 76 项、`check-formula-click` 21 项
  （离屏真点击 + 真按键 + 中缀键入 + document 撤销重做）。
- 包系统收口：`eikonal.package.runtime` 并入 `eikonal.package`，分发与运行时共用同一个
  `package-desc`；依赖解析支持冲突回溯换版本；启动可按 `none/selected/all` 自动加载；
  `M-x list-packages` 改为可标记包菜单，支持批量安装/删除/升级。
- 启动不再因为「没装包系统」而崩：包启动钩子先 `FIND-PACKAGE` 再 `FIND-SYMBOL`
  （后者的包参数不存在时会直接报 `PACKAGE-DOES-NOT-EXIST`，不是答 NIL）；核心镜像本来
  就不加载 `eikonal.package`，`dev/check-structure` 现在覆盖这一条。
- 聊天面板只剩 document 视图：旧的分页富文本显示、它那套按行/列的光标与选区、`C-c C-d`
  切换，以及只为它服务的页偏移、光标记录和命令（C-a/C-e/按词/按段的老路径）整段删除。
  排版仍由同一个折叠/Markdown 行生成器产出；方向键、`C-SPC`/Shift 选区、Tab 翻折、
  `C-x h`、复制、滚轮和 `M-x show-chat-document` 的独立窗口都走 document 状态。
- 聊天面板：思考中光标上下移动不再卡顿。document 模式的实时思考/回答行改成一条独立的
  可删除记录，模型每吐一片只删/画那一行（不再整页重排 + 重画）；方向键也不再因为光标
  落在用户气泡 / 代码卡 / 折叠摘要上而退回整页重画 —— 旧格子用 `REPAINT-SHEET` 按一格
  重放。离屏实测 800 条消息：每步从 ~41ms 降到 ~2ms，思考中（0.25 秒一拍实时刷新）从
  ~82ms 降到 ~11ms。探针：`dev/repl/probe-chat-think-cost.lisp`、
  `dev/repl/probe-chat-think-visual.lisp`。
- P2 长会话重画：聊天屏幕行度量按 entry 弱缓存，底色/选区只画可见区；800 条 /
  96 万字二次重画从 ~650ms 降到 ~10ms，追加一条 ~25–37ms；首帧仍线性（~0.8s）。
- 聊天节点坐标：document 模式的折叠/选择/光标统一为 `(消息下标 . 偏移)`，折叠行用
  偏移 -1，不再用半整数屏幕行；旧分页回退保留。
- Markdown annotation：`check-markdown` 验证行内 decoration 经 document adapter 投影成
  annotation；视图已按 run 绘制，剩余是 Cluffer 行布局。
  基准在 `dev/tools/bench-chat-layout.lisp`，`check-chat-transcript-pane` 覆盖缓存。
- P2 主题 Phase 2：聊天选区/用户气泡/代码块/折叠灰/光标、M-x 浮层、顶栏次要文字、
  代码卡标题/边框、表格表头/外框、输入框边框、mode line 都改查 face；`check-theme`
  增到 33 项。
- P2 输入法与剪贴板：真实桌面 fcitx 按用户确认可用；`check-ime` 覆盖 committed
  text/组合态管线；`C-M-y` 从系统剪贴板粘回纯文本，无窗口时安全返回 NIL。
- P2 包运行时：钩子归属（卸载只摘包新加的回调）、禁用状态落盘
  （`~/.eikonal.d/runtime-packages.sexp`）、清单命令从所有命令表清理；
  `check-package-runtime` 覆盖。
- 门禁扩到 66 个审计：所有 `check-*.lisp` 都进 `make audit`；`make check` /
  `make audit` / `make workspace` 本地全过，不接 GitHub Actions。
- 回合不再因为后台任务收尾而「没有正常收尾」：后台任务在**自己那条线程**上往会话里写
  `job/settled`，回合线程同时又写工具结果与 `turn/end`，会话的「正在发布」判定把后到的
  那一方当成重入 —— 整条回合被丢掉，面板上只剩「这一回合在 harness 侧没有正常收尾」。
  harness 的 `core/session` 现在按会话串行化追加；任务记录写不进去也只记一条警告，不再
  挡住等它的 `job_output`（`jobs/jobs-local`）。
- 顶栏（AI 状态栏）不再写「运行中」：聊天面板底下那行已经写着「深度求索中，用时 N 秒」，
  同一件事说两遍。右边只剩子代理 / 后台任务计数，`AI-STATUS-DATA` 也不再带回合状态。
- 回合收尾后对话区末行下面那条「残线」找到真因了：不是状态行矮下去那 6 像素（离屏量过，
  那条窄带本来就是白的），而是**末行被窗格底边切掉、只露出顶上几像素**。
  两处根因：① `CHAT-TRANSCRIPT-DOCUMENT-FOLLOW-P`（document 视图的跟底标记）在
  `REFRESH-CHAT-BUFFER-PANE :FOLLOW T` 里从来没被置回去，滚轮往上翻过 / 方向键把光标挪出
  可视区之后就不再跟底，新内容长在屏幕下面；② 可见行筛选取的是「窗格底边 + 两档余量」，
  压进下边距的半行照画、被窗格裁掉，就成了那条线。现在 `:FOLLOW T` 同时恢复 document 的
  跟随，底边只画**整行**（跨过页区下沿的行不画），下边距里一个墨点都没有。探针：
  `dev/repl/probe-bottom-sliver.lisp`（修前「差 40 像素到底」那一条会失败）。
  状态行高度变化时补画对话区那段留着：它管的是另一种情况（状态行那 6 像素窄带）。

## 2026-10-25

- 包术语统一：`code/extensions/` → `code/builtin-packages/`，
  `code/plugin-manager/` → `code/package-runtime/`，`eikonal.extensions` →
  `eikonal.package.runtime`；清单固定为 `eikonal-package.sexp`，运行时入口统一为
  `load-package` / `unload-package` / `list-runtime-packages`，不再保留 plugin 别名。
- 三个 checkout 的目录名与远端对齐：`cl-deepseek-harness/` → `eikonal.harness/`，
  `mcclim/` → `eikonal.clim/`；ASDF 系统名不变。
- 门禁拆成两个 scope：`dev/check-all.sh` 只验 eikonal 闭包（结构 + 构建），
  `--full` 另跑 21 个审计，`--workspace` 另验 harness 全量伞。默认门禁不再被
  harness 的内部系统遮挡。
- `tools/check-style.py` 增加 `dup-package-symbol` 与 `dup-definition` 检查：同一文件的
  同名定义、同一 `DEFPACKAGE` 的 `:export` / `:import-from` 重复符号（大小写不敏感）
  都会报出来。变体命名统一用 `*` / `+` 后缀。
- 清理 `eikonal.api` / `eikonal.document` / `eikonal.math` 包定义中的重复导出与导入。
- 运行时 API 边界：math / rich-text / image 改为只依赖 `eikonal.api`（CLIM 与 rich-text
  直接使用的 Cluffer 除外），不再引用 `eikonal.editor.base` / `eikonal.base` 内部符号；
  `check-package-runtime` 增加依赖断言。
- 键盘宏接线：`C-x (` 开始、`C-x )` 结束、`C-x C-k` 重放（`C-x e` 已是开关编辑区），
  命令复用 `esclados.keyboard-macros`，`check-keybindings` 覆盖绑定。
- `eikonal.editor.base` 与聊天模型解耦：`eikonal.editor` 显式依赖 `eikonal.chat`；
  `editor.base` 可单独构建（`check-structure` 新增断言）。
- `chat.lisp` 按分节拆出光标/选区/折叠/滚动/会话刷新到
  `chat/chat-transcript-caret.lisp`（2,367 → 1,127 行）；`help.lisp` 拆出交互命令到
  `help-commands.lisp`（2,168 → 1,609 行）。行为由聊天窗格/帮助审计覆盖。
- 归档：`papers/` → `documentation/reference/README.md`，Second-Climacs 手册 →
  `documentation/history/second-climacs-book/`；`eikonal.package.runtime.asd` 移到
  `code/package-runtime/`，插件目录按新位置解析。
- 许可：核心 ASD 补 `:license "BSD"`，`typesetting/LICENSE` 与根 `NOTICE` 补齐。
- 公共 API 升到 v3：新增 `defface` / `deftheme` / `custom-theme-*` / face 查询，
  包在行内对象或装饰里写 face 名字即可随主题换色。
- 新系统 `eikonal.theme`：face 注册表、Emacs 风格 `deftheme` / `custom-theme-set-faces`
  / `load-theme` / `disable-theme`、face 继承与用户覆盖、内置浅色/深色/高对比主题；
  正文、光标、链接、补全浮层、Markdown、公式与窗格底色已接线，`M-x list-themes` 等命令。
- 新系统 `eikonal.package`：本地目录归档、`archive-contents.sexp`、版本约束、依赖事务、
  暂存/回滚安装、升级/删除、`selected.sexp`，以及运行时包与主题包；
  `M-x list-packages` / `load-package` 等命令。运行时发现器把
  `~/.eikonal.d/packages/` 纳入扫描。
- 数学矩阵构造函数：`Bmatrix`（花括号）改名为 `bmatrix*`；`bmatrix` 恢复为方括号。
  这个大小写碰撞此前让 `bmatrix` 实际返回 `:brace`。
- P2 工程入口：新增 `Makefile`（`make check/audit/workspace/style`）、
  `eikonal.test`（`asdf:test-system "eikonal.editor"`）；`check-style.py` 增加
  `--tracked`，门禁不再被未跟踪的临时探针挡住。不接 GitHub Actions，门禁只在
  本地/自建环境跑。
- 文档重组：README 压到快速开始 + 键位 + 地图；状态集中到 `status.md`；新增
  `extending.md`、`CHANGELOG.md`、`documentation/README.md`；`local-progress.md`
  与聊天窗格设计稿归档到 `documentation/history/`。
- 帮助系统与 M-x 选择器完成（`C-h` 一族、smex/ido）。

## 2026-10-23

- document 模型 Phase 0–5 集中落地：协议、缓冲区后端、kill-ring fragment、
  注解与 `.eik`、renderer/Document 窗口、命令级事务与 document undo、聊天/帮助
  document view、公共 API v2。
- 版本化插件系统 Phase 1：清单、发现、API 版本、生命周期、`M-x list-plugins`；
  Markdown 作为第一个语言插件。
- 代码整理：聊天 GUI 收进 `code/gui/clim-esa/chat/`，插件管理器独立到
  `code/package-runtime/`，Second-Climacs LaTeX 手册归档到 `documentation/history/second-climacs-book/`。
- 全局 kill ring 存 `document-fragment`，带来源并可跳回；公式/图片/富文本跨缓冲区。

## 2026-10-19～20

- harness 架构收口：伞表改为生成物，拆成无宿主核心（186 系统）与宿主（22 系统）；
  抽出 `boot/turn`；minimal 档的 profile 与进程宿主分开。
- 编辑器镜像不再含 socket/terminal；聊天后端只按需加载。
- 会话续聊、空闲回收、真正拆 agent；实时回答/思考投影；dsh 改名 `eikonal.harness`。

## 2026-10-08～17

- 撤销/重做；`C-x b`；模型问人；实时思考；窗口位置；初始化文件。
- 标签栏去掉，缓冲区名由 mode line 承担；聊天折叠框；落盘与看门狗。
- Markdown/代码卡/表格；Noto + FreeType 字体回退；统计行、复制按钮、用户气泡、图标线稿。

## 2026-09-29～10-03

- 目录与文件成为对象；聊天框接 harness；文件读写与可运行的 `.eik`。
- 聊天输入框换成真文本窗格；面板挪左；开窗默认只显示聊天面板，`C-x e` 开关编辑区。
- 聊天接 standard 档。

## 2026-09-23～28

- 大幅精简：Common Lisp 语言支持与 8 个 vendored 项目删除；语言支持改为插件。
- 模式层、窗口分区、标签栏（后删除）、公式修复。

## 2026-09-20～22

- 文本度量改成每行实测（不等宽/不等高）；富文本框架（decorations + 行内对象）。
- 收编 Second-Climacs 及依赖仓库，统一 `eikonal.` 系统/包前缀；CLIM 与 SDL2 移出为独立仓。

更早的逐条记录：`git log -p -- documentation/history/2026-11-history-logs.tar.gz`。

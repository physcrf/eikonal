# 当前状态

> 状态：current；最后核对：2026-11-23（MI1 数学输入层；UD2 buffer/tree 形状对偶；
> 行内对象编辑协议收口、
> 公式 Enter/样式、C-m/C-M、MI1 数学输入与分层表 v17；身份 persona 可按会话选/按页面推；门禁分层：
> `make check` = quick，
> `make audit-weekly` = full。最后核对是**文档**的日期，不等于门禁运行日期——full 的数字看下一行）。
> 最近一次 full：**2026-11-23 151/151**（`--full`，12:46:30–12:51:46，316s，0 失败 0 重跑）。
> 两轮 2026-11-16 审查收口：
> 空行/列表/水平线/块缩进/代码抬头、smart-case、CJK 避头点、surface 粘贴对象，以及
> GUI 几何/引用/表头/宽表）。
> **本文是状态的唯一事实源**：能力矩阵、已知缺口、当前验证结果只在这里维护。
> 逐日验证记录归档在 [history/2026-11-verification-log.md](history/2026-11-verification-log.md)；
> 其他文档只写设计与做法，不复制状态表。
> 代码基线：核心 `v0.8.0`（tag `v0.8.0`）；九个包同为 `v0.8.0`；运行时 API **v15**
> （`eikonal.api` 分层表 v17）。
> 近期收口：UD1/WB1（2026-11-05）、DS1/CL1（2026-11-10）、0.3.1/0.4.x 的命令层与 API
> 收缩；2026-11-22 行内对象协议/GC1、UD2，2026-11-23 MI1 与 0.8.0 发布；
> 细节见 [CHANGELOG.md](../CHANGELOG.md)、[releases/README.md](releases/README.md) 与
> [archive/README.md](archive/README.md)。2026-11-12 对话按工作区分层、`C-x l` 切换；
> 2026-11-13 GS1/ST1 收口（全量 223–229s、启动 warm 7.5s）；2026-11-16 两轮全量审查
> 收口（21 条 + GUI 显示 13 条，提交见 CHANGELOG 同日条目）。0.2.0 计划、T8 与迁移期
> 文档已归档，缺口以本文 §3 为准。

## 0. 一句话（0.8.0）

**0.8.0 已发布**（2026-11-23）：把 11-10 之后的 GUI/公式批次（GC1）、buffer/tree
存储对偶（UD2）与 TeXmacs 式数学输入（MI1）一起收口；核心与九个包都升到 0.8.0，
运行时 API 15（分层表 v17）。发布说明见 [releases/0.8.0.md](releases/0.8.0.md)，变更摘要见
[CHANGELOG.md](../CHANGELOG.md)。

- 版本：核心（含内置主题、`eikonal.typesetting`、`eikonal.utilities.print-items`）
  `0.8.0`；九个包 `0.8.0`；运行时 API 15，分层表 v28（376 个导出 = 134 / 82 / 160）。
- 门禁：**151/151，`--full`，343s（2026-11-23 09:04:59–09:10:42），0 失败 1 重跑**；
  日常回归门 `make check`（`--quick`，21 个审计）2026-11-22 实测 **57s**（20:18:56–20:19:53）。
  `--core` 白名单 120/151，**170–173s**；`--core --fast` 跳过 11 个慢/边缘审计，**140 项 / 131s**
  （`--core` / `--core --fast` 仍是 2026-11-15 的数，本轮未重跑）；冷 fasl 缓存下的
  56m/50m 数字不再代表现状（见 [GS1](archive/2026-11-GS1-gate-speed.md) §7）。
- MI1（2026-11-23）：部分结构/自动配对/标识符/M-f/M-s、Delete 方向、Shift 扩选与 Esc；
  500 节点击键 p95 约 3–6ms（门槛 16ms）。核心新审计 `formula-partial-input`（26）、
  `formula-caret-selection`（12）、`formula-typing-perf`（4）进 `--full`；包侧四份新测试。
- UD2（2026-11-22）：`check-document-shape`（32 项）与 `check-eikon-roundtrip`（16 项）
  进 `--full`；`code/gui` 里 `tree-document` 的命中 69 → 35（剩下是开窗/存盘/投影
  边界）；`write-document-to-stream` 的页面投影与 eikon 的 codec 现在同一个实现。
- 启动：warm 源码 **7.5s**（selected 档；默认 all 额外加载本目录全部运行时包，启动更久）、
  `--core` **3.5s**；`--core` 过预检（core 恢复 + `image-status`
  + clim mtime），过期/损坏回退源码（见 [ST1](archive/2026-11-ST1-startup-fast.md)）。
- 包测试与边界：`check-package-repos.sh` exit 0（2026-11-14；九包 + 边界 + workspace + 跨包 + auto-load 全过）。
- CL1 细节见 [CL1 原文（batch2 包内）](archive/2026-11-archive-batch2.tar.gz)；
  0.2.0/拆包等历史见 [CHANGELOG.md](../CHANGELOG.md) 与 [archive/README.md](archive/README.md)。

### 0.1 工作台视角（摘要）

按 [architecture.md §1.0](architecture.md) 的个人工作室定位，当前能力按层看是这样；
**只是摘要，能力事实仍以 §2 为准**。表中没有「生态/第三方」一档：出现第二个用户之前
不做这些，也不作为验收口径。

| 层 | 已有 | 缺口（个人工作流；[platform-roadmap.md](platform-roadmap.md) 已降级为排序参考） |
| --- | --- | --- |
| 命令层 | 用户/内部命令可见性迁移完成；命令元数据（`:safety` / `:undo-group` / `:approval` / `:agent-callable`）与 `call-command` 公共入口随 0.3.1 收口；M-x 与帮助只列用户命令 | 无（0.3.1 已收口）；白名单扩容按需 |
| 自省 | `C-h` 全套 + `help-data`；agent 侧 38 个平台工具与 help 同源（四档 11/15/24/38；后端默认 `editor-act`，`run.sh` 2026-11-21 起默认 `runtime-dev` 38 个）；失败结果带结构化 backtrace/restarts，`inspect` 覆盖 buffer/decoration/message，`:restart` 可调用（A2），API 15 | 写闸代码默认关、`run.sh` 2026-11-21 起默认开（自开发回路，`--no-dev` 关）；live 写逐次审批，可授会话级 grant（LV1，关会话/撤销即失效）；默认 `editor-act` 的 `editor-edit` 直接改当前页面（缓冲区或 tree document 的单行 run）；宿主运行时写随 `run.sh` 默认开；命令可调用性读命令元数据（现有 14 条声明 `:agent-callable`），无核心白名单 |
| 会话 | 每目录/文件一条 AI 会话；同工作区多条对话用 `C-x l` 切换（落盘按工作区分层）；harness 为可选同进程后端 | 权限与审批收口、评测（P2；EV1 判据未满足） |
| 包与扩展 | 清单/版本/依赖/安装、`eikonal.api` 分层、九个包 | LSP；个人包文档与索引 |
| 应用 | typeset、chat、dired、eikon、image、link | 0.2.0 已收口；后续按 §3 缺口 |

2026-11-20：窗口标题固定回 `Eikonal`（不再带 git hash）；默认包加载改为
`AUTO_LOAD=all`（本目录全部运行时包）；tree 页面并入
「当前页面」（聊天正文、M-x `save-buffer` / `write-file`、`C-x C-q`、平台 page-root/
条件），`SESSION-EDIT :INSERT-NODES` 补上只读门，代码块行首回车光标与带注解粘贴的
注解位置/撤销收口；单审计全绿，未跑全量门禁，详见 [CHANGELOG.md](../CHANGELOG.md)。
块内编辑保留注解/对象、`editor-buffers` 等剩余 buffer-only 入口仍是 §3.1 的缺口。

## 1. 验证（当前）

2026-11-20 起门禁分三层（理由：记账类检查秒级，却会把一次打字改动挡在门外；
而 146 项全量是周检的量）：

```sh
make check                              # 日常回归门（约 65s）：结构 + 构建 + 21 个核心审计
make audit-weekly                       # 周检/发版：--full 全量（146 项），记账类算红
make hooks                              # 装 commit-msg：承重提交当场要 Invariant/Verified
make workspace                          # 另跑 harness 全量伞（162 核心 + 6 宿主）
(asdf:test-system "eikonal.editor")     # 等价于 make audit-weekly
```

- `make check` 的审计名单在 `dev/audits/quick-core.txt`：只收「最近 30 天失败过」和
  「保护当前改动面」的，2026-11-20 实测约 65s。慢且从不失败的界面大审计（`command-outcome`
  67s、`main-surface` 59s、`document-surface` 49s…）只在周检里跑。
- 记账类（style / file-size / 吞错 / 名字冲突 / commit trailer / doc-facts / 链接 /
  退役词 / api-manifest）在 quick 里**只警告**；周检才把账当红。trailer 由
  `make hooks` 在写提交时强制，不再用「最近 20 个承重提交缺 ≤ 2」卡住结构段。
- `--advisory` 可让结构段全部只警告（排查用）；`--full` 仍是原来的全量语义。
- 2026-11-21：`make check` 21 个核心审计，实测 54–60s；`check-chat-composer-bar`
  （卡片/任务条/布局，53 项）与拆出来的 `check-chat-composer-tree-page`（tree 页面
  `new-chat`，4 项）都回归 quick：后者用全新 frame + 一次 frame 线程交接，不再受
  前面 UI 操作影响。门禁数字以本地 `dev/gate-report-quick.sexp` /
  `dev/gate-report-full.sexp` 为准。

2026-11-22 最新一次（行内对象编辑协议 + 公式 Enter/样式 + C-m/C-M + 分层表 v16 收口）：
`./dev/check-all.sh --full` → **146/146 CHECK-ALL-OK**（20:21:58–20:27:05，307s，0 失败
0 重跑；`check-chat-surface` 149、`check-typesetting-blocks` 44、`check-main-surface` 151、
`check-visual-baseline` 31）。
更早的 11-15 / 11-14 运行记录不再抄进本文：逐日验证见
[history/2026-11-verification-log.md](history/2026-11-verification-log.md) 与
[CHANGELOG.md](../CHANGELOG.md)；当前数字以本地 full 报告为准。
`make packages` / `make workspace` 的最近结果见发布说明与 `dev/.gate.log`。

逐日验证记录（2026-11-02～2026-11-10，含每次审计数、耗时与已知红）已归档：
[history/2026-11-verification-log.md](history/2026-11-verification-log.md)；
2026-11-01 及以前见
[history/2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz)。

`--workspace` 是跨仓集成检查，加载的是整个 `eikonal.harness`，不属于编辑器的依赖闭包；
它失败时应先看 harness，而不是先怀疑编辑器。两个 scope 分开正是为了避免互相遮挡。

## 2. 能力矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| 源码文档空行 | ✅ | 空行占一行、光标可落在空行；聊天摊平投影仍按消息间距（节点带 `:MESSAGE`），不因排版改动多出空行；`check-typeset-surface` 35 项 |
| GUI 显示几何 | ✅ | chat 转录 surface 跟随 chat 列宽/窗口缩放；编辑区开合与 `C-x C-f` 不再把内容装进看不见的窗格；tree 文档 info 条显示路径/模式；宽表按可用宽压缩折行，表头有底色/粗体；`check-chat-surface` 149 项 |
| Markdown 块排版 | ✅ | 列表 marker（`• `/`1. `/`☑ `/`☐ `，嵌套按 `:INDENT` 列数换算像素）、`---` 水平线、引用/代码块横向缩进、代码卡 18px 抬头让位；`check-typesetting-blocks` 44 项 |
| major / minor / global minor 模式 | ✅ | 命令表 / 变量 / 钩子 / 自动选模式 |
| 命令层 | ✅ | 用户命令 / 内部命令可见性已接入；find-file、undo/redo、C-h 一族、包/主题、isearch/query-replace、文件/窗口开关、kill-ring/document 入口、聊天用户动作、save-buffer/M-x/注释/补全入口已迁移，核心 legacy 已清零，DEFINE-COMMAND 默认 internal；Markdown/image/rich-text/math 包均已迁移 |
| 撤销 / 重做 | ✅ | 按命令分组，装饰进历史 |
| 词边界（WB1 MVP + Stage 3） | ✅ | `next-word-boundary`：中文按字、中文标点是边界，英文/代码不回归，组合字符/emoji 不拆簇；C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 共用同一边界。Stage 3：`:code`（整标识符）、`:path`（按段）、`:cell`（散文）provider，Markdown 围栏内自动切 `:code`（`mode-word-boundary-kind`）；`check-word-motion` 101 项（Stage 3 时 94）。**Stage 4 核心机制已做**：`mode-word-boundary-provider`
  （mode 注册分词器；失败/NIL/越界回落默认；代码/路径 kind 不经分词器）；分词器本身
  留在独立包。**可选 `:subword` 已做**：`mode-word-boundary-subword-p`（默认 NIL），
  `:CODE` 里按 camelCase 拆（`fooBar`、`HTTPServer` 缩写边界），命令与 C-左/右 共用；
  `check-word-motion` 101 项 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区，surface `C-y` 也走节点/注解（不再只粘纯文本）；`C-c C-y` 查看来源；系统剪贴板仍只走纯文本（`C-M-y` 可粘到 tree/buffer 的当前编辑面，只读面拒绝；`C-y` 优先用「环里没有」的外部剪贴板文本）；`check-kill-ring` 87 项 |
| 文件读写 / `.eikon` | ✅ | 纯文本 + 可运行页面；后缀 → 格式由注册表分派，核心不硬编码 |
| 自动保存 / 崩溃恢复 | ✅ | 30 秒快照到 `~/.cache/eikonal/autosave/`（`EIKONAL_AUTOSAVE_DIR` 可换，`EIKONAL_AUTOSAVE=0` 关）；`:text` 缓冲区与 `.md`/`.eikon` 树文档都拍（树文档走 mode codec；主 surface 与独立 document-editor frame 都扫；恢复为 sidecar 后正常打开）；关 modified 缓冲区前有 Save/Discard/Cancel 确认；`M-x recover-autosave`；见 [autosave.md](autosave.md) |
| 字面量增量搜索 | ✅ | `C-s` / `C-r`，缓冲区与聊天历史 |
| 搜索大小写（smart-case） | ✅ | `C-s`/`C-r`/`M-r`/`M-q` 共用：query 全小写不分大小写，含大写才区分；`check-isearch` 29 项 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`）；同一套 smart-case |
| 补全 | ✅ | provider / 浮层 / 异步源；LSP 客户端未接 |
| 帮助 `C-h` | ✅ | 帮助缓冲区、链接、apropos、lossage；M-. 跳定义、M-? 列引用（xref v1，`check-xref`）；Info 阅读器未做 |
| 多窗口 / 分区 | ✅ | 分/合窗格、窗口位置 |
| 键盘宏 | ✅ | `C-x (` / `C-x )` / `C-x C-k`；命令复用 esclados |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘、minimal/standard 两档、动作空间四档（`EIKONAL_CHAT_MODE`，后端默认 `editor-act`、`run.sh` 默认 `runtime-dev`，部署级）；身份 persona（`M-x chat-persona`，显式会话档 > 按页面推 > 部署默认，闭集）；顶栏显示目标 / 计划模式 / 待办短标签，操作走 `M-x goal` 等命令与 `C-c a` 前缀键（`check-chat-goal`）；折叠直接用 `eikonal.fold`，跑着时的鲸鱼直接用 `eikonal.image` 播 `running-whale.png`（无 image 包时退回向量帧）；外观走可加载的 `eikonal-chat-dsh` 主题（不加载则纯文本） |
| 折叠机制 | ✅ | 核心系统 `eikonal.fold`（`code/fold/`）：`fold-state` 展开状态 + `fold-group-adjacent` 相邻分组；聊天策略/界面适配分层；`check-fold` 31 项 |
| 聊天节点坐标 | ✅ | document 模式折叠/选择/光标统一 `(消息下标 . 偏移)`；折叠行偏移 -1 |
| 图片缓存/格式 | 🟡 | P0–P5 完成：懒加载 bitmaps、显式 `:format`、文件头 sniff、失败原因、文件/像素上限、缓存字节预算、16 位/浮点归一化、`width`/`max-width` 与 `insert-image`、`image-open` 只读查看器、alt 可撤销；SVG 后端（固有尺寸 + `rsvg-convert`）、聊天图片按会话锚点解析（`eikonal.image` `333fd8f`、`eikonal.clim` `b1b99a1`）、页宽自适应与异步解码（I5，0.2.0）；**APNG 文档内播放**（0.3.0）：chunk 解析、帧重建/合成、播放时钟、surface/document window 区域重绘、暂停/重播、缓存与预算、降级；缩略图重采样、GIF/WebP 动画、系统剪贴板贴图/拖放未做（见 [image.md](image.md)） |
| PDF 引用对象 | ✅ | `pdf-image`（path/page/dpi，懒渲染/缺后端占位，`.eikon` 只写引用） |
| 对象类型（开放） | ✅ | core 内置纯文本 / 富文本 / 缺包占位；图片 / 公式 / 链接 kind 由对应包注册（缺包时落 `:FOREIGN` 占位）；显示、指认、复制粘贴都通 |
| 内容样式收口 | ✅ | `content-face-*` 统一 help/chat/包列表/补全/状态行；没有第二套内容 `:face`/`:ink`/`:text-style` 表；由 help/chat/包列表/补全/主题审计覆盖 |
| 公式直接编辑 | 🟡 | 空公式插入、Tab 空槽、子式/字节级键入与退格、常用结构（分式/上下标/根式/矩阵/求和等）、结构选区与 copy/cut/paste、前缀补全与模板菜单已落地；公式键收在 `formula-editor-table`（2026-11-23），公式外不再占 Tab/M-f。完整清单、限制与命令见 [formula-nodes.md](formula-nodes.md) §3。补全浮层/图形菜单未做 |
| 公式撤销 | ✅ | `document-undo`/`redo` 优先（连续键入按命令事务合并）；公式自己的栈只在没有 session 的回落路径里有效，不是第二条并行历史 |
| 公式编辑事务 | 🟡 | surface 上打字走**原地 object-edit**（document undo；连续键入按 `:key` 合并成一步，段落缓存按节点/对象编辑指纹只重排被改对象的段）；结构命令仍换节点（旧对象退回编辑前）。没有 session 的预览/测试才走 object-edit 回落。pane layout 仍每键重建，但段落缓存按节点失效（500 段含公式 headless 热排约 0.6ms/键）；提交粒度尚未完全收口 |
| 统一 document 模型 | ✅ | 顶层与块级都已收口（[UD1](archive/2026-11-UD1-unified-document.md) Stage 0–5，2026-11-05）：`document-position` = 路径 + 偏移，块/单元格可寻址；`.md` 默认树文档 + raw span 最小重写（未编辑区域逐字节保留）；聊天代码/表格是 block 节点，不再按属性反推；块/单元格可编辑、可撤销。残余：真实窗口的视觉基线（`visual-baseline` 的 12 张已随 chip 改动重建，2026-11-06） |
| document 节点布局 | ✅ | `eikonal.typesetting` + `document-surface-pane`：盒/行/块、光标、选区、滚动、布局缓存、对象命中；样式按 annotation span 生效；txt/md/eik 默认主编辑区走 surface，line view 可一键回退 |
| mode document 能力 / session | ✅ | Phase A–F 已接入：能力/操作白名单、`session-edit`、`document-surface-pane`、`text-mode`、`eikon-mode`/tree backend、Markdown 树 session 命令、主编辑区 surface；line view 保留 fallback |
| `eikon-mode` / `.eikon` | ✅ | `eikonal.eikon` 包提供 `.eikon` v3 页面（v1/v2 照读）与 `eikon-mode`；与 `.md` 目标同一套 document 模型（各自一棵树；页面是 codec），公式/图片/链接/嵌入文档对象往返，块 v2/v3、只读 header、主窗格 tree surface、line view 回退；旧 `.eik` 后缀已退役 |
| 嵌入文档引用 | ✅ | 按 path/title 保存，只读预览，`C-c C-o` 打开；`M-x eikon-import-document` 铺平 |
| 宿主 Lisp 模式 | ✅ | 核心自带 `eikonal.lisp-mode`（`.lisp` / `.asd` / `.cl` / `.lsp`）：`IN-PACKAGE` 跟踪、`mode-evaluate`、`mode-defun-bounds`、`mode-symbol-at-point`、注释/字符串/关键字 font-lock（变更行起增量扫描）。键：`M-.` / `M-?` xref，`C-c C-d` describe，`C-M-x` defun，`M-:` expression，`C-x C-e` last sexp，`C-c C-e` region，`C-c C-m` compile defun，`C-c C-k` load file，`C-c C-r` REPL，`C-c C-j` 提交 REPL（`*Lisp REPL*` 里 `C-j` / `C-RET` 同效），`C-c C-f` 刷新 font-lock，`C-c C-g` 清 REPL 输入。`check-lisp-mode` 57 项；见 [LM1](archive/2026-11-LM1-lisp-mode.md) |
| `text-mode` / `.txt` | ✅ | `.txt` / `.text` / 无后缀回落到 text-mode；能力只有 text.edit/selection/copy，codec 是纯文本；对象/块拒绝且不改正文；含对象的缓冲区进入时只读并显式诊断、存盘拒绝 |
| 包运行时 Phase 1 | ✅ | 发现 / 清单 / API 版本 / 生命周期 / UI |
| face / 主题 | ✅ | `eikonal.theme` + API v3；face 可继承/覆盖，主题可叠加，不动包代码；core 只留通用 UI face，`formula` / `markdown-*` 由对应插件 `defface` |
| 包系统 | ✅ | `eikonal.package`：目录归档（内置只含 `code/themes/`）、版本约束、依赖事务（冲突回溯）、安装/升级/删除、selected、主题包、启动自动加载、可标记包菜单；安装复制跳过 `.git`/`_eikonal-fasl`/`dist` |
| 包依赖锁文件 | ✅ | `<package-directory>/package-lock.sexp`：`:format` / 生成时间 / 按包名排序的 name/version/systems/requires；安装/升级/删除后原子刷新；启动检查缺锁只提示，版本/依赖/系统漂移、缺包、禁用包写显式 WARNING；`M-x package-write-lock` / `package-verify-lock`；第一版只做快照，不参与求解 |
| 默认包加载 | ✅ | `run.sh` 默认 `EIKONAL_PACKAGES=1` / `PACKAGE_PATH=EIKONAL_DIRECTORY`；自动加载缺省 `:all`（`auto-load.sexp` 可存 `:selected` / `:none`）；`:all` 在开窗时执行工作区包代码，工作区需可信；headless 构建不跑包自动加载；`:all` 递归加载本目录所有运行时包（冷启动慢）；`AUTO_LOAD=selected` 只装 `selected.sexp`，`EIKONAL_PACKAGES=0` / `AUTO_LOAD=none` 退出 |
| 包加载/卸载 | ✅ | 加载先递归 `:requires`（eikon → link/math/image、latex → ebib）；卸载有已加载依赖者时拒绝，需 `:force`；推荐包集 + `M-x install-recommended-packages` |
| 包运行时 API 边界 | ✅ | 九个可安装包（markdown / math / image / link / smex / eikon / pdf / ebib / latex）都以 `eikonal.api` 为入口，另按需依赖 CLIM / rich-text / 彼此的公开系统；rich-text 已入核，直接依赖 editor.base / clim |
| 包运行时 Phase 2 | ✅ | 钩子归属、禁用状态持久化、命令/键绑定清理（按清单命令） |
| Markdown 包 | ✅ | 树文档 + 源保真 codec（UD1）：块节点带 raw span，未编辑区域逐字节保留、编辑只重写被碰块；声明 v4 document 能力与 `:markdown` / `:markdown-tree` codec；块/表格按 block box 排版 |
| Markdown 表格边界 | ✅ | 转义竖线、空单元格、首尾竖线、对齐、序列化转义、结构编辑区间；`check-markdown-table-edges` 42 项 |
| Markdown 结构编辑 | ✅ | 树 session 直接改节点：任务框 `C-c C-t`、插入块 `C-c C-h/e/q/l`、复制代码块 `C-c C-b`、表格命令见下一行；旧 span 结构命令（bold/italic/标题/列表/引用/围栏/链接）已于 Stage 5 删除 |
| Markdown 表格结构 | ✅ | 插/删行（`C-c C-i` / `C-c C-k`）、插/删列（`C-c C-j` / `C-c C-m`）、对齐循环（`C-c C-a`）、Tab / Shift-Tab 换格；表头/分隔行/最后一列保护；一次命令一个事务、一次撤销；`check-markdown-rewrite` / `check-markdown-surface` 覆盖 |
| 主编辑区切 surface（F） | ✅ | 有文件或普通命名的 txt/md 经 `show-buffer`/打开文件默认把主窗格换成 document-surface-pane（txt 走 buffer backend、`.md` 走 tree backend），`.eikon` 打开也在主窗格用 tree session；`C-x C-v` 切换、`C-c C-r` 回 line view（回退后 auto 关闭；surface 里 `Esc` 开/收聊天面板，line view 里 `Esc` 回 surface）。光标/选区/滚动迁移、编辑/保存/回 point、M-w/C-y kill ring（`C-y` 保留公式/图片/富文本节点与注解）、C-s/C-r surface 搜索已通；`.eikon` 回 line view 显示只读源码缓冲区，再切回复用同一棵 tree document；IME 的 preedit/候选框定位、非 ASCII/IME 提交字符走 session、txt/md/eikon surface 分窗（每窗独立 session/view state 与撤销归属）、回车/C-k/C-w/C-y/C-x u、C-M-0 关分窗、C-M-1 提升额外 surface、滚动回 line view 等 surface 编辑/窗口状态已接 |
| 面板统一（G） | ✅ | 主题列表、帮助、包列表默认入口是 read-only document session；聊天 document 视图是可刷新只读 session；主聊天面板的 surface **从第一帧就是**（T8c-3③ 旧自绘窗格连同 2 个实现文件、旧类、frame 槽一起删了，约 2704 行；`check-chat-surface` 现覆盖 100+ 项，以脚本输出为准） |
| 其他语言包 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ✅ | 用户确认真实桌面 fcitx 可用；`check-ime` 覆盖 committed text/组合态管线 |
| Info 阅读器 | ✅ | 最小阅读器（A2）：`C-h i`、菜单/索引跟随、`n`/`p`/`g`/`l`/`i`、`q`；不是完整 Info |
| CJK 断行禁则 | ✅ | 收尾标点（`。、，！？；：）」』` 等）不起行，起始标点（`（「『` 等）不收行；规则只在 `%breakpoint-at`，`check-soft-wrap` 46 项 |
| 长会话重画 | ✅ | 首帧线性（800 条约 0.9 秒，CLIM 度量，`check-layout-perf`）；二次重画 10–55ms，追加 25–70ms；行度量已缓存 |

## 3. 已知缺口

### 3.1 document / 编辑区

- **DS1 / WB1 / UD1 已收口（2026-11-05～10）**：document 节点树是唯一存储；词边界
  `next-word-boundary` 统一 C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS`（中文按字、
  emoji 不拆簇）；`.md` / `.eikon` 同一套 document 模型 + raw span 源保真。收口记录见
  [history/2026-11-completed-work.md](history/2026-11-completed-work.md) 与三份 archive 文档。
  残余：树文档 IME/搜索已有单测；视觉基线随 chip 重建；C2 的两条预算
  （1MB 单行 ~100ms/+7MB、20k 行 C-右 ~7ms/+5MB）在 `check-perf-budget`。
- **主编辑区**的 txt/md/eik 默认走 `document-surface-pane`；line view 保留为
  `C-x C-v` / `C-c C-r` 的 fallback（line view 自己的 `Esc` 回 surface；surface 里
  `Esc` 是聊天面板开/收，不换视图）。剩余细节是少数全局命令的 surface 版本、
  真实物理输入法回归和主编辑区/独立 surface 窗口之间的窗口位置同步。
- Phase A–F 已接通；Phase G 的面板统一也已完成，主题、帮助、包列表、聊天 document
  视图都是只读 document session。主聊天面板的 surface **从第一帧就是**（T8c-3③：
  旧自绘窗格连同 2 个实现文件、旧类、frame 槽一起删了，约 2704 行；
  `check-chat-surface` 现覆盖 100+ 项，以脚本输出为准）。聊天输入框与主窗格也已是 surface（T8b-2c/T8d），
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
  抢 viewport」）；`check-chat-surface`/`check-window-switch` 覆盖。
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
  （2026-11-22 已修：`d0b8b8ce`；`check-main-surface` 145 → 151，读→写/写→读
  两个方向都验命令表与 `document-surface-editable-p`）。
- 直接编辑（不在命令里）与跨缓冲区编辑不再是旁路：每次编辑自成 document 事务
  （`with-document-edit`），撤销覆盖；它们没有命令级分组，跨缓冲区原子编辑明确不做。
  Q1-C2 已把派生缓冲区的原生写收成 `code/base/derived-buffer.lisp` 的显式 API。
- 公式节点写路径的设计见 [formula-nodes.md](formula-nodes.md)（K1a–K1d）。已落地：
  K1a（只读 `formula-node` 树、文本位置 ↔ 子式路径）、K1b-1（节点替换原语）、
  K1b-2a/2b（`with-formula-edit` 提交换节点、编辑状态按节点下标重新解析）、
  **K1b-2c（值式提交）**、K1c-1（断点单元 + 增量排版）、K1c-2a（对象自带行内盒）、
  K1c-2b 第 1 步（core 盒打包原语 + API 导出）。
  `document-object-edit` 现在只剩「没有 session 的预览/测试」这一条回落（K1d 已
  落地）；K1c-2b 第 2 步的子式盒/命中已落地，断行按子式独立单元（L5）另立。
- P4 输入模式第一步（2026-11-14）：`insert-formula` / `insert-formula-at-caret`
  （`.eikon` 的 `C-c C-m` 已改为插空公式，不再读 Lisp）、`Tab`/`Shift-Tab`
  空槽导航、`C-c C-]` 退出；typed parser 认符号表名字与 `<=`/`>=`/`!=`/`->`，
  `sqrt`/`root`/`frac`/`binom`/`abs`/`floor`/`ceil`/`cancel`/`boxed`/`overbrace`/`angle`/`norm`/`matrix`/`pmatrix`/`bmatrix`/`vmatrix`/`cases`/
  重音/`sum`/`prod`/`int`/`sin` 等函数变模板并进第一个空槽，`C-c C-\` 符号名补全，
  `\alpha` 和 `...` 也认；普通方向键按子盒中心走子式；文档 undo 删掉插入的
  公式后编辑状态不再抓着缓存对象。
  `check-formula-input` 282 项、`check-formula-nodes` 59 项、`check-formula-click`
  45 项、`check-math-objects` 70 项、`check-eikon-mode` 82 项、
  `check-eikon-surface` 24 项。真实 surface 会刷新带选区的公式（高亮不报错）；块内公式也走 object-edit，document undo/redo 保持公式对象身份。
  仍未做：符号补全浮层、图形模板调色板、
  矩阵/定界符向导、跨层的多父选区。键入/结构命令出错会回滚 undo/redo 并清掉半途状态；
  文本叶连续插入已按一段 undo 合并；结构命令各自一条。`.eikon` 里 math 的键位由 eikon 在公式输入中
  委托回来（`C-c C-i/t/k/l` → insert/type/delete/last，`C-c C-q` → 退出），
  `C-c C-m` 仍是插入空公式，`edit-formula-at-point` 只剩 M-x。
- 公式修改在 document surface 上走**节点写路径**（换节点的事务、document undo）；
  在普通缓冲区里公式仍是原子 item，结构编辑走 object-edit 回落。跨行/块级布局按
  文本行（一行一个节点），这是“直接编辑”的下一层。
- 链接打开已统一到 `open-link`：surface/聊天只读点击打开、可编辑用 `C-c C-o`；
  默认复制，`*open-link-function*` 可配外部打开。`link-object` 可插入/编辑（eikon），
  颜色走 `link` face，`M-n`/`M-p` 导航，每窗后退/前进历史（`link-back`/`link-forward`）。
  见
  [link-system.md](link-system.md)。

- **块内编辑仍会丢注解/属性**（2026-11-20 记录）：heading / list / table / code 的 run
  内编辑通过「重建块 → 替换顶层节点」实现，块里的 `:PRESENTATION` 注解（`.eikon` 富文本）
  和插入节点的 attrs/行内对象不会保留；表格跨格编辑还会留下空 `text-run`。修复要动
  document 写路径与撤销语义，单独排期。
- **页面身份的剩余 buffer-only 入口**：`editor-buffers` / `editor-read` /
  `platform-selection` 的 `:buffer` 仍只认 buffer，tree 页面不会出现在 AI 的 buffer
  列表里；聊天正文、M-x 保存、`C-x C-q`、平台 root/条件已改走 session。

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
- 收尾追加、滚动已增量；实时尾巴只重排变化的消息。
- 刷新会保留光标/选区/滚动；篇末 `(count,0)` 映射到最后一条消息；落盘失败会显示到
  迷你缓冲（`*chat-store-error-hook*`），不再只进 `*WARNING*`。
- 流式正文（思考/回答）以带 `:LIVE` 的节点就地增长：那口钟每 50ms 核对一次实时槽，
  重画按 60ms 限流（`+CHAT-LIVE-REFRESH-INTERVAL+`，见 `REFRESH-LIVE-REASONING`）；
  输入框或对话区刚被编辑/移过光标后的 0.4 秒内降到 250ms，把 frame 线程让给光标与
  打字（`+CHAT-LIVE-REFRESH-CARET-BUSY-INTERVAL+` /
  `+CHAT-LIVE-REFRESH-CARET-BUSY-WINDOW+`），手停下来就恢复 60ms；对话区往上移光标
  还会停跟底，流式刷新不会把视图拉回末尾。补拍会先记下刷新时刻，不会再和下一片分片背靠背各排一次整段
  重排。一步落盘后换成正式消息，正文不重复。

### 3.3 包与运行时

- `eikonal.api` 是插件入口，运行时 API **15**；当前 **376** 导出 = stable 134 /
  experimental 82 / internal 160，另有 **159** 个 `:private` 不导出。`api-manifest.sexp`
  是唯一手写来源，`packages.lisp` 的 `:export` 由它生成，`check-api-surface` 对账；
  规则与版本史见 [api-stability.md](api-stability.md)。九个包清单统一要求 API 13。
  清单 API 版本：markdown/math/image/link/pdf/smex/eikon/latex/ebib 13。
- 包 API 边界（2026-11-08）：`check-package-api-boundary` 全绿；双冒号 0，单冒号只余
  2 处 `eikonal.base:document` 例外；markdown 等包直接依赖 `eikonal.document`（公开协议）。
- `eikonal.rich-text` 已是核心系统（`code/rich-text/`），由 `eikonal.editor` 依赖
  加载；document 内容样式由它统一解释（`content-text-style` / `content-ink`），
  不再是可安装包。
- `eikonal.fold` 也是核心系统（`code/fold/`），只依赖 CL：`fold-state` 记展开状态，
  `fold-group-adjacent` 做相邻分组；`eikonal.chat` / `eikonal.editor` 依赖它，反向
  不成立，也没有 `eikonal-package.sexp`。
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
  ≥ 20 个包或刷新 > 50ms；autoload 生成要改加载模型，另立提案。
- 卸载会摘运行时注册与安装目录；钩子只摘包新加的回调，清单里声明的命令会从所有
  已登记命令表里摘掉（含菜单/按键）；ASDF 代码仍在镜像里。
- 主题已接线到正文/光标/Markdown 链接与标记/补全/公式/窗格底色，以及聊天选区、用户
  气泡、代码块、折叠灰、M-x 浮层、顶栏次要文字、代码卡标题/边框、表格表头/外框与
  输入框边框、mode line、isearch 命中、聊天报错；`eikonal.link` 的 `link-object`、
  renderer 的 `:link` run 与帮助链接都走 `link` face（见
  [link-system.md](link-system.md)）；warning 等仍有少量绘制点未接 face，见
  [theme.md](theme.md) §5.3。

### 3.4 其他

- `markdown-surface` 在 `--jobs 8` 下偶发 X11 protocol error（2026-11-14 复现一次）；
  已加入 `check-all.sh` 的 `serial_audit`，排干队列后单独跑，之后 full gate `:retried` 0。

- 旧 `.eik` 后缀已于 2026-11-14 退役：`eikonal.eikon` 只注册 `.eikon`，核心不再有
  `:legacy` 格式分支；旧 `.eik` 按纯文本打开，改名 `.eikon` 后可恢复对象结构。

- CLIM input editor 已不依赖 Cluffer（CL1，2026-11-10）：Edward 改用树内
  `eikonal.clim.line-buffer`，同级 `../cluffer` 已删；dired/rich-text 的 8 处旧
  `ACCEPT` 换成 `read-minibuffer-line`。细节见
  [CL1 原文（batch2 包内）](archive/2026-11-archive-batch2.tar.gz)。
- IME 真键盘按用户确认真实桌面 fcitx 可用；合成事件与组合态管线由 `check-ime`
  覆盖。Xvfb 环境里 SDL2 没接上 fcitx，那只是该测试环境的限制，不再当作阻塞。
- 审计脚本数量以 `ls dev/audits/check-*` 和 `check-all.sh` 的 `run_audit` 为准；
  `--full` 跑 151 个（149 个 `.lisp` + 2 个 `.sh`），4 个跨仓审计由 `make packages`
  调用；`check-eval-frame`（`--full`）与 `check-eval-agent`（`--quick`）已注册；
  `check-chat-composer-tree-page` 覆盖 tree 页面 `new-chat`。
  脚本总数 149。已迁包的审计在各自包仓。索引见 `dev/audits/README.md`。
- 审计门禁：单审计默认 180s 超时（`EIKONAL_AUDIT_TIMEOUT` 可调；`self-hosting` /
  `runtime-recovery` 各 900s；分组 600s）、状态目录指向临时
  目录、失败判据覆盖 `@@@ 失败` / `@@@ 出错` / `*-FAILED`；退出码失败自动重跑一次
  （`EIKONAL_AUDIT_RETRIES`，断言失败不重跑；重跑次数写进本地 gate 报告的
  `:retried`，重跑通过不再等于「一次就绿」）；`check-font-metrics` /
  `check-glyph-dump` 已有断言并在 `--full` 里，数量会变，以输出为准。
  结构段跑两条只减不增的棘轮：`tools/check-file-size.py`（文件大小）与
  `tools/check-error-swallowing.py`（`ignore-errors`，365 处 / 96 个文件）。
  纯层另有秒级入口 `make test-fast`（`eikonal.document/tests` 25 项 +
  `eikonal.typesetting/tests` 111 项，一个纯 SBCL 镜像，墙钟约 2.4s）。
  夜间门禁 `dev/tools/nightly-gate.py --once` 把 `gate-report` 按日期存到
  `dev/reports/`（本地产物），`--status` 看连续绿天数。
- **按改动选审计（Cut 3a 第一片，2026-11-06）**：`dev/check-all.sh --changed` 用
  `dev/audits/manifest.sexp` 把 `git diff`（含未跟踪文件）映到 20 条承重审计；
  没有命中的改动打印原因并回落 `--full`。每次门禁把
  `name/exit/duration/checks/failures` 写进本地 gate 报告（本地产物，
  不入库）；`check-audit-contract` 保证 manifest 覆盖每个门禁审计。
- 离屏 GUI 审计的 teardown 竞态：菜单子菜单 / 菜单按钮在 ungraft 后不再重画，
  `repaint-sheet` 要求 PORT 还在，并在检查与绘制之间按 "is not grafted" 放弃本次重画；
  SDL2 的 `*user-events*` 哈希加锁（eikonal.clim `b610e55`、`e539f11`、`59303d9`）。
  2026-11-11 实测 `check-document-surface` 连跑 20/20、`check-main-surface` 5/5 通过。若再遇 teardown
  卡死，门禁仍有 180s 超时（例外 900s）+ 重跑兜底；失败完整输出写到
  `dev/audits/_failure-<name>.log`。`check-main-surface` 不再在 teardown 里
  `DESTROY-THREAD`（等 frame 线程自己退出），此前约 1/5 的 SDL2 C 侧 double-free
  不再出现。
  只读 home 下窗口位置写入会 warn，建议把 `EIKONAL_STATE_DIR` 指向仓内可写目录；
  断言未放宽。
- 不接 GitHub Actions；门禁只在本地/自建环境跑：`make check` / `make audit` /
  `make workspace`。
- 开发期工具 `dev/reload.sh`（热加载镜像）与 `dev/self-dev/`（人机结对循环）已于
  2026-11-04 删除：作者按「改完重启」走，不再维护常驻镜像与旁路状态。

## 4. 下一步

- **当前缺口**：以本文 §3 为准，不再单独维护缺口队列。UD1 / WB1 / DS1 / CL1 均已收口，
  任务文件在 [archive/](archive/README.md)。
- **P2 判据（2026-11-06 换口径）**：Tier B core 45/45、加难集 36/36 都饱和，pass@1
  不可用（[EV1（batch2 包内）](archive/2026-11-archive-batch2.tar.gz) §1.8）；改用四个非通过率指标
  （回合数 / 墙钟 / 工具错误率 / 人工干预次数），下一步是基线测量，见
  [platform-roadmap.md](platform-roadmap.md) §P2。
- **工程健康 Q2**：Q2-A/B/C 已收口，只剩 B4 连续 7 天（[engineering-roadmap.md](engineering-roadmap.md)）。
  编辑面 Q3 已拆到 [editing-roadmap.md](editing-roadmap.md)；G3s 的 CLIM 增量重画
  spike 在 Q2-A2 之后。
- **不排期**：LSP、严格乱序 undo、HTTP 归档/签名；需要时单独立项。
- **API 面**：`eikonal.api` 导出 376 个符号（134 / 82 / 160，见
  [api-stability.md](api-stability.md)），另有 159 个 `:private` 不导出；运行时 API **15**。

## 5. 相关文档

- 架构与决策：[architecture.md](architecture.md)
- 工作台阶段与判据（原平台路线）：[platform-roadmap.md](platform-roadmap.md)
- document 目标模型：[document-model.md](document-model.md)
- 扩展指南：[extending.md](extending.md)
- 主题与 face：[theme.md](theme.md)
- 链接系统规划：[link-system.md](link-system.md)
- 包系统：[package-system.md](package-system.md)
- 迁移期文档（归档）：[archive/2026-10-document-migration.md](archive/2026-10-document-migration.md)
- 任务与归档规则：[tasks/README.md](tasks/README.md)
- 变更摘要：[../CHANGELOG.md](../CHANGELOG.md)
- 历史进度日志：[history/2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz)

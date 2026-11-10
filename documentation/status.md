# 当前状态

> 状态：current；最后核对：2026-11-10（0.4.1 已发布）。
> [UD1](archive/2026-11-UD1-unified-document.md) **Stage 0–5 完成**：路径位置、Markdown 源保真树、
> 块/单元格渲染、可编辑代码块/表格、旧路清理；[WB1](archive/2026-11-WB1-word-boundary.md)
> **完成（core）**：词边界统一 + Stage 3 provider + Stage 4 的 mode provider 与
> `:subword`；分词器包外置。门禁结果以 `dev/.gate.log` 为准）。
> **本文是状态的唯一事实源**：能力矩阵、已知缺口、验证结果只在这里维护。
> 其他文档只写设计与做法，不复制状态表。
> 代码基线：核心 `v0.4.1`（tag）；九个包仍为 `v0.4.0`（运行时 API 仍 13）。
> 核心里没有版本字段的子系统以 tag 为准。
>
> 2026-11-10：CL1 收口；`eikonal.clim` 的 Edward input editor 改用树内
> `eikonal.clim.line-buffer`，Cluffer 依赖与同级 `../cluffer` checkout 删除。
> manifest 见 [releases/0.4.1.md](releases/0.4.1.md)。
> 2026-11-10：DS1 单一存储 P4 收口；Cluffer、standard-buffer、document-adapter、
> document-edits、stealth-mixin 已删除，document 节点树是唯一存储。manifest 见
> [releases/0.4.0.md](releases/0.4.0.md)。
> 2026-11-08：定位改为**个人工作室**（[architecture.md §1.0](architecture.md) /
> §1.4）；`eikonal.api` 的 `:stable` 从 200 收到 92；markdown 的
> `eikonal.base` / `editor.base` 引用清零（见 §3.3）。

## 0. 一句话（0.4.1）

**0.4.1 已发布**（2026-11-10）：CL1 清理。`eikonal.clim` 的 Edward input editor
从 Cluffer 换成树内 `eikonal.clim.line-buffer`（缓冲区是行的向量、行是 gap
buffer，游标/sticky/slide 与 editing-stream 的 UPDATE 时间戳协议保留）；eikonal
的 8 处 CLIM `ACCEPT`（dired 6、rich-text 2）换成 `read-minibuffer-line`；同级
`../cluffer` checkout 删除。核心（含内置主题与 `eikonal.typesetting`）为
`0.4.1`，九个同级包仍是 `0.4.0`（运行时 API 13 不变）。本版说明见
[releases/0.4.1.md](releases/0.4.1.md)，变更摘要见 [CHANGELOG.md](../CHANGELOG.md)；
上一版 0.4.0 见 [releases/0.4.0.md](releases/0.4.0.md)。

- 版本：核心（含内置主题与 `eikonal.typesetting`）为 `0.4.1`（tag `v0.4.1`）；
  markdown/math/image/link/smex/eikon/pdf/ebib/latex 仍为 `0.4.0`；运行时 API 13。
- 门禁：`./dev/check-all.sh --full` → 127/127（2026-11-10 16:11，exit 0）；
  `./dev/check-package-repos.sh` exit 0，九个包测试与包边界审计全绿。
- CL1 已完成（2026-11-10）：`eikonal.clim` 的 Edward input editor 改用树内
  `eikonal.clim.line-buffer`，不再依赖 Cluffer；同级 `../cluffer` checkout 已删除。
  eikonal 核心本来就不依赖它。见
  [tasks/CL1-remove-cluffer-from-clim.md](tasks/CL1-remove-cluffer-from-clim.md)。
- 迁移期文档（T1–T9b、总规划）已压缩归档：
  [archive/2026-10-document-migration.md](archive/2026-10-document-migration.md)。
- 0.2.0 计划、T8 任务、迁移后缺口队列已归档（2026-10-31），打包在
  [archive/2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz)；
  缺口以本文 §3 为准。

**拆包变更（2026-10-27）**：rich-text 入核，markdown/math/image 独立仓库，link 数据层
迁到 `eikonal.link`，smex 迁到 `eikonal.smex`，`eikonal.eikon` 提供 `.eikon` 页面与
`eikon-mode`。拆包细节、0.1.0/0.1.1 的队列与验收见
[archive/2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz) 与
[releases/](releases)。

### 0.1 工作台视角（摘要）

按 [architecture.md §1.0](architecture.md) 的个人工作室定位，当前能力按层看是这样；
**只是摘要，能力事实仍以 §2 为准**。表中没有「生态/第三方」一档：出现第二个用户之前
不做这些，也不作为验收口径。

| 层 | 已有 | 缺口（个人工作流；[platform-roadmap.md](platform-roadmap.md) 已降级为排序参考） |
| --- | --- | --- |
| 命令层 | 用户/内部命令可见性迁移完成；命令元数据（`:safety` / `:undo-group` / `:approval` / `:agent-callable`）与 `call-command` 公共入口随 0.3.1 收口；M-x 与帮助只列用户命令 | 无（0.3.1 已收口）；白名单扩容按需 |
| 自省 | `C-h` 全套 + `help-data`；agent 侧 22 个工具与 help 同源（8 个查询 + `editor-page` + 命令调用/undo/redo + 6 个 `lisp-*` 只读 + compile/eval/load-system/build），API v10 | 写面默认关、逐次审批（P2）；宿主运行时写按需开；命令调用限 14 条白名单 |
| 会话 | 每目录/文件一条 AI 会话；harness 为可选同进程后端 | 权限与审批收口、评测（P2；EV1 判据未满足） |
| 包与扩展 | 清单/版本/依赖/安装、`eikonal.api` 分层、九个包 | LSP；个人包文档与索引 |
| 应用 | typeset、chat、dired、eikon、image、link | 0.2.0 已收口；后续按 §3 缺口 |

## 1. 验证

```sh
make check                              # style + typesetting 测试 + 闭包：结构 + 构建
make audit                              # 另跑全部 headless 审计（数量以输出为准）
make workspace                          # 另跑 harness 全量伞（162 核心 + 6 宿主）
(asdf:test-system "eikonal.editor")     # 等价于 make audit
```

2026-11-10（分组默认）：`--full` 默认按 `dev/audits/groups.sexp` 分组
（document-core 14、typesetting 4、chat-model 6、editor-core 15，共 39 个）；
每组先用 `--no-grouped` 对拍，逐项 checks 一致、0 失败。全量 `--full`
**127/127 CHECK-ALL-OK**，18:49:03→19:03:56（**14m53s**）；同一工作区逐审计
基线 16m26s（17:03:39→17:20:05）。`--no-grouped` 保留。

2026-11-10（预加载 core，否定）：把 `eikonal.editor` 闭包装进 SBCL core
（`_eikonal-fasl/audit.core`，77MB），审计用 `sbcl --core` 启动，想省掉每个审计
约 4s 的 quickload。实测全量跑到 113/127 只快 **8s**（12m45 vs 12m53）；且
`markdown-surface` 等会开 CLIM/SDL 端口的审计在 `SDL2::ADD-USER-DATA` 里
memory fault —— SDL2 的 C 侧状态不能跨 `save-lisp-and-die` 复用（init 过的
mutex/队列指针在重启后失效）。已回退，`--full` 仍按 groups.sexp 分组。
下一步若继续深层，只剩**并行分片**（每片独立 state dir、GUI 串行、fasl 只读）。

2026-11-10（并行审计，`--full` 默认 `--jobs 4`）：组仍串行，其余单审计最多 4 路；
并行前预热审计用到的包，`self-hosting` / perf / `agent-eval` / `platform-self`
等先排干队列再串行。实测 **127/127 CHECK-ALL-OK**，21:01:49→21:09:47
（**7m58s**，热缓存，**0 次重跑**），比分组串行的 14m53s 快 6m55s；
逐项 checks 与串行基线一致。`--jobs 1` / `EIKONAL_AUDIT_JOBS=1` 关掉并行。

2026-11-02 目标 A（document 契约）：新增 [document-contract.md](document-contract.md)
与 `check-document-write-paths` / `check-annotation-authority` / `check-layout-authority`；
P0–P4 收口，Cluffer undo 引擎与 `code/base/undo.lisp` 已删，`check-undo` 改为
document 事务。`./dev/check-all.sh --full` exit 0（`check-extended-command-fallback`
首次抖动、重跑通过）。
2026-11-04：xref 扩到 11 个同级 checkout（`check-xref` 16 项）、聊天流式正文改成
50ms 核对 / 60ms 限流（`check-chat-surface` 93 项、`check-chat-document` 53 项）；
`./dev/check-all.sh` 与 `--only 'xref*'`、`--only 'platform-write'` 均 `CHECK-ALL-OK`。
2026-11-04（Q1 第一批）：新增六个审计（`check-document-properties` /
`check-edit-fuzz` / `check-soft-wrap` / `check-chat-replay` / `check-perf-budget` /
`check-versions`），风格结构类与文档链接接进门禁；`dev/mutation-check.sh` 20 颗种子
**20/20 变红**（报告 `dev/audits/mutation-report.md`）；`./dev/check-all.sh --full`
（112 个审计）**CHECK-ALL-OK**。
2026-11-05（Q1 收口）：变异种子加到 **30/30 全红**，`--full` **113 个审计
CHECK-ALL-OK**；新增恢复演练、容器脚本与 `tools/check-doc-links.py`，细节见
[Q1](archive/2026-11-Q1-engineering-health.md)。
2026-11-05（Q1 之后）：位置语义收口（`LINE-BREAK` 行尾、行/列换算走 adapter、末尾
`DOCUMENT-END-POSITION`）与自动保存（[autosave.md](autosave.md)）；
`check-document-surface` 106 项、`check-main-surface` 93 项、`check-chat-input` 45 项；
`./dev/check-all.sh` **CHECK-ALL-OK**。
2026-11-06（UD1/WB1 收口）：13 个相关审计全绿（`=== CHECK-ALL-OK ===`，命令见
`dev/.gate.log` 的 gate start 行）：`word-motion` 101、`document-unification` 37、
`block-edit-fuzz` 109、`tree-editing` 29、`document-paths` 44、`markdown-surface` 22、
`document-write-paths` 20。全量 `--full` 仍以 `dev/.gate.log` 为准。
2026-11-06（W1，Cut 3a 第一片）：`--changed` 选择器落地；只改文档 10s / 0 审计，
`code/document/` 4 条 26s；回落 `--full` 的 124 个审计 10m09s 跑完，唯一失败是
`visual-baseline` 的 12 张 heading/emphasis（当时待重建；同日已重建，见下条）。
2026-11-06（视觉基线重建）：`VISUAL_UPDATE=1` 重建 30 张里的 12 张 heading/emphasis。
逐像素对比旧/新：差异只落在行内代码 chip 的矩形内（灰底仍在，只是内缩/圆角；墨色
像素数不变），其余 18 张逐字节相同。`check-visual-baseline` 31 项全过；同一轮的
`--full` 124 个审计 **CHECK-ALL-OK**（9m38s）。
2026-11-06（W2，Cut 1d 出口）：树文档 IME/搜索补测与修复；`check-document-surface`
108 → **125 项**；`main-surface` 93、`word-motion` 101、`tree-editing` 29、
`block-edit-fuzz` 109、`markdown-surface` 22、`document-paths` 44 全绿；全量 `--full` 124 个审计 **CHECK-ALL-OK**（12m32s）。
2026-11-06（W3 slice 1，Cut 2）：命令边界产出 `COMMAND-OUTCOME`；`EXECUTE-COMMAND`
与键盘共用同一条 `execute-frame-command`；`platform-call-command` 失败抛
`COMMAND-FAILED`（条件带 outcome）；esclados 的 `:around` 透传命令返回值。
`check-command-outcome` 13 项；`--full` 125 个审计 **CHECK-ALL-OK**（13m33s）。
2026-11-06（W3 slice 2a）：恢复选择器（迷你缓冲列 `:recoveries`、选中即
`invoke-restart`）与 `:recovery` 重调；只读 `:allow-once` 与保存冲突
`:overwrite`/`:save-as`/`:cancel` 两条 restart 落地；`check-restarts` 10 项；
`--full` 126 个审计 **CHECK-ALL-OK**（见 `dev/.gate.log`）。
2026-11-06（W3 slice 2b，Cut 2 收口）：5 条 restart 齐了——坏页面 `:open-source`
（纯文本只读打开源码）、包加载 `:skip`（标失败、启动继续）、损坏快照 `:discard`；
`check-restarts` 17 项；`--full` 126 个审计 **CHECK-ALL-OK**（13m37s）。
2026-11-07（Cut 3b 分组 runner）：`./dev/check-all.sh --grouped --only
'document-*,annotation-*,layout-*,tree-*,block-edit-fuzz'` 选中 22 个审计，16 个
document 审计走一个镜像（`dev/audits/groups.sexp` 的 `document-core`），其余单跑；
**CHECK-ALL-OK**，1m32s，`dev/gate-report.sexp` 里逐审计有 `checks/failures`。
`--full` 的默认行为不变（分组是 opt-in）。
2026-11-07（Cut 5 指标收口）：`./dev/check-all.sh --full` **127/127 CHECK-ALL-OK**
（22:18，含上一条修掉的两个跨仓漂移审计与 chat 并发压测）；harness
`./run-tests.sh` **167/167**。发布（版本号/tag/CHANGELOG）另行决定。
2026-11-07（个人工作室口径）：定位文档与 `eikonal.api` 共享面收缩（`stable`
200 → 92，`internal` 316，导出 493）；`check-api-surface` 31 项全过；
`./dev/check-all.sh --full` **127/127 CHECK-ALL-OK**（23:38，14m02s）。
九个包与运行时 API 13 未改。
2026-11-07（文档对齐）：定位、API 分层与包边界口径统一；`make check`
**CHECK-ALL-OK**（07:59）。
2026-11-08（markdown 边界收口）：`eikonal.markdown` 改用 `eikonal.api:`，补
`mode-word-boundary-kind` / `open-document-session` 到 `:internal`；导出 495 /
internal 318；`check-package-api-boundary` **97/97** 通过；`make packages`
**EXIT 0**（08:17）；`make check` **CHECK-ALL-OK**（08:18）。
2026-11-07（P2 三项）：**上游**冻结为 `dsh-0.2.2-alpha.2-351`，Lisp 树是唯一真源
（harness `docs/upstream-strategy.md`）；**包 API** 实测 168 包 6,025 个导出、生产
跨包内部引用 1 处（属性键）、测试 126 处进棘轮，不做 `-internal` 拆分
（`docs/package-api.md` + `check-package-internals.py` 已进阶段守卫）；
**并发**契约成文（`docs/concurrency-contract.md`），chat 侧 8×50 压测与落盘脏标记
加锁落地。
2026-11-07（Cut 5 指标）：harness `./run-tests.sh` **167/167**（`TESTS-SUMMARY
selected=167 passed=167 failed=0`）。第一次跑选了 167 个但含第三方 `serapeum/tests`：
`.scratch-home/.quicklisp` 是整棵 quicklisp 树的 symlink，`**/*.asd` 扫描把发行版
也扫了进来。改成 stub `setup.lisp` + 枚举跳过点目录后，选中的正好是本仓 167 个
`/tests` system。
2026-11-07（Cut 4 收口 + 全量回归）：`--full` 127 个审计里 125 个绿；两个红是
跨仓漂移——harness 的 `view` 已返回 `tool-view` 结构，`action-space` / `agent-eval`
还在 `(getf … :visible)`。改用 `tool-view-visible` 后
`--only 'action-space,agent-eval'` **CHECK-ALL-OK**（action-space 195 项、agent-eval
20 个任务全过）。同一轮的 `--only 'chat-*'` 28 个审计也全绿。
2026-11-07（跨仓收口）：harness 的 RETIRE 清零（168 生产系统 = 162 核心 + 6 宿主）；
`dev/check-workspace` 移除已删除的 subagent 测试系统后 8 项全过；本仓代码未改，
只同步了审计名单与文档计数。
更早的验证记录（2026-11-01 及以前）见
[history/2026-11-history-logs.tar.gz](history/2026-11-history-logs.tar.gz)；这里只保留最近一次。

`--workspace` 是跨仓集成检查，加载的是整个 `eikonal.harness`，不属于编辑器的依赖闭包；
它失败时应先看 harness，而不是先怀疑编辑器。两个 scope 分开正是为了避免互相遮挡。

## 2. 能力矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| major / minor / global minor 模式 | ✅ | 命令表 / 变量 / 钩子 / 自动选模式 |
| 命令层 | ✅ | 用户命令 / 内部命令可见性已接入；find-file、undo/redo、C-h 一族、包/主题、isearch/query-replace、文件/窗口开关、kill-ring/document 入口、聊天用户动作、save-buffer/M-x/注释/补全入口已迁移，核心 legacy 已清零，DEFINE-COMMAND 默认 internal；Markdown/image/rich-text/math 包均已迁移 |
| 撤销 / 重做 | ✅ | 按命令分组，装饰进历史 |
| 词边界（WB1 MVP + Stage 3） | ✅ | `next-word-boundary`：中文按字、中文标点是边界，英文/代码不回归，组合字符/emoji 不拆簇；C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 共用同一边界。Stage 3：`:code`（整标识符）、`:path`（按段）、`:cell`（散文）provider，Markdown 围栏内自动切 `:code`（`mode-word-boundary-kind`）；`check-word-motion` 94 项。**Stage 4 核心机制已做**：`mode-word-boundary-provider`
  （mode 注册分词器；失败/NIL/越界回落默认；代码/路径 kind 不经分词器）；分词器本身
  留在独立包。**可选 `:subword` 已做**：`mode-word-boundary-subword-p`（默认 NIL），
  `:CODE` 里按 camelCase 拆（`fooBar`、`HTTPServer` 缩写边界），命令与 C-左/右 共用；
  `check-word-motion` 101 项 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区；`C-c C-y` 查看来源；系统剪贴板仍只走纯文本（`C-M-y` 可从系统剪贴板粘回） |
| 文件读写 / `.eikon` | ✅ | 纯文本 + 可运行页面；后缀 → 格式由注册表分派，核心不硬编码 |
| 自动保存 / 崩溃恢复 | ✅ | 30 秒快照到 `~/.cache/eikonal/autosave/`（`EIKONAL_AUTOSAVE_DIR` 可换，`EIKONAL_AUTOSAVE=0` 关）；只拍 `:text` 文件缓冲区；`M-x recover-autosave`；见 [autosave.md](autosave.md) |
| 字面量增量搜索 | ✅ | `C-s` / `C-r`，缓冲区与聊天历史 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`） |
| 补全 | ✅ | provider / 浮层 / 异步源；LSP 客户端未接 |
| 帮助 `C-h` | ✅ | 帮助缓冲区、链接、apropos、lossage；M-. 跳定义、M-? 列引用（xref v1，`check-xref`）；Info 阅读器未做 |
| 多窗口 / 分区 | ✅ | 分/合窗格、窗口位置 |
| 键盘宏 | ✅ | `C-x (` / `C-x )` / `C-x C-k`；命令复用 esclados |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘、minimal/standard 两档、动作空间四档（`EIKONAL_CHAT_MODE`，默认 `editor-act`，部署级）；折叠直接用 `eikonal.fold`，跑着时的鲸鱼直接用 `eikonal.image` 播 `running-whale.png`（无 image 包时退回向量帧）；外观走可加载的 `eikonal-chat-dsh` 主题（不加载则纯文本） |
| 折叠机制 | ✅ | 核心系统 `eikonal.fold`（`code/fold/`）：`fold-state` 展开状态 + `fold-group-adjacent` 相邻分组；聊天策略/界面适配分层；`check-fold` 31 项 |
| 聊天节点坐标 | ✅ | document 模式折叠/选择/光标统一 `(消息下标 . 偏移)`；折叠行偏移 -1 |
| 图片缓存/格式 | 🟡 | P0–P5 完成：懒加载 bitmaps、显式 `:format`、文件头 sniff、失败原因、文件/像素上限、缓存字节预算、16 位/浮点归一化、`width`/`max-width` 与 `insert-image`、`image-open` 只读查看器、alt 可撤销；SVG 后端（固有尺寸 + `rsvg-convert`）、聊天图片按会话锚点解析（`eikonal.image` `333fd8f`、`eikonal.clim` `b1b99a1`）、页宽自适应与异步解码（I5，0.2.0）；**APNG 文档内播放**（0.3.0）：chunk 解析、帧重建/合成、播放时钟、surface/document window 区域重绘、暂停/重播、缓存与预算、降级；缩略图重采样、GIF/WebP 动画、系统剪贴板贴图/拖放未做（见 [image.md](image.md)） |
| PDF 引用对象 | ✅ | `pdf-image`（path/page/dpi，懒渲染/缺后端占位，`.eikon` 只写引用） |
| 对象类型（开放） | ✅ | core 内置纯文本 / 富文本 / 缺包占位；图片 / 公式 / 链接 kind 由对应包注册（缺包时落 `:FOREIGN` 占位）；显示、指认、复制粘贴都通 |
| 内容样式收口 | ✅ | `content-face-*` 统一 help/chat/包列表/补全/状态行；没有第二套内容 `:face`/`:ink`/`:text-style` 表；由 help/chat/包列表/补全/主题审计覆盖 |
| 公式直接编辑 | 🟡 | 点入子式后直接敲字符/退格；`a+b`、`x^2`、`a/b`、`(a+b)` 成结构，普通名字成文本；结构命令与真实盒光标可用 |
| 公式撤销 | ✅ | `document-undo`/`redo` 优先（连续键入合并）；公式自己的栈只作事务外的回落 |
| 公式编辑事务 | 🟡 | 公式修改作为 `document-object-edit` 进命令的 document 事务；节点本身仍是原子 item |
| 统一 document 模型 | ✅ | 顶层与块级都已收口（[UD1](archive/2026-11-UD1-unified-document.md) Stage 0–5，2026-11-05）：`document-position` = 路径 + 偏移，块/单元格可寻址；`.md` 默认树文档 + raw span 最小重写（未编辑区域逐字节保留）；聊天代码/表格是 block 节点，不再按属性反推；块/单元格可编辑、可撤销。残余：真实窗口的视觉基线（`visual-baseline` 的 12 张已随 chip 改动重建，2026-11-06） |
| document 节点布局 | ✅ | `eikonal.typesetting` + `document-surface-pane`：盒/行/块、光标、选区、滚动、布局缓存、对象命中；样式按 annotation span 生效；txt/md/eik 默认主编辑区走 surface，line view 可一键回退 |
| mode document 能力 / session | ✅ | Phase A–F 已接入：能力/操作白名单、`session-edit`、`document-surface-pane`、`text-mode`、`eikon-mode`/tree backend、Markdown 树 session 命令、主编辑区 surface；line view 保留 fallback |
| `eikon-mode` / `.eikon` | ✅ | `eikonal.eikon` 包提供 `.eikon` v3 页面（v1/v2 照读）与 `eikon-mode`；与 `.md` 目标同一套 document 模型（各自一棵树；页面是 codec），公式/图片/链接/嵌入文档对象往返，块 v2/v3、只读 header、主窗格 tree surface、line view 回退、`.eik` 只读 legacy |
| 嵌入文档引用 | ✅ | 按 path/title 保存，只读预览，`C-c C-o` 打开；`M-x eikon-import-document` 铺平 |
| `text-mode` / `.txt` | ✅ | `.txt` / `.text` / 无后缀回落到 text-mode；能力只有 text.edit/selection/copy，codec 是纯文本；对象/块拒绝且不改正文；含对象的缓冲区进入时只读并显式诊断、存盘拒绝 |
| 包运行时 Phase 1 | ✅ | 发现 / 清单 / API 版本 / 生命周期 / UI |
| face / 主题 | ✅ | `eikonal.theme` + API v3；face 可继承/覆盖，主题可叠加，不动包代码；core 只留通用 UI face，`formula` / `markdown-*` 由对应插件 `defface` |
| 包系统 | ✅ | `eikonal.package`：目录归档（内置只含 `code/themes/`）、版本约束、依赖事务（冲突回溯）、安装/升级/删除、selected、主题包、启动自动加载、可标记包菜单；安装复制跳过 `.git`/`_eikonal-fasl`/`dist` |
| 包依赖锁文件 | ✅ | `<package-directory>/package-lock.sexp`：`:format` / 生成时间 / 按包名排序的 name/version/systems/requires；安装/升级/删除后原子刷新；启动检查缺锁只提示，版本/依赖/系统漂移、缺包、禁用包写显式 WARNING；`M-x package-write-lock` / `package-verify-lock`；第一版只做快照，不参与求解 |
| 默认包加载 | ✅ | `run.sh` 默认 `EIKONAL_PACKAGES=1` / `AUTO_LOAD=all` / `PACKAGE_PATH=EIKONAL_DIRECTORY`；发现带清单的 `eikonal.*` 运行时包，递归依赖；`EIKONAL_PACKAGES=0` / `AUTO_LOAD=none` 或 `selected` 退出 |
| 包加载/卸载 | ✅ | 加载先递归 `:requires`（eikon → link/math/image、latex → ebib）；卸载有已加载依赖者时拒绝，需 `:force`；推荐包集 + `M-x install-recommended-packages` |
| 包运行时 API 边界 | ✅ | 九个可安装包（markdown / math / image / link / smex / eikon / pdf / ebib / latex）都以 `eikonal.api` 为入口，另按需依赖 CLIM / rich-text / 彼此的公开系统；rich-text 已入核，直接依赖 editor.base / clim |
| 包运行时 Phase 2 | ✅ | 钩子归属、禁用状态持久化、命令/键绑定清理（按清单命令） |
| Markdown 包 | ✅ | 树文档 + 源保真 codec（UD1）：块节点带 raw span，未编辑区域逐字节保留、编辑只重写被碰块；声明 v4 document 能力与 `:markdown` / `:markdown-tree` codec；块/表格按 block box 排版 |
| Markdown 表格边界 | ✅ | 转义竖线、空单元格、首尾竖线、对齐、序列化转义、结构编辑区间；`check-markdown-table-edges` 48 项 |
| Markdown 结构编辑 | ✅ | 树 session 直接改节点：任务框 `C-c C-t`、插入块 `C-c C-h/e/q/l`、复制代码块 `C-c C-b`、表格命令见下一行；旧 span 结构命令（bold/italic/标题/列表/引用/围栏/链接）已于 Stage 5 删除 |
| Markdown 表格结构 | ✅ | 插/删行（`C-c C-i` / `C-c C-k`）、插/删列（`C-c C-j` / `C-c C-m`）、对齐循环（`C-c C-a`）、Tab / Shift-Tab 换格；表头/分隔行/最后一列保护；一次命令一个事务、一次撤销；`check-markdown-rewrite` / `check-markdown-surface` 覆盖 |
| 主编辑区切 surface（F） | ✅ | 有文件或普通命名的 txt/md 经 `show-buffer`/打开文件默认把主窗格换成 document-surface-pane（txt 走 buffer backend、`.md` 走 tree backend），`.eikon` 打开也在主窗格用 tree session（legacy `.eik` 同）；`C-x C-v` 切换、`Esc`/`C-c C-r` 回 line view（回退后 auto 关闭）。光标/选区/滚动迁移、编辑/保存/回 point、M-w/C-y kill ring、C-s/C-r surface 搜索已通；`.eikon` 回 line view 显示只读源码缓冲区，再切回复用同一棵 tree document；IME 的 preedit/候选框定位、非 ASCII/IME 提交字符走 session、txt/md/eikon surface 分窗（每窗独立 session/view state 与撤销归属）、回车/C-k/C-w/C-y/C-x u、C-M-0 关分窗、C-M-1 提升额外 surface、滚动回 line view 等 surface 编辑/窗口状态已接 |
| 面板统一（G） | ✅ | 主题列表、帮助、包列表默认入口是 read-only document session；聊天 document 视图是可刷新只读 session；主聊天面板的 surface **从第一帧就是**（T8c-3③ 旧自绘窗格连同 2 个实现文件、旧类、frame 槽一起删了，约 2704 行；`check-chat-surface` 现覆盖 93 项） |
| 其他语言包 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ✅ | 用户确认真实桌面 fcitx 可用；`check-ime` 覆盖 committed text/组合态管线 |
| Info 阅读器 | ✅ | 最小阅读器（A2）：`C-h i`、菜单/索引跟随、`n`/`p`/`g`/`l`/`i`、`q`；不是完整 Info |
| 长会话重画 | ✅ | 首帧线性（800 条约 14ms，CLIM 度量，`check-layout-perf`）；二次重画 10–55ms，追加 25–70ms；行度量已缓存 |

## 3. 已知缺口

### 3.1 document / 编辑区

- **单一存储（DS1，已完成 2026-11-10）**：目标 D 已由 G0 决策立项
  （[document-contract.md](document-contract.md) §6.1）：去掉 cluffer，document
  节点树做唯一存储；P0–P4 全部落地，cluffer / standard-buffer / document-adapter /
  document-edits / stealth-mixin 均已删，门禁 127/127。下面是收口过程记录。
  P0 已完成：cluffer 基线、调用点盘点、决策修订（见
  [DS1](tasks/DS1-single-storage.md) §5/§6.1）。P1 已完成：`text-document`
  backend（行级存储 + 行索引 + interior 文本编辑）与 413 项 conformance 全绿，
  G1 通过；100k 行基准（打开 24ms、插入 10.6ms、RSS 500MB、启动 2.9s）优于
  cluffer 基线。P2 第一片（2026-11-09）：后端中立访问器
  （`cursor-line-number` / `cursor-column` / `buffer-line-count` /
  `buffer-line-string` / `buffer-error-p` / `cursor-buffer` /
  `buffer-line-width` / `buffer-line-items` / `cursor-before-p` 等）落地，
  base completion 系列、全部 GUI 文件与 rich-text 改走访问器；文件元数据也收进
  `buffer-filepath` 等。应用层直接 `cluffer:` / `buf:` = 0，整体 239 → 100
  （只剩 text-editing 引擎 34 与 base 后端 66）；下一步是 P2 主体 document cursor
  （`edit:point` 仍是 cluffer cursor）。P2 第四片：document cursor 垂直切片落地
  （`document-cursor` + `document-cursor-edit`，131 项与 cluffer 对拍含 1000 次
  随机编辑）；P2 出口判据达成（应用层 cluffer/buf = 0，completion/isearch/
  kill-ring/word-motion/file-io/platform-* 全绿）。text-editing 引擎仍有 493 处
  `c:` 昵称与 word/单位/`perform` 的 document 方法，和 standard-buffer 切换一起
  在 P3 处理。

- **P3 第一片（DS1，2026-11-09）**：`text-buffer`（正文存 text-document 的 buffer）
  落地，`buffer-text`/`write-buffer-to-stream` 改成 document 可实现的 generic；
  session-edit/undo/redo、只读、改动标记、document 形式、100k 行写回都通过 44 项
  审计；text-buffer 还带懒建 site（`edit:point`/mark/insert-items/move-cursor-to-line
  可用）。消费者里「buffer backend」的 `standard-buffer` 判断改成 `base:buffer`
  （with-current-cursor / platform / document-surface / main-surface / editor-tools /
  caret），并新增 `document-position-line-column` generic。文件 I/O 也已跑通：
  `fill-buffer-from-stream` 有 document-cursor 方法，`read-path-into-buffer` /
  `write-buffer-to-path` 在 text-buffer 上做完整往返（check-file-io 新增一段）。
  decorations/annotations 也统一了（decorations 当 truth、document-annotations
  投影；编辑后同一组 line/column 映射）。**所有 `:TEXT` 文件**（含未知后缀/无模式）、
  scratch、初始窗格、autosave 恢复、聊天输入/help/transcript、包菜单都已切到
  text-buffer；Markdown/.eik 由 tree document 路径打开。text.editing 的 item 移动/
  注释原语已对 document cursor 实现，打开文件/恢复快照/帮助渲染会挂起命令的跨文档事务。
  P3 基准：100k 行 text-buffer 打开 27ms、排版 1,417ms、启动 3,288ms（cluffer
  7,171ms）、全 GC RSS 500MB，均在 §5 门槛内。GUI isearch 是 buffer-text
  扫描（54ms，三个后端相同），旧 `EDIT.SEARCH` 引擎已在 P4 删除。
  P4 已完成：默认空缓冲区走 text-buffer（`make-empty-standard-buffer` 是兼容别名）；
  `standard-buffer` / `document-adapter` / `document-edits` 删除；`cluffer/` 与
  `eikonal.cluffer*` 系统删除；text-editing 的 `c:` 引用归零；`stealth-mixin/`
  删除，文件元数据成为 `base:buffer` 的槽；expression/case 死命令与旧 search
  引擎已删。全部审计（127）迁到 text-buffer 或删除纯对照项；对象节点可进
  text-document（混合行编辑、对象 fragment、.eik 文件缓冲区），legacy
  `:DOCUMENT` 读入 text-buffer。

- **词边界（WB1，已完成 core，2026-11-05）**：`next-word-boundary` 统一 C-左/右、
  C-S-左/右、`M-@`、`M-d`/`M-BS`；默认 Unicode provider（中文按字、中文标点是边界，
  组合字符/emoji 不拆簇），document/buffer 两个适配器。Stage 3 的 `:code` / `:path` /
  `:cell` provider 与 Markdown 围栏切 `:code` 已落地；Stage 4 的 mode provider 与
  `:subword` 已落地，具体语言分词器包按文档口径留在独立包。**剩余**：20k 行单次
  C-右的性能预算未做（见 [WB1](archive/2026-11-WB1-word-boundary.md) §10.4）。

- **统一 document 模型（UD1，已完成，2026-11-05）**：Stage 0–5 全部落地。
  - 位置：`document-position` = 路径 + 偏移（扁平构造只作兼容），layout 盒、caret、
    hit-test、选区、注解、undo 都走路径（`check-document-paths` 44 项）。
  - Markdown：`:MARKDOWN-TREE` 默认，`markdown-document` 只剩渲染投影；块/单元格
    带 raw span，未编辑文档逐字节往返（CRLF/BOM 原样），编辑只重写被碰块
    （`check-document-unification` 37/37）。
  - 渲染：`block-box` / cell box 带路径，`paint-block-frame` 统一代码卡/引用/表格；
    聊天代码与表格是 block 节点，不再摊平后按属性反推。
  - 编辑：`.md` 默认树文档，代码块/表格单元格可直接编辑；任务框、表格结构、Tab 换格、
    复制代码块、插入块、另存都走 session 事务；`check-block-edit-fuzz` 109 项覆盖随机
    编辑、逐字节撤销与重做。
  - 清理：旧摊平表格、聊天属性反推、`EIKONAL_MARKDOWN_TREE` 开关、markdown 旧 span
    结构命令（`structure.lisp`）已删；`base-index` 复核为 typesetting 参数保留。
  - 残余：树文档 IME 与搜索（块内命中）已有单测（W2，2026-11-06：
    `check-document-surface` 108→125 项）。`visual-baseline` 的 12 张 heading/emphasis 已按行内
    chip 改动重建（2026-11-06，见 §1）。细节与判据见
    [UD1](archive/2026-11-UD1-unified-document.md) §10。

- **主编辑区**的 txt/md/eik 默认走 `document-surface-pane`；line view 保留为
  `C-x C-v` / `Esc` / `C-c C-r` 的 fallback。剩余细节是少数全局命令的 surface 版本、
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
- 公式修改在 document surface 上走**节点写路径**（换节点的事务、document undo）；
  在普通缓冲区里公式仍是原子 item，结构编辑走 object-edit 回落。跨行/块级布局按
  文本行（一行一个节点），这是“直接编辑”的下一层。
- 链接打开已统一到 `open-link`：surface/聊天只读点击打开、可编辑用 `C-c C-o`；
  默认复制，`*open-link-function*` 可配外部打开。`link-object` 可插入/编辑（eikon），
  颜色走 `link` face，`M-n`/`M-p` 导航，每窗后退/前进历史（`link-back`/`link-forward`）。
  见
  [link-system.md](link-system.md)。

### 3.2 聊天

- **事件日志投影（Cut 4，2026-11-07 收口）**：会话的消息是 `CHAT-APPEND` 写入的
  `:message` 事件链的投影（`code/chat/event-log.lisp`），序号连续；整链替换（落盘
  恢复、探针清空）时从新链重建。流式分片（`:reasoning-delta` / `:answer-delta` /
  两个 `-end`）也进日志，实时正文改为投影缓存，旧的 `%LIVE-*` 槽与锁已删。
  工具结果 / 审批卡片本来就以 `:message` 事件进同一日志，`document-edit` 归 document
  事务层。`check-chat-log` 24 项，含 8 线程 × 50 条
  并发压测（消息一条不丢、日志序号 1..400 连续）；落盘的脏标记/脏会话表也加了
  自己的锁。
- 长会话首帧（typeset surface）：800 条消息 document+首次排版约 14ms（CLIM 度量，
  见 `check-layout-perf`），绘制只走视口（20k 行整篇 1110ms → 视口 2ms）。
  旧自绘窗格已删除，不再有 fallback 路径。
- 收尾追加、滚动已增量；实时尾巴只重排变化的消息。
- 刷新会保留光标/选区/滚动；篇末 `(count,0)` 映射到最后一条消息；落盘失败会显示到
  迷你缓冲（`*chat-store-error-hook*`），不再只进 `*WARNING*`。
- 流式正文（思考/回答）以带 `:LIVE` 的节点就地增长：那口钟每 50ms 核对一次实时槽，
  重画按 60ms 限流（`+CHAT-LIVE-REFRESH-INTERVAL+`，见 `REFRESH-LIVE-REASONING`）；
  输入框刚被编辑/移过光标后的 0.4 秒内降到 250ms，把 frame 线程让给光标与打字
  （`+CHAT-LIVE-REFRESH-INPUT-BUSY-INTERVAL+` / `+CHAT-LIVE-REFRESH-INPUT-BUSY-WINDOW+`），
  手停下来就恢复 60ms。补拍会先记下刷新时刻，不会再和下一片分片背靠背各排一次整段
  重排。一步落盘后换成正式消息，正文不重复。

### 3.3 包与运行时

- `eikonal.api` 是插件入口，运行时 API **v13**（v2 document/渲染器、v3 face/主题、
  v4 mode document 能力/session、v5 link 移出/缺包占位/包私有状态/M-x 窄面、
  v6 typeset 盒协议、v7 `VIEW` 改名、v8–v9 删旧渲染器与视图导出、
  v10 运行时查询/命令调用/运行时写面、v11 kind 自注册 / `document-object-details` /
  platform provider / inline resolver、v12 窗口/缓冲区原语 / `make-editor-frame` /
  `extended-command-history` / `run-hook-for-buffer`、v13 模式/钩子/surface/typeset
  协议原语）。
  核心不再导出 link、`math-formula-object`、`image-object` 与 `draw-document`；
  **API 分层（LM1-D，2026-11-07 个人工作室口径收缩）**：492 个导出（2026-11-10
  复核）全部归到 `:stable`（92）/ `:experimental`（85）/ `:internal`（315），表在
  [code/api/surface.lisp](../code/api/surface.lisp)，规则见
  [api-stability.md](api-stability.md)。共享面（`:stable`）只覆盖被两个以上包共用、`extending.md` 写到的面，
  以及零引用的定义/自省入口（`define-minor-mode` / `define-global-minor-mode` /
  `user-command-p` / `api-stable-p`）；108 个单包私有符号从 stable 降到 internal（仍导出，
  不承诺）。九个包可以引用 stable 或只被自己引用的 internal；两个包共用一个
  internal 即审计失败，必须升 stable。extending.md 仍只引用 stable。
  2026-11-08 另补 `mode-word-boundary-kind`（markdown 围栏词边界方法）与
  `open-document-session`（markdown 渲染窗口）到 `:internal`，导出从 493 增到 495。
  **导出表已生成（Cut 3c，2026-11-07）**：`code/api/api-manifest.sexp` 是唯一手写来源，
  `packages.lisp` 的 `:export` 由 `tools/api-manifest.py --write` 生成；
  `--check` 进结构门禁，`check-api-surface` 在加载镜像里再对 manifest ↔ 导出 ↔ 分层表。
  九个包的清单与包内 `define-runtime-package` 统一要求 API 13。
  清单 API 版本：markdown/math/image/link/pdf/smex/eikon/latex/ebib 13。
  包侧边界现状见下一条；v13 的单冒号收口（276 处 → 1）仍是历史基线，
  link/eikon/ebib/latex 的 asd 不再依赖 `eikonal.base`。
- **包 API 边界（2026-11-08 复核）**：`check-package-api-boundary` **97/97** 通过；
  九个包的 `eikonal.base::` / `eikonal.editor.base::` 双冒号为 0；单冒号只余 2 处
  放行的 `eikonal.base:document`（同名例外）。
  `eikonal.markdown` 的 surface/session 入口已改用 `eikonal.api:`，
  `mode-word-boundary-kind` / `open-document-session` 归单包私有 `:internal`。
  markdown 等包仍直接使用 `eikonal.document`（document 协议层）；这是公开协议
  依赖，不是 `eikonal.base` / `editor.base` 的内部边界。`make packages` 全绿。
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

- **CLIM 的 input editor 已不依赖 Cluffer**（CL1，2026-11-10）：Edward 与
  `standard-input-editing-stream` 保留，底层换成树内 `eikonal.clim.line-buffer`
  （`toolkits/clim/system/line-buffer.lisp`）；`eikonal.clim.core/streams` 的
  `:depends-on` 不再含 `eikonal.cluffer`，eikonal.clim 里 `eikonal.cluffer` 引用为 0。
  同级 `../cluffer` checkout 已删除。eikonal 的自由文本输入仍走
  `read-minibuffer-line`，dired / rich-text 的 8 处旧 `ACCEPT` 已换成它。见
  [tasks/CL1-remove-cluffer-from-clim.md](tasks/CL1-remove-cluffer-from-clim.md)。
- IME 真键盘按用户确认真实桌面 fcitx 可用；合成事件与组合态管线由 `check-ime`
  覆盖。Xvfb 环境里 SDL2 没接上 fcitx，那只是该测试环境的限制，不再当作阻塞。
- 审计脚本数量以 `ls dev/audits/check-*` 和 `check-all.sh` 的 `run_audit` 为准；
  `--full` 跑 127 个（128 个 `.lisp` + 2 个 `.sh`），3 个跨仓审计由 `make packages`
  调用；已迁包的审计在各自包仓。索引见 `dev/audits/README.md`。
- 审计门禁：每个脚本 300s 超时（`EIKONAL_AUDIT_TIMEOUT` 可调）、状态目录指向临时
  目录、失败判据覆盖 `@@@ 失败` / `@@@ 出错` / `*-FAILED`；退出码失败自动重跑一次
  （`EIKONAL_AUDIT_RETRIES`，断言失败不重跑）；`check-font-metrics` /
  `check-glyph-dump` 已有断言并在 `--full` 里，数量会变，以输出为准。
- **按改动选审计（Cut 3a 第一片，2026-11-06）**：`dev/check-all.sh --changed` 用
  `dev/audits/manifest.sexp` 把 `git diff`（含未跟踪文件）映到 10 条承重审计；
  没有命中的改动打印原因并回落 `--full`。每次门禁把
  `name/exit/duration/checks/failures` 写进 `dev/gate-report.sexp`（本地产物，
  不入库）；`check-audit-contract` 保证 manifest 覆盖每个门禁审计。
- 离屏 GUI 审计的 teardown 竞态：菜单子菜单 / 菜单按钮在 ungraft 后不再重画，
  `repaint-sheet` 要求 PORT 还在，并在检查与绘制之间按 "is not grafted" 放弃本次重画；
  SDL2 的 `*user-events*` 哈希加锁（eikonal.clim `b610e55`、`e539f11`、`59303d9`）。
  `check-document-surface` 连跑 20/20、`check-main-surface` 5/5 通过。若再遇 teardown
  卡死，门禁仍有 300s 超时 + 重跑兜底；失败完整输出写到
  `dev/audits/_failure-<name>.log`。`check-main-surface` 不再在 teardown 里
  `DESTROY-THREAD`（等 frame 线程自己退出），此前约 1/5 的 SDL2 C 侧 double-free
  不再出现。
  只读 home 下窗口位置写入会 warn，建议把 `EIKONAL_STATE_DIR` 指向仓内可写目录；
  断言未放宽。
- 不接 GitHub Actions；门禁只在本地/自建环境跑：`make check` / `make audit` /
  `make workspace`。
- 开发期工具 `dev/reload.sh`（热加载镜像）与 `dev/self-dev/`（人机结对循环）已于
  2026-11-04 删除：作者按「改完重启」走，不再维护常驻镜像与旁路状态。

## 4. 下一步（0.2.0 之后）

0.2.0 已发布（2026-10-31）：旧栈删完（T8/M0），K1 公式节点写路径、A2 Info、I5 图片
对象化 + 异步解码落地；发布说明见 [archive/releases/0.2.0.md](archive/releases/0.2.0.md)。0.2.0 的
计划与任务已归档，打包在
[archive/2026-11-archive-docs.tar.gz](archive/2026-11-archive-docs.tar.gz)。

- **当前缺口**：以本文 §3 为准，不再单独维护缺口队列。UD1（统一 document）与
  WB1（词边界，core）已于 2026-11-05 收口，见 [tasks/README.md](tasks/README.md) §2。
- **P2 判据（2026-11-06 换口径）**：Tier B core 45/45、加难集 12 任务 × 3 = **36/36**
  都饱和，五次换题型仍无区分度，pass@1 不可用（[EV1](archive/2026-11-EV1-eval-harder.md)
  §1.8）。判据已改为四个非通过率指标（回合数 / 墙钟 / 工具错误率 / 人工干预次数），
  并预登记证伪后备，见 [platform-roadmap.md](platform-roadmap.md) §P2；下一步是基线
  测量，不是继续加题。
- **Q1 工程健康度**：工作项全部完成（2026-11-05）：变异 30/30、`--full` 113 个审计全绿、
  两条架构缝各有第一切片、恢复演练与容器脚本落地；容器实测移出总验收，只剩「效果
  判据」要等两个版本回看。见 [Q1](archive/2026-11-Q1-engineering-health.md)。
- **LM1 / CH1 已完成并归档**：地基最后一公里与聊天输入框/焦点地基分别见
  [archive/LM1-foundation-last-mile.md](archive/LM1-foundation-last-mile.md)、
  [archive/CH1-chat-ui-foundation.md](archive/CH1-chat-ui-foundation.md)；聊天检查见
  [archive/chat-ui-audit.md](archive/chat-ui-audit.md)。
- **工作台阶段（原平台路线，2026-11-07 降级）**：P0/P1 已并入 0.2.0；P3 的第三方
  生态 / API 冻结取消，P2/P4 只按个人工作流推进；判据仍在
  [platform-roadmap.md](platform-roadmap.md)，但不再是对外平台目标。
- **不排期**：LSP（A4）、严格乱序 undo（K3）、HTTP 归档/签名（P6）；
  需要时单独立项。严格任意乱序 undo 不混进常规发布。
- **发布基线**：tag `v0.2.0` 处运行时 API 9；HEAD 的运行时自省 E0–E6 已升到 10，
  kind 自注册 / `document-object-details` 升到 11，v12 是窗口/缓冲区原语（EC1，2026-11-02），
  v13 是模式/钩子/surface/typeset 协议原语（单冒号收口，2026-11-02）。
  跨仓 API 断言已改成「运行时 >= 包清单要求」，升版不再把包仓测试弄红。
- **API 面**：`eikonal.api` 导出 492 个符号，已按共享/实验/内部三层归类
  （92 / 85 / 315，见 [api-stability.md](api-stability.md)）；共享面（`:stable`）只覆盖共享/文档
  面，单包私有面不承诺；新增的 2 个是 markdown 的 `mode-word-boundary-kind` 与
  `open-document-session`（都是 `:internal`）。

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

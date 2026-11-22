> 2026-11-21。共 153 个 `check-*.lisp` + 2 个 `check-*.sh`；`--full` 跑其中 151 个核心审计，
> `check-package-workspace`、`check-eikon-cross`、`check-auto-load`、`check-package-api-boundary`
> 由 `make packages` 调用；`check-font-metrics` / `check-glyph-dump` 有断言，也在 `--full` 里。
> `--fast` 跳过 11 个慢/边缘审计（`slow-edge.txt`），保留 140 个核心审计；`--full` 仍跑全部。
> `--quick` 跑 21 个核心审计（`quick-core.txt`）：日常 `make check`，只收最近失败过的
> 和保护当前改动面的，目标 60s 内；慢且从不失败的界面大审计留在 `--full`。
> 数字会随开发变化，权威列表用 `ls check-*`。
> 每个脚本只加载需要的东西、不开窗（少数用离屏 SDL），结论打成 `@@@` 行。
> `*.log` 是本地运行产物，已 gitignore。`check-formula-*` / `check-image-object` /
> `check-markdown*` / `check-math-*` 已迁到各自包仓库，核心副本已删除；
> `check-font-metrics` / `check-glyph-dump` 有断言，也在 `--full` 里。

## 怎么跑

```sh
cd dev/audits
sbcl --non-interactive --load check-document-model.lisp
```

门禁：

```sh
../../dev/check-all.sh --full       # 跑核心审计（除 3 个跨仓审计）
../../dev/check-all.sh --quick      # 日常回归门：结构 + 构建 + quick-core.txt（约 65s）
../../dev/check-all.sh --advisory   # 结构/记账类只警告，排查用
```

按改动选审计（Cut 3a，映射表在 [`manifest.sexp`](manifest.sexp)）：

```sh
../../dev/check-all.sh --changed            # git diff（含未跟踪文件）→ 审计集
../../dev/check-all.sh --changed=v0.4.1     # 与某个 tag/commit 比
```

目前只映射了 25 条承重审计；改动没有命中任何映射时，脚本会打印未映射的文件并
回落 `--full`（宁慢勿漏）。每次门禁（含非 `--full`）都会把每个审计的
`name/exit/duration/checks/failures` 写进 `dev/gate-report.sexp`，失败也写，
原子替换；该文件是 gitignore 的本地产物。成功的 `--full` 另存
`dev/gate-report-full.sexp`，供 `check-doc-facts` 对账，非 full 运行不会覆盖它。

`audit-support.lisp` 提供共用的 `check` 与汇总；`audit-gui.lisp` 提供 GUI 审计共用的
`wait-until`（默认 30s；`push-key` / `make-buffer` / `close-frame` 的变体语义不同，
刻意不合并）；`audit-tools.lisp` 负责命令表按键 dump。
新增审计时：文件头写清「回答什么问题、断言几项」，接进 `check-all.sh`，在下面
表里加一行。承重审计再在 `manifest.sexp` 的 `:audits` 里加路径映射；其余自动算
未映射（`--changed` 会回落 `--full`）。三处对不上会被 `check-audit-contract` 拦下。

## 审计索引（155 个脚本；`--full` 跑 151 个）

| 审计 | 覆盖 |
| --- | --- |
| `check-agent-eval` | Tier A 评测：脚本驱动的运行时任务（无模型、确定性） |
| `check-action-space` | 动作空间四档：可见集 = 契约 §2、隐藏即 UNKNOWN_TOOL、逐 agent 限制、restrict 失败回滚创建、会话事件 last-wins、晚注册 fail-open |
| `check-ai-status-bar` | AI 顶栏的纯数据/标签函数：标签、权限项、右侧计数（不开窗） |
| `check-approval-bridge` | 审批桥：approval/request 的问答形状、允许/拒绝/取消映射、无界面时 fail closed |
| `check-query-errors` | B1：`with-noted-errors` 的返回值/去重语义 + 多线程写去重表不报并发错误 |
| `check-audit-contract` | 每个脚本有失败退出路径（静态契约）；README / groups / manifest 与门禁注册表一致 |
| `check-auto-load` | 启动自动加载 none/selected/all 与禁用状态 |
| `check-body-font` | 正文/字体度量 |
| `check-buffer-switch` | 缓冲区切换/前缀命令表；关闭 modified 缓冲区前的 Save/Discard/Cancel 确认 |
| `check-caret-repaint` | 局部重绘先擦底：光标移动不在屏幕上留残影（离屏光栅数像素） |
| `check-chat` | 聊天会话/消息/后端基础 |
| `check-chat-document` | 消息 → message-node、会话 document、块级布局 |
| `check-chat-empty-reply` | 空回复处理 |
| `check-chat-fold` | 聊天折叠状态、摘要、展开/收起 |
| `check-chat-frame-cleanup` | 聊天 frame 关闭清理 |
| `check-chat-harness` | 编辑器 ↔ harness 接线（脚本化适配器，无网络） |
| `check-chat-heading-font` | 聊天标题字体/字号 |
| `check-chat-history` | 聊天历史落盘/恢复/锚点 |
| `check-chat-icons` | 聊天类别图标几何 |
| `check-chat-input` | 聊天输入框（可编辑 document surface）的编辑命令 |
| `check-chat-inspect` | 聊天消息/工具检查视图 |
| `check-chat-interrupt` | 回合打断 |
| `check-chat-live-reasoning` | 实时思考行 |
| `check-chat-log` | 会话追加事件日志与投影：序号连续、消息链就是投影、未知事件前向兼容、落盘重建 |
| `check-chat-markdown` | Markdown 解析/序列化/round-trip |
| `check-chat-questions` | 聊天问答/选项 |
| `check-chat-reasoning` | 聊天思考/折叠配色 |
| `check-chat-send` | 输入框回车发送（真实命令循环）：清空输入框、用户消息进转录、跨 document 事务不冲突 |
| `check-chat-render-cache` | 聊天渲染缓存失效与复用 |
| `check-chat-resume` | 会话恢复 |
| `check-chat-stall` | 回合卡死判定 |
| `check-chat-status` | 状态行/鲸鱼/高度 |
| `check-chat-goal` | 目标 / 计划 / 待办的 M-x 名字、`C-c a` 键位与顶栏标签 |
| `check-chat-store` | 会话落盘存储 |
| `check-chat-stream` | 流式追加 |
| `check-chat-summary` | 会话摘要 |
| `check-chat-presentation` | 聊天主题化外观：气泡/代码卡/表格/右对齐/代码卡复制命中区；滚动可见性、代码卡分组、CJK 表格、Markdown 样式 |
| `check-chat-composer-bar` | 输入卡片收起/展开与任务条：三档高度（三行 / 一行 / 0 行）、目标/待办/计划三条分支、动作命中区与点击（52 项） |
| `check-chat-composer-tree-page` | tree 页面上的 new-chat：全新 frame + 一次 frame 线程交接，验 EDITOR-PAGE-BUFFER / FRAME-CHAT-ANCHOR / 换会话 / 同一工作区（4 项） |
| `check-chat-list` | 对话清单 `*Chats*`：表头与行、行↔会话、按最后活动排序、当前标记、归档/软删除/恢复、TAB 范围、缓冲区别名锚点 |
| `check-chat-replay` | 真实会话回放：20 段本地 fixture 的 message-node 投影、折叠切项、光标反查（Q1-A5） |
| `check-chat-surface` | 主聊天面板 surface 默认开、唯一视图、跟底 |
| `check-chat-transcript-pane` | 聊天 surface 的视图/光标/选区/折叠（无窗） |
| `check-command-layer` | 用户/内部/legacy 可见性、M-x/C-h 过滤、用户键绑定；集合级不变量（M-x 显示名唯一、只含 :user/:legacy、help 不含内部命令、COM- 前缀登记被拒且不留痕） |
| `check-command-outcome` | 命令结果协议：一条执行路径，成功给值、失败给条件 / 错误码 / restarts |
| `check-completion` | 补全 provider、浮层、异步源、撤销替换 |
| `check-decoration-editing` | 装饰编辑/失效 |
| `check-document-paths` | 路径位置（UD1 Stage 1）：扁平/路径构造一一对应、路径字典序全序、`document-node-at-path`、按层插入/删除映射、1000 组随机编辑的单调性属性 |
| `check-dired` | dired P0：目录列举/排序/链接/行格式/document 节点与条目映射 |
| `check-document-capabilities` | mode 的 document 能力/codec、session-edit 的事务与拒绝边界（Phase A） |
| `check-document-editor` | 可编辑 document 视图的文本编辑原语：插入/退格/Delete/跨节点/undo |
| `check-document-editor-window` | 可编辑 document 窗口 frame/display/光标/命令写回（离屏） |
| `check-document-page` | `.eikon` 页面序列化、富文本/公式/图片往返 |
| `check-document-format-retire` | 包退役时按登记包摘掉 document-format |
| `check-document-model` | 节点/位置/范围/注解/片段、缓冲区投影与写路径 |
| `check-formula-partial-input` | MI1 M1/M2：部分结构（a+/x^/a/）、自动配对、选区 wrap、标识符、M-f/M-s |
| `check-formula-caret-selection` | MI1 M3：Delete 方向、复合格追加因子、选区、Shift 扩选协议、Esc 退出公式 |
| `check-formula-typing-perf` | MI1 M4：500 节点以内击键 p95 < 16ms/键 |
| `check-document-shape` | UD2：同一页面在 buffer/tree 后端的 `DOCUMENT-SHAPE` 对照；块只允许 tree、codec 明确拒绝；codec 往返同形 |
| `check-eikon-roundtrip` | UD2：scratch → `.eikon` → 重开 → 再存字节稳定；空行/行内对象/块/只读 header |
| `check-storage-boundary` | DS1 存储边界：GUI/base 零 cluffer 引用、text-editing 的 `c:` 上限为 0 |
| `check-text-buffer` | DS1 P3：text-document 作存储的 buffer：建/填/写、modified、session 编辑/undo/redo、只读、元数据、对象报错、text.editing point/mark、100k 行 |
| `check-edit-fuzz` | 离屏 surface 随机编辑 fuzz：10k 事件 × 3 seed 无未处理条件、存盘/重载逐字节一致（Q1-A4） |
| `check-annotation-authority` | 目标 A / P2：decoration 是 annotation 的存储而非第二份真相；text-run 不重复存属性；clear 同时清两边 |
| `check-layout-authority` | 目标 A / P3：静态（typesetting 只依赖 document、编辑面/文档窗口走 typeset-document、无旧 layout-document 调用、line view 只读）+ 行为（盒的节点下标指向真实 TEXT-RUN、换节点文本盒顺序跟着换、改文档重建布局、行内对象盒记住下标） |
| `check-extension-neutrality` | core-only 镜像、kind 注册/卸载、details 默认实现、无 math 包时无 formula-path、core 源码无插件 FIND-PACKAGE、kind→能力由插件登记 |
| `check-document-surface` | document surface：session 接线、editable/只读命令表、布局缓存、滚动、mark/选区/复制、对象命中、每窗 undo、按节点上下移动（离屏） |
| `check-document-transaction` | 事务、回滚、document undo/redo；监听者契约（报错不失败、重入被拒并报告） |
| `check-document-properties` | document 事务属性测试：1000 条随机 insert/delete/replace + undo/redo 序列验五条不变量（Q1-A3） |
| `check-tree-annotations` | tree backend 在 run 内编辑时注解跟着走（与 buffer backend 对照） |
| `check-document-window` | 只读 document 窗口、聊天 document 面板（只读 session/builder 刷新）、builder 源、滚动 |
| `check-editor-tools` | 编辑器工具 ↔ dsh 工具桥（未保存缓冲区） |
| `check-eikon-cross` | 九包 + latex/ebib/pdf 的 `.eikon` 交叉检查 |
| `check-extended-command` | M-x 扩展命令 |
| `check-command-argument-types` | Q3-G1：命令参数类型都可解析或 presentation-only；未知类型报错，不再退化成字符串 |
| `check-block-arguments` | Q3-G2a：命令接受块路径参数（3 个命令）；合法/越界/非数字/负数/空串/不是块都有诊断 |
| `check-extended-command-fallback` | 没有 smex 时 M-x 回落：命令名/按键、TAB、RET、C-g、provider 注册/摘除（离屏） |
| `check-file-io` | 文件读写、编码、备份、只读/修改状态 |
| `check-fold` | 核心折叠机制：`fold-state` 状态、全展/全收、`fold-group-adjacent` 相邻分组 |
| `check-font-metrics` | 字体度量打印 + 数值范围（4 项断言；`--full` 里跑） |
| `check-foreign-objects` | 缺包占位：按顶层形式读取、逐字保存、嵌套/值位置、核心不注册具体后缀 |
| `check-glyph-dump` | 字形/度量 dump 非空（1 项断言；`--full` 里跑） |
| `check-help` | 帮助渲染/链接/整窗布局/只读 document session 文档视图 |
| `check-ime` | 输入法 committed text 与组合态管线（合成，不启动真 IME） |
| `check-info` | 最小 Info 阅读器（素材解析/菜单/索引/q） |
| `check-documentation-coverage` | Q3-G4：命令/模式/face 的 documentation 覆盖率；缺一个红（object kind 暂只报数量） |
| `check-init-file` | `~/.eikonal.d/config.lisp` 初始化文件加载/错误隔离 |
| `check-isearch` | `C-s`/`C-r` 真命令循环（离屏） |
| `check-keybindings` | 全局/模式按键、方向键、键盘宏与剪贴板入口 |
| `check-kill-ring` | 全局 fragment 环、来源、跨缓冲区粘贴 |
| `check-word-motion` | 词边界（WB1）：默认 Unicode provider（中文按字、英文/代码不回归、标点/组合字符/emoji 不拆簇）、document 适配器、C-左/右 与 M-d/M-BS/M-@ 同一 range、各 surface 命令表接线 |
| `check-document-unification` | UD1 统一 document（Stage 2 验收）：md 与 `.eikon` 同一套协议、Markdown 无 `blocks`/`source` 第二份内容、表格/围栏/引用/标题是 `:block`、G1 逐字节往返（含 fixture 清单）、路径位置进块。会加载 markdown+eikon 两个同级包 |
| `check-layout-incremental` | 120 行改最后一行只重排该段、滚动不重排、视口 `boxes-in`、layout 对象身份 |
| `check-layout-perf` | typeset 性能门禁：20k 行首次/缓存/改一行、caret/视口查询、5000 注解、聊天、公式 |
| `check-link-open` | open-link 分派、默认复制、钩子只收字符串、坏 scheme、link-object target |
| `check-main-surface` | 主编辑区 ↔ document surface：txt/md 默认换窗格、view state 迁移、surface 编辑/保存、M-w/C-y、C-s/C-r、`.eikon` tree 主窗格、只读源码回退、txt/md/eikon surface 分窗、每窗独立 session、编辑/窗口键、普通命名缓冲区默认 surface、IME 字符、滚动回 line view、C-M-0/C-M-1、回 line view、line view 逃生口（离屏） |
| `check-markdown-images` | Markdown 本地图片默认对象化 |
| `check-image-animation-render` | APNG 在文档绘制路径里按帧播放：源识别、同步解码、`OBJECT-SINK` 矩形、两帧像素（Q1-B6 判据；2026-11-10 收回并接入 `--full`） |
| `check-image-animation-surface` | APNG 在 document window 里播放：异步解码、动画时钟推进、窗口登记与下一拍（离屏 SDL；不开真窗口） |
| `check-modes` | 模式注册/继承/命令表/变量/视图工厂/自动选模式 |
| `check-package-api-boundary` | 九个同级包的 `::` 归零、asd 不依赖内部系统、v12 契约符号在 `eikonal.api`；测试目录也算失败 |
| `check-package-document` | 包列表默认只读 document session：只读/命令表/内容/编辑拒绝（离屏） |
| `check-package-lock` | 锁文件格式/round-trip/排序、原子写、版本/依赖/系统漂移、缺包、禁用包、安装/升级/删除自动刷新、启动只警告 |
| `check-package-runtime` | 运行时包清单/发现/API 版本/生命周期/钩子归属/状态落盘/命令清理/API 契约 |
| `check-perf-budget` | 性能/内存预算：10MB 文本、5000 条消息投影、首次排版、增量排版、1MB 单行、20k 行一次 C-右；超上限红、慢 20% 报警（Q1-A6/C2） |
| `check-package-workspace` | 六包发现/递归依赖/卸载保护 |
| `check-packages` | 版本/约束、目录归档/索引、依赖顺序、安装/加载/卸载/升级/删除、回滚、主题包 |
| `check-platform-command` | 运行时命令调用：声明、拒绝、撤销组 |
| `check-command-contract` | 命令契约：元数据唯一源、fail-closed、M-x/运行时同一路径、撤销组 |
| `check-platform-same-source` | 运行时自省同源：全部命令/模式/缓冲区/selection/node、schema 版本 |
| `check-document-bypass` | document 旁路：跨文档写、直接编辑、软换行边界、公式 K1d |
| `check-api-surface` | eikonal.api 分层：表↔导出一一对应、共享面文档、九包只读 stable 或单包私有 internal、两包不得共用一个 internal |
| `check-platform-edit` | 运行时编辑：revision CAS、快照 ops、单事务/回滚、对象与 tree 边界、只读/上限、光标与存盘（离屏） |
| `check-platform-page` | 产物观察：PDF 页 → PNG |
| `check-platform-query` | 运行时查询面：命令/模式/缓冲区/选区/节点/文档 |
| `check-platform-runtime` | 宿主运行时只读查询 |
| `check-platform-self` | 自举构建：一次性子进程 cold build |
| `check-platform-write` | 宿主运行时受限写（compile/eval/load-system） |
| `check-lisp-mode` | LM1 L0：核心自带 `lisp-mode`、`buffer-package`、`mode-evaluate` / `mode-defun-bounds` |
| `check-eval-protocol` | EP1 A0 结构化 eval：worker/frame/child、条件/restart/结构化 backtrace、输出、image 身份、平台 plist |
| `check-inspector` | RP1 A2：`inspect-object` 的 buffer/decoration/chat message/普通值形状，平台 `:inspect` 分派与 frame 局部标记 |
| `check-debugger` | RP1 A4：`*Debugger*` 事后文本（condition/restarts/backtrace/form）、retry 整个 form、三个命令注册 |
| `check-eval-socket` | RP1 A5：本地 eval socket（:ping/:image-status/:eval/未知 op/无 frame inspect/eval-frame/screenshot/trace）、0600、开关与 stop |
| `check-eval-frame` | DL1 D0/D1/D2：活窗口 `:eval-frame`（含 < 200ms 往返）、`:screenshot` 落 PPM、`:trace` 记坐标/焦点/迁移；无 frame 明确失败。2026-11-21 注册进 `--full` |
| `check-eval-agent` | DL1 后续：`:compile-file` 警告/定义/可选 load、describe/apropos/macroexpand/find-definition/disassemble、session package/history、客户端 `--compile`/`--json`。2026-11-21 注册，进 `--quick` |
| `check-eval-log` | RP1 A5：共享 eval log（ok/失败/batch/关闭不写/socket :eval-log 读回） |
| `check-render-nodes` | `node-metrics` / `render-node` / surface 绘制（`draw-document` 已删） |
| `check-revision-keys` | `document-revision` 使用点分类（Q2-A2）：code/ 里每个使用点都在 `revision-keys.sexp` 登记 `:rev`/`:epoch`/`:test`；`:epoch` 处必须真用 `document-edit-epoch`，`:test` 只在 test/ 下 |
| `check-block-frame` | 块的外框/底色（UD1 Stage 3.2）：代码卡、引用条、表格框/表头底色、嵌套块按 X/Y 偏移绘制（离屏像素） |
| `check-markdown-preview` | Markdown 预览渲染树（UD1 Stage 3.5）：预览给树、块盒/表格行单元、代码卡与表头底色（离屏像素）、树序列化回原文 |
| `check-block-caret` | 块内位置的 surface 换算（UD1 1.5 第三片）：块版面识别、光标像素与 `layout-path-caret` 一致、像素反查回同一路径、扁平文档不误判 |
| `check-tree-editing` | 树文档块内编辑（UD1 4.1）：`session-edit` 在嵌套路径上插入/替换、代码行与表格单元格只改该块、撤销回原文、越界拒绝且 document 不变 |
| `check-markdown-surface` | `.md` 树文档的命令层（UD1 4.4 收口）：surface 可编辑、段落打字只改一行、Enter 拆行、代码块打字与块内 Backspace（命令层按路径算邻居）、撤销后逐字节回原文（6 项） |
| `check-markdown-file` | `.md` 文件格式（UD1 4.4）：载入成树、未编辑逐字节回原文、编辑后保存只改一处、撤销后保存逐字节回原文、`.markdown` 同格式（7 项） |
| `check-block-edit-fuzz` | 树文档编辑随机回归（UD1 4.5）：随机行内插入/删除/替换/拆行后，序列化重解析纯文本一致、撤销逐字节回原文、重做回到编辑后字节（91 项） |
| `check-markdown-rendered` | Markdown 只读渲染视图（UD1 4.4）：树 session 只读、块框绘制、表格单元格 path 光标与像素反查、编辑被拒绝、命令已登记 |
| `check-restarts` | 失败点的 restart 与恢复协议：`:recoveries`、`:recovery` 重调、只读 `:allow-once`、保存冲突三选一 |
| `check-runtime-registry` | 运行时注册表 |
| `check-runtime-recovery.sh` | 破坏性演练：毒化一次性 image → 新进程恢复（E4a） |
| `check-self-hosting` | E6 闭环：改动 → cold build → 装载 → 回归 → 还原 |
| `check-session-undo` | session 撤销归属、一条命令多个编辑、连续打字合并、跨 session 保护 |
| `check-text-mode` | `.txt`/`.text`/无后缀回落、纯文本能力与 codec、对象/块拒绝、打开-编辑-保存 round-trip、只读 |
| `check-theme` | face 注册表、主题叠加/停用、继承、变量、用户覆盖、窗格底色、聊天卡/浮层/顶栏、只读 document session 主题列表 |
| `check-transcript-buffer` | 聊天 transcript 缓冲区 |
| `check-typeset-surface` | surface 的 typeset 分支：开关、链接/文本命中、可编辑路径、滚动缓存、caret 与旧几何差、document-window |
| `check-typesetting-blocks` | quote/code/list/list-item/rule 的 block-box 几何（横向缩进、marker、代码抬头）与 table kind/columns |
| `check-typesetting-pages` | 分页/页边界/空页/超高块不拆；block-box kind |
| `check-typesetting-parity` | typeset 冻结 fixture：显式换行/窄宽度折行 + 行内对象盒几何、CJK↔拉丁间距、断行宽度边界 79/80/81 |
| `check-soft-wrap` | 软换行在排版层：一行一个节点、断行机会（空格/CJK + 避头/避尾禁则）、`:none` 与 `*soft-wrap-p*` 回退、光标跨断点（Q1-C1） |
| `check-visual-baseline` | 像素基线：5 场景 × 3 主题 × 2 字号 的 golden PNG，逐像素比（容差 0.1%）；`VISUAL_UPDATE=1` 重建（Q1-A7） |
| `check-versions` | 工具链版本快照 vs 当前环境：只报告差异，缺基线才失败（Q1-B4） |
| `check-undo` | 撤销/重做：document 事务分组、连续打字合并、装饰快照、redo 作废、按键 |
| `check-window-position` | 窗口位置写进 config.lisp：读回 X/Y、只改那一行（用户内容保留）、原子替换无 .tmp、坏行读 NIL、无变化不写、老文件迁移后删除 |
| `check-window-switch` | 聊天面板/编辑区切换：焦点、命令表、光标、几何、整窗帮助（离屏真按键） |
| `check-xref` | M-. 定义位置与 M-? 引用：行号落在真正的顶层形式（按行内容断言）、引用页可跳转 |

## 按主题找

脚本名前缀就是主题：`document-*`、`typeset-*`、`chat-*`、`platform-*`、`package-*`、
`theme`、`ime` 等。已迁到包仓的审计（formula/image/markdown/math）在各仓
`make test`，核心不再保留副本。

## 约定

- **不开窗**是默认；像素/命令循环类才用 `SDL_VIDEODRIVER=offscreen`。
- 结论只认 `@@@` 行；门禁同时看退出码与 `@@@`（见 `dev/check-all.sh` 的 `run_audit`）。
- 改 `eikonal.api` 导出时先跑 `check-package-runtime`；改模式层先跑 `check-modes`。
- 零断言脚本（`check-font-metrics` / `check-glyph-dump`）只用于人工诊断，不保护门禁。

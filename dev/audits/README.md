# dev/audits — 审计索引

> 2026-10-30。83 个 `check-*.lisp`，其中 80 个进 `--full`
> （`check-package-workspace`、`check-eikon-cross`、`check-auto-load` 由
> `make packages` 调用）。每个脚本只加载需要
> 的东西、不开窗（少数用离屏 SDL），结论打成 `@@@` 行。`*.log` 是本地运行产物，
> 已 gitignore。`check-formula-*` / `check-image-object` / `check-markdown*` /
> `check-math-*` 已迁到各自包仓库，核心副本已删除。

## 怎么跑

```sh
cd dev/audits
sbcl --non-interactive --load check-document-model.lisp
```

门禁：

```sh
../../dev/check-all.sh --full       # 全部 80 个进表里的 gate
```

`audit-support.lisp` 提供共用的 `check` 与汇总；`audit-tools.lisp` 负责命令表按键 dump。
新增审计时：文件头写清「回答什么问题、断言几项」，在下面表里加一行，必要时接进
`check-all.sh --full`。

## 审计索引（83 个脚本；80 个进 `--full`）

| 审计 | 覆盖 |
| --- | --- |
| `check-document-model` | 节点/位置/范围/注解/片段、缓冲区投影与写路径 |
| `check-document-projection` | 按行缓存的 Cluffer 文档视图：节点身份、索引、坐标往返、注解缓存、message-node 缓存 |
| `check-typesetting-parity` | 新 typeset 内核与旧 `layout-document` 的文本对照：显式换行、节点覆盖、窄宽度折行 |
| `check-typeset-surface` | surface 的 typeset 分支：开关、链接/文本命中、可编辑路径、滚动缓存、caret 与旧几何差、document-window |
| `check-typesetting-pages` | 分页/页边界/空页/超高块不拆；block-box kind |
| `check-typesetting-blocks` | quote/code/list 的 block-box 缩进/间距/背景，table kind/columns |
| `check-layout-incremental` | 120 行改最后一行只重排该段、滚动不重排、视口 `boxes-in`、layout 对象身份 |
| `check-layout-perf` | typeset 性能门禁：20k 行首次/缓存/改一行、caret 与视口查询、5000 注解、120 条聊天消息 |
| `check-dired` | dired P0：目录列举/排序/链接/行格式/document 节点与条目映射 |
| `check-document-capabilities` | mode 的 document 能力/codec、session-edit 的事务与拒绝边界（Phase A） |
| `check-document-eik` | `.eik` 序列化、富文本/公式/图片往返 |
| `check-foreign-objects` | 缺包占位：按顶层形式读取、逐字保存、嵌套/值位置、核心不注册具体后缀 |
| `check-rich-text-closure` | help/chat/包列表/补全的内容样式只经 rich-text face；无第二套 `:face`/`:ink`/`:text-style` 表 |
| `check-link-open` | open-link 分派、默认复制、钩子只收字符串、坏 scheme、link-object target |
| `check-render-nodes` | `node-metrics` / `render-node` / `draw-document` |
| `check-document-window` | 只读 document 窗口、聊天 document 面板（只读 session/builder 刷新）、builder 源、滚动 |
| `check-document-editor` | 可编辑 document 视图的文本编辑原语：插入/退格/Delete/跨节点/undo |
| `check-document-editor-window` | 可编辑 document 窗口 frame/display/光标/命令写回（离屏） |
| `check-document-surface` | document surface：session 接线、editable/只读命令表、布局缓存、滚动、mark/选区/复制、对象命中、每窗 undo、按节点上下移动（离屏） |
| `check-main-surface` | 主编辑区 ↔ document surface：txt/md 默认换窗格、view state 迁移、surface 编辑/保存、M-w/C-y、C-s/C-r、`.eikon` tree 主窗格、只读源码回退、txt/md/eikon surface 分窗、每窗独立 session、编辑/窗口键、普通命名缓冲区默认 surface、IME 字符、滚动回 line view、C-M-0/C-M-1、回 line view、line view 逃生口（离屏） |
| `check-document-transaction` | 事务、回滚、document undo/redo |
| `check-chat-document` | 消息 → message-node、会话 document、块级布局 |
| `check-chat-harness` | 编辑器 ↔ harness 接线（脚本化适配器，无网络） |
| `check-editor-tools` | 编辑器工具 ↔ dsh 工具桥（未保存缓冲区） |
| `check-modes` | 模式注册/继承/命令表/变量/视图工厂/自动选模式 |
| `check-text-mode` | `.txt`/`.text`/无后缀回落、纯文本能力与 codec、对象/块拒绝、打开-编辑-保存 round-trip、只读 |
| `check-undo` | 撤销/重做分组、事务、装饰 |
| `check-file-io` | 文件读写、编码、备份、只读/修改状态 |
| `check-completion` | 补全 provider、浮层、异步源、撤销替换 |
| `check-init-file` | `~/.eikonal.d/config.lisp` 初始化文件加载/错误隔离 |
| `check-chat-render-cache` | 聊天渲染缓存失效与复用 |
| `check-chat-fold` | 聊天折叠状态、摘要、展开/收起 |
| `check-chat-history` | 聊天历史落盘/恢复/锚点 |
| `check-chat` | 聊天会话/消息/后端基础 |
| `check-chat-empty-reply` | 空回复处理 |
| `check-chat-interrupt` | 回合打断 |
| `check-chat-live-reasoning` | 实时思考行 |
| `check-chat-questions` | 聊天问答/选项 |
| `check-chat-resume` | 会话恢复 |
| `check-chat-stall` | 回合卡死判定 |
| `check-chat-store` | 会话落盘存储 |
| `check-chat-stream` | 流式追加 |
| `check-chat-summary` | 会话摘要 |
| `check-chat-heading-font` | 聊天标题字体/字号 |
| `check-chat-icons` | 聊天类别图标几何 |
| `check-chat-inspect` | 聊天消息/工具检查视图 |
| `check-chat-status` | 状态行/鲸鱼/高度 |
| `check-analyzer-lines` | 语法分析器行分割/增量行 |
| `check-body-font` | 正文/字体度量 |
| `check-buffer-items` | 缓冲区 item 操作 |
| `check-chat-frame-cleanup` | 聊天 frame 关闭清理 |
| `check-cursor` | 光标类/移动 |
| `check-decoration-editing` | 装饰编辑/失效 |
| `check-extended-command` | M-x 扩展命令 |
| `check-font-metrics` | 字体度量 |
| `check-glyph-dump` | 字形/度量 dump |
| `check-layout-cache` | 布局缓存 |
| `check-rich-text` | 富文本对象 |
| `check-rich-text-framework` | 富文本框架 |
| `check-rich-text-objects` | 富文本对象协议 |
| `check-runtime-registry` | 运行时注册表 |
| `check-soft-wrap` | 软换行 |
| `check-transcript-buffer` | 聊天 transcript 缓冲区 |
| `check-variable-text-layout` | 可变字号布局 |
| `check-buffer-switch` | 缓冲区切换/前缀命令表 |
| `check-chat-reasoning` | 聊天思考/折叠配色 |
| `check-ime` | 输入法 committed text 与组合态管线（合成，不启动真 IME） |
| `check-chat-transcript-pane` | 聊天窗格的视图/光标/选区/折叠（无窗） |
| `check-isearch` | `C-s`/`C-r` 真命令循环（离屏） |
| `check-help` | 帮助渲染/链接/整窗布局/只读 document session 文档视图 | `C-h` 帮助系统（离屏） |
| `check-window-switch` | 聊天面板/编辑区切换：焦点、命令表、光标、几何、整窗帮助（离屏真按键） |
| `check-package-runtime` | 运行时包清单/发现/API 版本/生命周期/钩子归属/状态落盘/命令清理/API 契约 |
| `check-packages` | 版本/约束、目录归档/索引、依赖顺序、安装/加载/卸载/升级/删除、回滚、主题包 |
| `check-package-lock` | 锁文件格式/round-trip/排序、原子写、版本/依赖/系统漂移、缺包、禁用包、安装/升级/删除自动刷新、启动只警告 |
| `check-theme` | face 注册表、主题叠加/停用、继承、变量、用户覆盖、窗格底色、聊天卡/浮层/顶栏、只读 document session 主题列表 |
| `check-package-document` | 包列表默认只读 document session：只读/命令表/内容/编辑拒绝（离屏） |
| `check-keybindings` | 全局/模式按键、方向键、键盘宏与剪贴板入口 |
| `check-command-layer` | 用户/内部/legacy 可见性、M-x/C-h 过滤、用户键绑定 |
| `check-kill-ring` | 全局 fragment 环、来源、跨缓冲区粘贴 |
| `check-chat-markdown` | Markdown 解析/序列化/round-trip |
| `check-extended-command-fallback` | 没有 smex 时 M-x 回落：命令名/按键、TAB、RET、C-g、provider 注册/摘除（离屏） |

## 其余审计（按主题）

| 主题 | 脚本 |
| --- | --- |
| 核心编辑 / 缓冲区 | `check-analyzer-lines`、`check-buffer-items`、`check-buffer-switch`、`check-cursor`、`check-file-io`、`check-init-file`、`check-undo`、`check-modes`、`check-text-mode`、`check-transcript-buffer` |
| 补全 / 命令 / 搜索 | `check-completion`、`check-extended-command`、`check-extended-command-fallback`、`check-isearch`、`check-help` | 帮助渲染/链接/整窗布局/只读 document session 文档视图 |
| 布局 / 字体 / 窗口 | `check-body-font`、`check-font-metrics`、`check-variable-text-layout`、`check-soft-wrap`、`check-layout-cache`、`check-window-switch` |
| 富文本 / 装饰 | `check-rich-text-framework`、`check-rich-text`、`check-rich-text-objects`、`check-decoration-editing` |
| 数学 / 图片 / eikon | 已迁到 `../eikonal.math` / `../eikonal.image` / `../eikonal.eikon` 的 `make test` |
| 聊天（模型/落盘） | `check-chat`、`check-chat-empty-reply`、`check-chat-fold`、`check-chat-frame-cleanup`、`check-chat-heading-font`、`check-chat-history`、`check-chat-icons`、`check-chat-inspect`、`check-chat-interrupt`、`check-chat-live-reasoning`、`check-chat-questions`、`check-chat-reasoning`、`check-chat-render-cache`、`check-chat-resume`、`check-chat-stall`、`check-chat-status`、`check-chat-store`、`check-chat-stream`、`check-chat-summary`、`check-chat-transcript-pane` |
| 包运行时 / 包 / 主题 | `check-runtime-registry`、`check-package-runtime`、`check-packages`、`check-package-lock`、`check-package-document`、`check-theme`、`check-editor-tools` |
| document / 渲染 | `check-document-model`、`check-document-projection`、`check-typesetting-parity`、`check-typeset-surface`、`check-layout-incremental`、`check-document-capabilities`、`check-document-eik`、`check-document-transaction`、`check-render-nodes`、`check-document-window`、`check-document-surface`、`check-main-surface`、`check-chat-document` |

## 约定

- **不开窗**是默认；像素/命令循环类才用 `SDL_VIDEODRIVER=offscreen`。
- 结论只认 `@@@` 行；不要用退出码单独判断（部分脚本在汇总后 `quit`）。
- 改 `eikonal.api` 导出时先跑 `check-package-runtime`；改模式层先跑 `check-modes`。
- 长时间不跑的手动审计，在表里补「最近验证」或在脚本头写日期，避免腐烂。

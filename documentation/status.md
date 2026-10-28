# 当前状态

> 状态：current；最后核对：2026-10-28（0.1.1 收尾：包锁文件 + Markdown 表格结构）。
> 2026-10-28。**本文是状态的唯一事实源**：能力矩阵、已知缺口、验证结果只在这里维护。
> 其他文档只写设计与做法，不复制状态表。
> 代码基线：eikonal `7a342e6`、eikonal.markdown `475916c`、eikonal.clim `320c25f`、
> eikonal.harness `f3d8df1`。

## 0. 一句话

核心编辑器可用；document 模型 Phase 0–5 已落地；聊天、帮助、包运行时、主题、包管理与
数学排版都已接上。roadmap 的 **Phase A–F 已完成**：txt/md/eik 的默认主编辑区走
`document-surface-pane`，line view 保留为一键回退；`.eik` 用 tree session。Phase G
（面板统一）已迁移主题、帮助、包列表和聊天 document 视图，主聊天面板已切到 document surface。

**拆包变更（2026-10-27）**：P0/P1/P2.0/P2.4/P2.5 已落地——rich-text 入核
（`code/rich-text/`，editor 依赖），markdown/math/image 的独立仓库已迁移并有包测试，
link 数据层迁到 `eikonal.link`（核心保留 `eikonal.document:make-link` 兼容入口与
缺包 `:FOREIGN` 占位），smex 迁到 `eikonal.smex`。math/image/markdown 的旧内置副本
已删除；聊天 Markdown 解析已迁入 `eikonal.markdown`。link 行为 P0–P4 已完成。
P2.6 已完成：新增 `eikonal.eikon` 包、`eikon-mode` 与 `.eikon` v3 页面；
核心只留通用 tree document/格式注册表，旧 `.eik` 只读 legacy。rich-text 收口也已完成：
help/chat/包列表/补全/状态行的内容样式统一经 `content-face-*`。
细节见 [package-split-plan.md](package-split-plan.md) 和
[remaining-work.md](remaining-work.md)。

## 1. 验证

```sh
make check                              # style + eikonal 闭包：结构 + 构建
make audit                              # 另跑 74 个 headless 审计（77 个 check 脚本）
make workspace                          # 另跑 harness 全量伞（186 核心 + 22 宿主）
(asdf:test-system "eikonal.editor")     # 等价于 make audit
```

2026-10-28 现跑（0.1.1 收尾）：`make check`（21 项）、`make audit`（74 个审计 / 77 个
check 脚本）、`make workspace`（186 核心 + 22 宿主）、`make packages`（六包测试 +
`check-package-workspace` / `check-eikon-cross` / `check-auto-load`）和
`./dev/build-package-archive.sh`（六包归档安装）全部通过，断言未改。
审计结论以脚本的 `@@@` 行为准，本文不复制逐项数字。离屏 GUI 审计的 SDL2 teardown
已修：事件循环关闭后，`DESTROY-WINDOW` 只记 debug，不再从销毁线程报错或挂起；
后台 `make audit` 已通过。只读 home 下窗口位置写入只会 warn，建议把
`EIKONAL_STATE_DIR` 指向仓内可写目录。

`--workspace` 是跨仓集成检查，加载的是整个 `eikonal.harness`，不属于编辑器的依赖闭包；
它失败时应先看 harness，而不是先怀疑编辑器。两个 scope 分开正是为了避免互相遮挡。

## 2. 能力矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| major / minor / global minor 模式 | ✅ | 命令表 / 变量 / 钩子 / 自动选模式 |
| 命令层 | ✅ | 用户命令 / 内部命令可见性已接入；find-file、undo/redo、C-h 一族、包/主题、isearch/query-replace、文件/窗口开关、kill-ring/document 入口、聊天用户动作、save-buffer/M-x/注释/补全入口已迁移，核心 legacy 已清零，DEFINE-COMMAND 默认 internal；Markdown/image/rich-text/math 包均已迁移 |
| 撤销 / 重做 | ✅ | 按命令分组，装饰进历史 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区；`C-c C-y` 查看来源；系统剪贴板仍只走纯文本（`C-M-y` 可从系统剪贴板粘回） |
| 文件读写 / `.eikon` | ✅ | 纯文本 + 可运行页面；后缀 → 格式由注册表分派，核心不硬编码 |
| 字面量增量搜索 | ✅ | `C-s` / `C-r`，缓冲区与聊天历史 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`） |
| 补全 | ✅ | provider / 浮层 / 异步源；LSP 客户端未接 |
| 帮助 `C-h` | ✅ | 帮助缓冲区、链接、apropos、lossage；Info 阅读器未做 |
| 多窗口 / 分区 | ✅ | 分/合窗格、窗口位置 |
| 键盘宏 | ✅ | `C-x (` / `C-x )` / `C-x C-k`；命令复用 esclados |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘、minimal/standard 两档 |
| 聊天节点坐标 | ✅ | document 模式折叠/选择/光标统一 `(消息下标 . 偏移)`；折叠行偏移 -1 |
| 图片缓存/格式 | ✅ | 位图格式分派与 FIFO 解码缓存（上限 32）；缺图/未知格式回落占位 |
| PDF 引用对象 | ✅ | `pdf-image`（path/page/dpi，懒渲染/缺后端占位，`.eikon` 只写引用） |
| 内置对象（五类） | ✅ | 文本 / 富文本 / 图片 / 公式 / 链接；显示、指认、复制粘贴都通 |
| 内容样式收口 | ✅ | `content-face-*` 统一 help/chat/包列表/补全/状态行；没有第二套内容 `:face`/`:ink`/`:text-style` 表；`check-rich-text-closure` |
| 公式直接编辑 | 🟡 | 点入子式后直接敲字符/退格；`a+b`、`x^2`、`a/b`、`(a+b)` 成结构，普通名字成文本；结构命令与真实盒光标可用 |
| 公式撤销 | ✅ | `document-undo`/`redo` 优先（连续键入合并）；公式自己的栈只作事务外的回落 |
| 公式编辑事务 | 🟡 | 公式修改作为 `document-object-edit` 进命令的 document 事务；节点本身仍是原子 item |
| 统一 document 模型 | ✅ | Phase 0–5；协议、缓冲区后端、kill-ring fragment、注解与 `.eik`、renderer/Document 窗口、事务/撤销、聊天/帮助 document view、API v4 |
| document 节点布局 | ✅ | `layout-document` + `document-surface-pane`：文本框/对象框/块框、光标、选区、滚动、布局缓存、对象命中；txt/md/eik 默认主编辑区走 surface，line view 可一键回退 |
| mode document 能力 / session | ✅ | Phase A–F 已接入：能力/操作白名单、`session-edit`、`document-surface-pane`、`text-mode`、`eikon-mode`/tree backend、Markdown 结构命令、主编辑区 surface；line view 保留 fallback |
| `eikon-mode` / `.eikon` | ✅ | `eikonal.eikon` 包提供 `.eikon` v3 页面（v1/v2 照读）与 `eikon-mode`；tree document 为内容真相，公式/图片/链接/嵌入文档对象往返，块 v2/v3、只读 header、主窗格 tree surface、line view 回退、`.eik` 只读 legacy |
| 嵌入文档引用 | ✅ | 按 path/title 保存，只读预览，`C-c C-o` 打开；`M-x eikon-import-document` 铺平 |
| `text-mode` / `.txt` | ✅ | `.txt` / `.text` / 无后缀回落到 text-mode；能力只有 text.edit/selection/copy，codec 是纯文本；对象/块拒绝且不改正文；含对象的缓冲区进入时只读并显式诊断、存盘拒绝 |
| 包运行时 Phase 1 | ✅ | 发现 / 清单 / API 版本 / 生命周期 / UI |
| face / 主题 | ✅ | `eikonal.theme` + API v3；face 可继承/覆盖，主题可叠加，不动包代码 |
| 包系统 | ✅ | `eikonal.package`：目录归档（内置只含 `code/themes/`）、版本约束、依赖事务（冲突回溯）、安装/升级/删除、selected、主题包、启动自动加载、可标记包菜单；安装复制跳过 `.git`/`_eikonal-fasl`/`dist` |
| 包依赖锁文件 | ✅ | `<package-directory>/package-lock.sexp`：`:format` / 生成时间 / 按包名排序的 name/version/systems/requires；安装/升级/删除后原子刷新；启动检查缺锁只提示，版本/依赖/系统漂移、缺包、禁用包写显式 WARNING；`M-x package-write-lock` / `package-verify-lock`；第一版只做快照，不参与求解 |
| 默认包加载 | ✅ | `run.sh` 默认 `EIKONAL_PACKAGES=1` / `AUTO_LOAD=all` / `PACKAGE_PATH=EIKONAL_DIRECTORY`；发现带清单的 `eikonal.*` 运行时包，递归依赖；`EIKONAL_PACKAGES=0` / `AUTO_LOAD=none|selected` 退出 |
| 包加载/卸载 | ✅ | 加载先递归 `:requires`（eikon → link/math/image、latex → ebib）；卸载有已加载依赖者时拒绝，需 `:force`；推荐包集 + `M-x install-recommended-packages` |
| 包运行时 API 边界 | ✅ | math/image/markdown 只声明 `eikonal.api`（markdown 另依赖 rich-text，math/image/link 另依赖 CLIM）；rich-text 已入核，直接依赖 editor.base/base/cluffer |
| 包运行时 Phase 2 | ✅ | 钩子归属、禁用状态持久化、命令/键绑定清理（按清单命令） |
| Markdown 包 | ✅ | 行级 decoration → document annotation 投影，视图按 run 绘制；声明 v4 document 能力与 `:markdown` codec；布局仍按 Cluffer 行 |
| Markdown 表格边界 | ✅ | 转义竖线、空单元格、首尾竖线、对齐、序列化转义、结构编辑区间；`check-markdown-table-edges` 48 项 |
| Markdown 结构编辑 | ✅ | bold/italic/code、标题 set/promote/demote、列表/任务、引用、围栏、链接走 `session-edit`，只改源码 span；表格命令见下一行 |
| Markdown 表格结构 | ✅ | 插/删行、插/删列、对齐循环；表头/分隔行/最后一列保护；一次命令一个事务、一次撤销；缩进/无首尾竖线/转义竖线；`check-markdown-table-structure` 117 项 |
| 主编辑区切 surface（F） | ✅ | 有文件或普通命名的 txt/md 经 `show-buffer`/打开文件默认把主窗格换成 document-surface-pane（buffer backend），`.eik` 打开也在主窗格用 tree session；`C-x C-v` 切换、`Esc`/`C-c C-r` 回 line view（回退后 auto 关闭）。光标/选区/滚动迁移、编辑/保存/回 point、M-w/C-y kill ring、C-s/C-r surface 搜索已通；`.eik` 回 line view 显示只读源码缓冲区，再切回复用同一棵 tree document；IME 的 preedit/候选框定位、非 ASCII/IME 提交字符走 session、txt/md/eik surface 分窗（每窗独立 session/view state/undo 栈）、回车/C-k/C-w/C-y/C-x u、C-M-0 关分窗、C-M-1 提升额外 surface、滚动回 line view 等 surface 编辑/窗口状态已接 |
| 面板统一（G） | ✅ | 主题列表、帮助、包列表默认入口是 read-only document session；聊天 document 视图是可刷新只读 session；主聊天面板有会话后自动用 document surface（`chat-surface-table`：只读 surface + Tab 折叠 + C-c C-f 跟底），旧的切换用户命令已删除；旧自绘窗格只作首次会话前的占位 |
| 其他语言包 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ✅ | 用户确认真实桌面 fcitx 可用；`check-ime` 覆盖 committed text/组合态管线 |
| Info 阅读器 | ⛔ | 建议不做或只做最小解析器 |
| 长会话重画 | ✅ | 首帧线性（800 条约 0.8s / 1600 条约 1.5s）；二次重画 10–55ms，追加 25–70ms；行度量已缓存 |

## 3. 已知缺口

### 3.1 document / 编辑区

- **主编辑区**的 txt/md/eik 默认走 `document-surface-pane`；line view 保留为
  `C-x C-v` / `Esc` / `C-c C-r` 的 fallback。剩余细节是少数全局命令的 surface 版本、
  真实物理输入法回归和主编辑区/独立 surface 窗口之间的窗口位置同步。
- Phase A–F 已接通；Phase G 是可选面板统一，主题、帮助、包列表、聊天 document
  视图已迁移，主聊天面板已切到 document surface（旧自绘窗格只作占位）。
- 聊天 document 模式的折叠/选择/光标已统一成 `(消息下标 . 偏移)`：折叠行用偏移 -1，
  不再用半整数屏幕行；只有 `C-c C-d` 旧分页回退仍用行坐标。
- 编辑器 Markdown 的 decoration 已通过 document adapter 投影成 annotation，视图按 run
  绘制；但**布局**仍按 Cluffer 行，不是 document 节点布局（这是最后一层）。
- Markdown 表格结构只做插/删行、插/删列与对齐循环；不做列宽调整、单元格合并/跨行。
  表头/分隔行和最后一列明确拒绝，失败不改源码、不留空撤销步；结构编辑只重写被碰到
  的源码 span。
- 表达式结构变换、transpose、`extract-as-function` 与编辑器工具的**多行**局部替换仍直接驱动
  text.editing/Cluffer；它们由命令级事务记录逆操作，撤销覆盖，但不是 document 写路径。
- 直接编辑（不在命令里）与跨缓冲区编辑仍走 Cluffer 的回落路径。
- 公式修改已经作为 object edit 进 document 事务/撤销，但公式节点本身不变（普通缓冲区
  里仍是一个原子 item），不是节点写路径；跨行/块级布局也还是 Cluffer 行。这是“直接
  编辑”的下一层。
- 链接打开已统一到 `open-link`：surface/聊天只读点击打开、可编辑用 `C-c C-o`；
  默认复制，`*open-link-function*` 可配外部打开。`link-object` 可插入/编辑（eikon），
  颜色走 `link` face，`M-n`/`M-p` 导航，每窗后退/前进历史（`link-back`/`link-forward`）。
  见
  [link-system.md](link-system.md)。

### 3.2 聊天

- 长会话**首帧**仍线性（800 条 / 96 万字约 0.8 秒，1600 条约 1.5 秒）；收尾追加、
  滚动已增量（二次重画 10–55ms，追加 25–70ms）。基准：
  [`dev/tools/bench-chat-layout.lisp`](../dev/tools/bench-chat-layout.lisp)。
- 渲染缓存已覆盖屏幕行度量；实时尾巴仍要重排，但不再重量整段历史。

### 3.3 包与运行时

- 公共 API 是 v5（v2 的 document/渲染器 + v3 的 face/主题 + v4 的 mode document
  能力/session + v5 的 link 移出/缺包占位/每窗包私有状态 + smex/M-x 窄面）。
  `eikonal.api` 不再导出 link；smex 的 M-x 面已随 W4、link/占位面随 W5 合并。
  markdown/math/image 的清单都声明 v4，link/smex/eikon 声明 v5。
  markdown/smex 依赖 `eikonal.api` + `eikonal.rich-text`，math/image/link 依赖
  `eikonal.api` + `eikonal.clim`，都不再引用 `eikonal.editor.base` /
  `eikonal.base` 内部符号。
- `eikonal.rich-text` 已是核心系统（`code/rich-text/`），由 `eikonal.editor` 依赖
  加载；document 内容样式由它统一解释（`content-text-style` / `content-ink`），
  不再是可安装包。
- `eikonal.package` 的同一个 `package-desc` 同时承载分发与运行时字段；包运行时不再
  是独立系统。依赖冲突会回溯换版本；启动自动加载可配 `:none` / `:selected` / `:all`，
  禁用状态仍落盘到 `~/.eikonal.d/runtime-packages.sexp`；`package-lock.sexp` 第一版
  已落地（安装/升级/删除后原子刷新，启动只报告漂移）；autoload 生成还没做。
  锁只做已安装快照，不参与依赖求解/版本钉死；没有自动恢复或同步动作，漂移后只有
  `M-x package-write-lock` 重写。
- 包系统当前**明确只做本地目录归档**；HTTP 归档、签名、tar 包与 `package-vc`
  不在当前范围。
- 本地范围内已补齐：可标记包菜单、依赖冲突回溯、启动自动加载、包锁文件；还缺索引
  增量与 autoload 生成。
- 卸载会摘运行时注册与安装目录；钩子只摘包新加的回调，清单里声明的命令会从所有
  已登记命令表里摘掉（含菜单/按键）；ASDF 代码仍在镜像里。
- 主题已接线到正文/光标/Markdown 链接与标记/补全/公式/窗格底色，以及聊天选区、用户
  气泡、代码块、折叠灰、M-x 浮层、顶栏次要文字、代码卡标题/边框、表格表头/外框与
  输入框边框、mode line、isearch 命中、聊天报错；`eikonal.link` 的 `link-object`、
  renderer 的 `:link` run 与帮助链接都走 `link` face（见
  [link-system.md](link-system.md)）；warning 等仍有少量绘制点未接 face，见
  [theme.md](theme.md) §5.3。

### 3.4 其他

- IME 真键盘按用户确认真实桌面 fcitx 可用；合成事件与组合态管线由 `check-ime`
  覆盖。Xvfb 环境里 SDL2 没接上 fcitx，那只是该测试环境的限制，不再当作阻塞。
- 77 个审计脚本，74 个进 `--full`（`check-package-workspace`、`check-eikon-cross`、
  `check-auto-load` 由 `make packages` 调用）（已迁包的审计在各自包仓）；
  索引见 `dev/audits/README.md`。
- 离屏 GUI 审计的 SDL2 teardown 已修：事件循环关闭后再收到 `DESTROY-WINDOW` 只记
  debug，不再从销毁线程发错误；后台 `make audit` 不再挂在 `check-main-surface`。
  只读 home 下窗口位置写入会 warn，建议 `EIKONAL_STATE_DIR` 指向仓内可写目录；
  断言未放宽。
- 不接 GitHub Actions；门禁只在本地/自建环境跑：`make check` / `make audit` /
  `make workspace`。

## 4. 下一步（拆包后重规划）

> rich-text 已入核；markdown / math / image / link / smex 的独立仓库已落地
> （link 只到数据层）。eikon 已完成 P2.6，`.eikon` 是默认文档格式。
> 任务队列、依赖和估计见 [remaining-work.md](remaining-work.md)，拆包细节见
> [package-split-plan.md](package-split-plan.md)。

1. **P0 结算**：已完成——文档提交、三套门禁、`pre-package-split` 标签、目标 4 分窗回归。
2. **P1 基础设施**：六仓骨架、`dev/package-workspace.lisp`、`make packages`、
   `dev/build-package-archive.sh` 已完成。
3. **P2.0 rich-text 入核**：已完成——`code/rich-text/`、editor 依赖、content-text-style/
   content-ink 统一 document 内容样式。
4. **P2.1–P2.4**：image/math/markdown/smex 仓库已迁移；旧内置副本已删除；
   聊天 Markdown 解析已迁入 markdown，chat 只留纯文本回落。
5. **P2.5 link 数据层**：已完成（W5）——`eikonal.link`、API v5 的 link/占位部分、
   聊天 `*link-node-maker*`、`.eik` 兼容入口与缺包占位；行为 P0–P4 也已随 P4 完成。
6. **P2.6 eikon**：已完成——`eikonal.eikon`、`eikon-mode`、`.eikon` v3、嵌入文档引用、
   核心通用格式注册表；`.eik` 只读 legacy。
7. **P3 包系统**：已完成——内置归档只留 `code/themes/`，安装复制跳过版本库/缓存/
   产物，加载递归 `:requires`，卸载依赖保护，推荐包集与 `check-package-workspace`。
8. **P4 link 行为**：打开/命中/编辑/跟随；`P5.1` 目标 1B/1C 已完成。
9. **P5 遗留目标**：P5.2 目标 3（markdown 表格边界）；P5.3 image P0/P1；
   目标 4 已完成。
10. **默认加载本目录所有包**：已完成——`run.sh` 默认 all、`EIKONAL_PACKAGES=0`/
    `AUTO_LOAD=none` 退出；只加载带清单的 `eikonal.*` 包，不扫 tests/任意 .asd。
11. **P6 latex/ebib/pdf 联动**：已完成——latex 默认 `.eikon`、pdf-image 引用对象、
    `check-eikon-cross` 跨包审计。
12. **P7 发布**：已完成——六包 `0.1.0`、标签 `v0.1.0`、归档安装；`make check`/
    `make audit`（73）/`make workspace`/`make packages` 全绿。发布说明见
    [releases/0.1.0.md](releases/0.1.0.md)。
13. **包依赖锁文件第一版**：已完成——`package-lock.sexp`、原子刷新、启动漂移报告、
    `M-x package-write-lock` / `package-verify-lock`、`check-package-lock`（37 项）。
    锁只做已安装快照，不参与依赖求解或版本钉死。
14. **Markdown 表格结构**：已完成——插/删行、插/删列、对齐循环、单事务撤销与逐字
    保真，`check-markdown-table-structure` 117 项（`make packages`）。
15. **0.1.1 收尾**：已完成——四套门禁 + 归档 + 三条 `run.sh` 冒烟全通过；发布候选
    说明见 [releases/0.1.1.md](releases/0.1.1.md)。包版本与标签等最终确认后再打。

严格任意乱序 undo 不混进拆包，单独立项。

## 5. 相关文档

- 架构与决策：[architecture.md](architecture.md)
- document 目标模型：[document-model.md](document-model.md)
- 扩展指南：[extending.md](extending.md)
- 主题与 face：[theme.md](theme.md)
- 链接系统规划：[link-system.md](link-system.md)
- 包系统：[package-system.md](package-system.md)
- 剩余工作（目标 1/3/4）：[remaining-work.md](remaining-work.md)
- 变更摘要：[../CHANGELOG.md](../CHANGELOG.md)
- 历史进度日志：[history/progress-log.md](history/progress-log.md)

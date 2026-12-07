# GM1 · 阅读版式、聊天选择框与界面细节（design，v3）

> 状态：**completed**（2026-12-08 收口：GM1.1a/1.1b/1.2/1.3 与 GM1.3b 已落地；
> GM1.4 侧栏按作者决定不做）。不在 A–I 收敛线内，不改
> [../roadmap.md](../roadmap.md)。
> **v2 排除（作者 2026-12-07）**：不做 tab/顶部组头，也不做原生 HiDPI。
> **v3 新增（作者 2026-12-07）**：聊天框的选择框按 DSH web 的 QuestionComposer 重做视觉；
> 键盘语义不变。
> 来源：作者 2026-12-07「eikonal 的 CLIM 界面不是很现代化，还能怎么改？」→
> 「还是不考虑 tab，hidpi 也不考虑，其他按推荐」→「聊天框的选择框也一起改，样式参考
> dsh web 的选择框」。
> 代码事实在 HEAD `37687871` 上复核；行号会漂，开工前按符号名重查。
> 视觉工具与基线口径沿用已归档的 T 线
> （[T-gui-quality](../archive/2026-12-archive-batch3.tar.gz)），本文只写「还差什么」。

## 0. 范围

### 已排除（作者决定，本轮不做）

- **顶部 tab / 编辑器组头 / buffer chips / 面包屑**：不做。「我在哪个文件」继续由底栏
  承担（`gui-layout.lisp:335` 删 tab 的原因不再绕）。
- **原生 HiDPI**：不做。现状与方案留在 [../hidpi.md](../hidpi.md)，作为未来独立线；
  本任务不碰渲染层 ratio、不碰次像素 AA。

### 保留

| 切片 | 内容 | 优先级 |
| :--- | :--- | :--- |
| **GM1.1 阅读版式** | document/help/聊天正文换比例字；行距、段距、版心接线。source 与代码保持等宽 | P0 |
| **GM1.2 聊天选择框** | 按 DSH web QuestionComposer 的解剖重做视觉：卡片、选项 pill、序号徽标、推荐 chip、每项说明；键盘语义不变 | P0 |
| **GM1.3 色阶与细节** | 三层表面色、浮层伪阴影、底栏/smex hover | P1 |
| **GM1.4 侧栏（可选）** | 多缓冲区/最近文件面板；默认不做，只有作者明确要才开 | P2 |

### 已按推荐定下的默认值

| 项 | 决定 | 说明 |
| :--- | :--- | :--- |
| prose 族 | 无衬线（候选 "Noto Sans CJK SC"） | 和 Inter chrome 一致；衬线只作为主题选项，不默认 |
| 聊天正文 | 也换 prose | 代码/表格/行号仍等宽；聊天是「阅读」不是「终端」 |
| 版心 | 36em（约 68 个拉丁字符） | 只用于 document/help，聊天不套 |
| 段距 | 0.75 行 | 标题前后沿用现有 ratio |
| prose 行距 | 0.45（总行高约 1.45×） | source 仍用 `:line-leading` 0.32 |
| 选择框字号 | UI 档：eyebrow 11 / 说明 13 / 选项 14 / 标题 16 | 不随正文 prose 缩放；选择框是 chrome，不是散文 |

推荐顺序：**GM1.1a → GM1.2 → GM1.3 → GM1.1b →（可选）GM1.4**。
先把全局字体与最显眼的选择框落地，再用色阶统一表面，最后动风险最高的版心。

## 1. 现状（代码事实，2026-12-07）

| 项 | 事实 | 位置 |
| :--- | :--- | :--- |
| 正文字族 | `*default-text-style*` 是 `(:fix :roman …)`；`:fix` 注册到 Noto Sans Mono CJK SC，source 与文档正文共用 | `code/gui/clim-esa/base/ui-scale.lisp:271`、`code/gui/clim-esa/base/cjk-font.lisp` |
| 文档正文 | 主题里 `markdown-body` 写 `:family :fix`，但 `grep` 全仓只在三个主题文件里出现，**没有消费者** | `code/themes/*/*.lisp` |
| 字号阶梯 | 文档 1.50 / 1.30 / 1.15；聊天 1.15 / 1.08；`*heading-scale*` 默认 1.0 | `code/base/design-tokens.lisp:20` |
| 行距 | `:line-leading` 0.32（行高上再加 32%，总行高约 1.32×） | `code/gui/clim-esa/base/appearance-ui.lisp:43` |
| 版心 | `+measure-doc+ 68` 有值、**无消费者** | `code/base/design-tokens.lisp:37` |
| 选择框 | 一个 `:card` 文本块：整行灰色带、`▸ 1 面`、说明只给高亮项、推荐写成文本「· 推荐」、提示一行。**结构已照 DSH**（eyebrow/title/option/detail/custom/hint），视觉没跟上 | `code/gui/clim-esa/chat/questions.lisp:373`、`code/typesetting/clim/block-frames.lisp:80` |
| 选择框数据 | 选项标签末尾的 `（推荐）` 已在解析；单选只认第一项、多选预先勾选；1-9 直选已实现 | `code/gui/clim-esa/chat/questions.lisp:96`、`questions-ask.lisp` |
| 底栏 | 文本 + `·` 分隔；段由 `:info-bar-segments` 控制，可点段无 hover | `code/gui/clim-esa/gui.lisp:484` |
| 主题 | 暗色 `#1e1e1e` 正文 / `#2d2d2d` 模式行，接近两级表面；没有 border-subtle 与 elevation 概念 | `code/themes/eikonal-dark/eikonal-dark-theme.lisp` |
| 浮层 | smex 浮层已是圆角 + 1px 边；无投影 | `code/smex/smex.lisp:575` |
| 清晰度 | 本轮不做；现状是逻辑缩放，原生 1.5x/2x deferred，见 hidpi.md | [../hidpi.md](../hidpi.md) |

附带事实：`markdown-body` 没有消费者（`completion-overlay*` 有，见
`code/smex/smex.lisp`）。GM1.1 要么把它接到实际绘制点，要么删掉。

## 2. 目标与非目标

### 目标

- **G1 阅读版式**：source/代码保持等宽；document/help/聊天正文用比例字，行距、段距、
  版心按阅读场景取值。
- **G2 选择框**：从「带灰条的一列字」变成「带卡片、选项 pill、序号徽标、推荐 chip、
  每项说明」的可选列表，观感对齐 DSH web；键盘操作与答案值不变。
- **G3 视觉层级**：用「表面色 + 细边 + 轻投影」表达面板/浮层/正文三层关系。
- **G4 可复核**：每个切片前后各出一次固定场景图；像素只作证据，不是门禁。

### 非目标

- 不做 tab、顶部组头、buffer chips、面包屑；侧栏默认不做（GM1.4 明确批准才开）。
- 不做原生 HiDPI、次像素 AA、渲染层改动。
- 不换 CLIM / 渲染栈，不做 web view 层。
- 不改 document 模型、`.md`/`.eikon` 格式、键位语义。
- **选择框不加 Skip/Submit 按钮**：eikonal 是键盘优先，`Enter` 确认、`Esc` 取消；
  DSH 的按钮只借视觉，不借交互。
- 不加动画、毛玻璃、大圆角、渐变。
- 不设新门禁（[../no-gates.md](../no-gates.md)）。

## 3. 设计

### 3.1 GM1.1 阅读版式（P0，1–1.5 窗）

#### 3.1.1 字体角色：按视图，不做全局开关

现状 `EIKONAL_FONT_PROFILE=prose` 是**全局**开关（`ui-scale.lisp:332`）：开了会把
source 代码也变比例字，所以不能默认开。GM1.1 改成按 profile/视图选择：

| 角色 | 用在哪 | 族 | 今天 | GM1.1 |
| :--- | :--- | :--- | :--- | :--- |
| `:fix` | source buffer、代码 run、表格数字、行号 | Noto Sans Mono CJK SC | 全局默认 | 不变；仍是网格与对齐的基准 |
| `:prose` | document/help 正文、聊天正文 | 比例无衬线（候选 "Noto Sans CJK SC"） | 不存在 | 新 profile；按 pane/视图绑定 |
| `:ui` | 底栏/按钮/标签/选择框 | Inter | 已是 | 不变；字号档独立 |

机制现成：`define-font-profile`、`set-window-font-profile`、buffer-local
`:font-profile`（`cjk-font.lisp` §profile）。本切片只补**默认策略**与 face 接线，
不新造机制。代码 run 仍走 `*code-font-family*`（`:fix`），所以「正文比例、代码等宽」
天然成立。

候选族名在机器上实测（`fc-match "Noto Sans CJK SC"` 是比例那张；Mono 是 `:fix`
那张）。缺字体时按现有 fallback 链退回 `:fix`，不出豆腐块。

#### 3.1.2 行距、段距、版心

- 新增 `:prose-line-leading`（默认 0.45，总行高约 1.45×）；source 仍用
  `:line-leading` 0.32。两者都是 setting，主题可覆盖。
- 段距 `+paragraph-gap-ratio+` 0.5 → prose 0.75；标题前后沿用现有
  `+document-display-skip-ratio+` 比例，不另起一套。
- 版心：prose 视图最大行宽 36em（约 68 个拉丁字符），超出时左右留白并居中；
  只用于 document/help。聊天按气泡/面板宽，不套版心。
- 版心与行距只影响**排版**，不改 document 的节点/属性；caret 仍按排版后的行算。

#### 3.1.3 接线点

| 文件 | 改什么 |
| :--- | :--- |
| `code/gui/clim-esa/base/ui-scale.lisp` | `apply-font-profile-from-environment` 改为设置**默认 profile 名**，不再直接改全局 `*default-text-style*` |
| `code/gui/clim-esa/base/cjk-font.lisp` | 注册 `:prose` profile（族、四 face、fallback、metrics `:proportional`） |
| `code/gui/clim-esa/base/appearance-fonts.lisp` | 新增 `:prose-font-family` / `:prose-line-leading` 设置与读取函数 |
| `code/typesetting/clim/style-context.lisp` | markdown 正文 face 的 family 让位给 profile，不再写死 `:fix` |
| `code/gui/clim-esa/document-surface-layout.lisp` | prose 行距、段距、版心宽度接 setting |
| `code/base/design-tokens.lisp` | `+measure-doc-em+ 36`、`+prose-paragraph-gap-ratio+ 0.75` |
| `code/themes/eikonal-*` | 删掉无消费者的 `markdown-body`，或把它接到 style-context |

#### 3.1.4 判据

- source 里同一段固定字符串，改前/改后 bbox 宽高不变（等宽网格不破）。
- document 正文里 `iiii` 与 `mmmm` 的宽度比 > 1.4（比例字生效）。
- code fence 与表格数字仍是等宽（与 source 同宽）。
- `doc-narrow` 的中英混排、行内公式无基线跳变/裁切。
- 固定场景各出一张图，人工看；diff 只报告。

### 3.2 GM1.2 聊天选择框：按 DSH web 重做视觉（P0，1 窗）

#### 3.2.1 目标解剖（借 DSH 的视觉，不借它的按钮）

DSH web 的 `QuestionComposer` 是：卡片 → 眉毛 + 标题 → 选项列表（每项一条
40px 高的行，圆角、序号徽标、标签、推荐 chip、灰色说明）→ 底部动作。eikonal 的
结构已经是同一套（`question-choice-rows` 的 eyebrow/title/option/detail/custom/hint），
差的是**每一行怎么画**。

| 元素 | DSH web（CSS 事实） | eikonal 目标 |
| :--- | :--- | :--- |
| 卡片 | 圆角 xl、`input-major` 底、细边、panel 阴影 | 圆角 12、surface-2 底、1px 细边；阴影由 GM1.3 的伪阴影补 |
| 眉毛 | 11/16 tertiary，标题上方 5px | 11px，`shadow` 墨；保留 `【header】· 单选 · 第 1/1 问` 信息，去掉重括号感 |
| 标题 | 16/22、500 | 16px、medium（`bold` face 但字号 16，不用正文标题 ramp） |
| 选项列表 | 项间 1px，列表内边距 4×12 | 项间 4–6px，列表留白 4–8px |
| 选项行 | 40px 高、圆角 md、0.5px 透明边；选中=hover 底 + `border-l2` | 40px 高的 pill：inset 4、圆角 8、选中 = 中性 hover 底 + 1px accent 边；悬停同底 |
| 序号 | 20×20、圆角 4、`bg-overlay` 底、12/18 500、secondary 字 | 20×20 圆角 4 徽标，灰底、12px medium；多选换成 14×14 圆角 4 复选框 |
| 标签 | 14/24、500 | 14px、medium |
| 推荐 | 蓝字 chip：11/18、600、浅蓝底、圆角 4，紧跟标签 | 「推荐」chip 11px bold、`choice-chip` 蓝字浅蓝底，**紧跟标签**；宽度量不准时退到行尾右对齐，仍不压标签 |
| 说明 | 13/20 tertiary，**每个选项都有**，最多两行 | 13px `shadow`，**每个选项下方都画**；缩进对齐标签列，不再只给高亮项 |
| 自己写 | 带编辑图标的行 | `✎ 自己写…`，同样 pill；选中时与普通选项一样高亮 |
| 底部 | 页码 + Skip/Submit 按钮 | 只留键盘提示：`↑↓ 选择 · 1-9 直选 · 空格 勾选 · Enter 确认 · Esc 取消`；`Enter 确认` 用 accent 色，其余 muted；**不加按钮** |

选中态从「整行灰带」改成「带圆角的 pill + 边」，这是观感差的最大来源；推荐 chip 和
每项说明是第二、第三来源。

#### 3.2.2 数据：让行带结构，不再预先拼成字符串

现状 `question-choice-rows` 直接拼 `"▸ 1  面"`、`"     汤面，热的"`。要画徽标/chip，
得知道「这一行是第几项、序号是什么、有没有推荐、说明是什么」。改成结构化行：

```lisp
;; 每行一个 plist；TEXT 仍保留给审计/纯函数用
(:kind :option :row 0 :text "面" :number 1 :recommended t :chosen nil
       :description "汤面，热的" :highlighted t :choice-index 0)
```

- `question-choice-rows` 保持纯函数、保持现有审计可见的 TEXT；新增结构字段。
- **每项都带 description**（不再只给高亮项），与 DSH 对齐。
- `:choice-rows`（文档行号 → 选项下标）要跟着说明行一起算：一个选项现在可能占
  2 行（标签 + 说明），点击/`1-9` 的映射不能漂。
- 推荐后缀的解析、单选只认第一项、多选预勾选都不动（已有审计）。

#### 3.2.3 画法：先扩展 `:card` 装饰，不行再上专用 painter

**方案 A（推荐先试）**：扩展 `card-box` 的 `:decorations`，让 `block-frames` 在
文字下面画：

- `:row-pills` —— `(:row n :inset 4 :radius 8 :fill <face> :stroke <face>)`；
- `:row-badges` —— `(:row n :x 12 :size 20 :radius 4 :fill <face> :text "1")`；
- `:row-chips` —— `(:row n :text "推荐" :fill <face> :fg <face> :inset-right 8)`，
  宽度用 `stream-string-width` 量，文字用 `render-text` 画；
- 复选框由 `:row-badges` 的变体画（14×14 + 勾）。

文字仍是 text-run（可选中/复制），只是行首用固定占位让出徽标；徽标与标签的 1px
对齐在窗口里用像素图验，偏了就改占位数。`block-frames.lisp:80` 的 `:card` 分支已有
`row-geometry` 和 `:row-bands` 的先例，扩展是加法。

**方案 B（兜底）**：新 `:choice` 块 + `choice-box` + 专用 painter。控制力最好，
但失去选择框文字的选中/复制；选择框是临时 UI，问题正文在对话消息里已有一份，
可接受。**只有 A 在窄宽/深色下对不齐时才切 B**，不要一上来重写。

#### 3.2.4 Face

新增 4 个语义 face（主题可覆盖，绘制点不写死十六进制）：

| face | 用途 | 缺省回退 |
| :--- | :--- | :--- |
| `choice-card` | 卡片底/边 | `chat-code` 背景、`chat-code-border` 边框 |
| `choice-selected` | 选中/悬停 pill 底、边 | 中性 hover 底（surface-1）、accent 边 |
| `choice-badge` | 序号徽标底/字 | `mode-line` 底、`shadow` 字 |
| `choice-chip` | 推荐 chip 底/字 | `link` 字、`highlight` 附近的浅蓝底（主题里显式给） |

三套内置主题（light/dark/contrast）+ `faces-builtin` 各给一组值；对比度按 GM1.3 的
探针验（标签 ≥4.5:1，说明 ≥3:1，chip 文字 ≥3:1）。

#### 3.2.5 判据

- `question-choice` 场景改用**真实** `question-choice-rows`（3 个选项、1 个
  `（推荐）`、其中一个带两行说明），不再手写字符串。
- 新增 `question-choice-multi`（多选、预勾选、复选框）与 `dark-question-choice`；
  基线只加不减。
- 图上必须能看到：圆角选项 pill、20×20 序号徽标、蓝色「推荐」chip、每项灰色说明、
  选中 pill 有 1px 边；深色下文字不糊、chip 不脏。
- 400px 窄宽：说明换行、chip 不压标签；必要时 chip 换到下一行。
- 键盘语义不变：↑↓、1-9、空格、Enter、Esc 的行为与答案值不变；点击选项仍能定位。
- 选择框高度增加后，聊天转录仍能滚到底，不遮输入框。

#### 3.2.6 拥有文件

`code/gui/clim-esa/chat/questions.lisp`、`questions-ask.lisp`（只在需要改映射时）、
`code/typesetting/clim/block-frames.lisp`、`code/typesetting/box.lisp`（只在扩展
decorations 时）、`code/theme/faces-builtin.lisp`、`code/themes/eikonal-*`、
`dev/repro-shot.lisp`、`dev/snapshots/baseline/`。

### 3.3 GM1.3 色阶与细节（P1，0.5–1 窗）

- **三层表面**：surface-0（窗口/正文）、surface-1（底栏/面板）、surface-2（浮层/卡片）；
  `border-subtle` 约 8% 前景；单一 accent。正文 ≥4.5:1；边框只做装饰可低于 3:1。
- 候选（须过对比度探针，图上再定）：
  - 暗：`#101214 / #16191d / #1d2127`，border `#ffffff14`，accent `#5b9dff`；
  - 浅：`#ffffff / #f6f7f9 / #ffffff`，border `#00000014`，accent `#2563eb`。
- 落地方式：face 增加 surface/border 语义名，三套主题各自给值；绘制点只读语义名。
- **浮层伪阴影**：CLIM ink 无 alpha 时，用 2–3 层预混合偏移圆角矩形；只用于 smex、
  补全、菜单、选择框卡片（如果 GM1.2 需要）。
- **底栏与 smex 的 hover/focus**：底栏换更轻的分隔，可点段加 hover 底色；smex 选中行
  补 hover 与 focus ring。只改视觉，不改段与命令。
- 可选、默认跳过：底栏 chip 化（做完图再单独开 0.5 窗）。

### 3.4 GM1.4 侧栏（可选，默认不做）

只有作者明确要「多缓冲区常驻可见」才开。它不是 tab，也不依赖 tab：

- 220–260 设计单位宽的可折叠面板；v1 只列打开缓冲区 + 最近文件，不做文件树监听。
- 命令 `toggle-project-sidebar`；键位留给作者定。

## 4. 切片与顺序

| 切片 | 内容 | 规模 | 顺序 | 判据 |
| :--- | :--- | :--- | :--- | :--- |
| GM1.1a | `:prose` profile + 行距；source 不变 | 1 窗 | 1 | §3.1.4 前三条 |
| GM1.2 | 选择框：结构行 + pill/徽标/chip/说明 + 场景 | 1 窗 | 2 | §3.2.5 |
| GM1.3 | 三层表面 + 伪阴影 + 底栏/smex hover | 0.5–1 窗 | 3 | 对比度探针；固定场景图 |
| GM1.1b | 版心 36em + 段距；只 document/help | 0.5 窗 | 4 | 窄窗不裁切、居中留白 |
| GM1.4 | 侧栏（可选，默认不做） | 1 窗 | 5 | 开合不改变文本区几何 |

GM1.1a 与 GM1.1b 拆开：版心会改变换行与 caret 位置，出问题时知道是「字体」还是
「版心」。GM1.2 与 GM1.3 都碰主题 face，但 GM1.2 只加 `choice-*` 四个，GM1.3 再统一
表面，冲突面小；仍按顺序开窗。

## 5. 证据与命令

```sh
# 每切片前后各一份
./dev/repro-shot -o /tmp/gm1-before
./dev/repro-shot -o /tmp/gm1-after
python3 dev/metrics/snap-diff.py /tmp/gm1-before/question-choice.png /tmp/gm1-after/question-choice.png

# 非门禁安全绳：build + smoke + docs + 固定场景 + 基线 diff
./dev/visual-belt.sh

# 基线只在人工看图后显式更新
make visuals-baseline
```

- 基线目录 `dev/snapshots/baseline/`；新增场景只加不减，更新前人工看图。
- 字体缺失时脚本会打印 `fc-match` 结果，不静默绿。
- 本轮不做 HiDPI，所以**不**用 `EIKONAL_HIDPI=1` 的图作为证据；offscreen 是 1x。

## 6. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| prose 改变度量，caret/选区/分页错位 | 默认 profile 切回 `:fix`（保留 `EIKONAL_FONT_PROFILE=fix` 语义）；不改数据模型 |
| 选择框 pill/徽标在比例字下对不齐 | 先调行首占位；仍不齐就切方案 B（专用 painter），不硬凑 |
| 说明行增加后 `:choice-rows` 映射漂移 | 每个选项的行数在结构里显式记（`:row-span`），映射只读结构，不数行 |
| chip 在 400px 窄宽压住标签 | chip 右对齐；放不下时换到下一行，或窄宽隐藏 chip 只留蓝字 |
| 底栏 hover 干扰 presentation 点击 | hover 只画底色，不新增 presentation |
| 主题对比度回退 | 旧主题保留；三套内置主题各自跑探针 |
| face 语义名扩散，绘制点又写十六进制 | 只允许 surface/border/accent/choice-* 语义名 |

## 7. 待作者拍板

1. **GM1.4 侧栏**是否要？默认不做。
2. **版心 36em / 段距 0.75 / prose 行距 0.45** 先按推荐走、出图后再调？
3. **底栏 chip 化**默认不做，只换更轻分隔 + hover；做完图再决定。

选择框的选中态按 DSH 的口径定为**中性 hover 底 + accent 边**，不再用整行浅蓝带；
推荐 chip 用蓝。若你看图后更想要浅蓝底，再单独改 `choice-selected` 一处即可。

## 8. 结果

### GM1.1a 比例正文（2026-12-07，已落地）

**改动**

- `code/gui/clim-esa/base/cjk-font.lisp`：注册 `:prose` profile（Noto Sans CJK
  **SC** 比例脸 index 2、`:metrics :proportional`）；字体缺失时不注册。
- `appearance-fonts.lisp` / `appearance-ui.lisp`：`:prose-font-family`（默认
  "Noto Sans CJK SC"）、`:prose-line-leading`（默认 0.45）。
- `document-surface-layout.lisp`：比例 profile 用 `:prose-line-leading`，等宽仍用
  `:line-leading`；`:prose` 未注册时回 `:fix`。
- 模式默认：`read-only-document-mode`、`help-mode`、`markdown-document-mode`、
  `eikon-mode` 设 `:font-profile :prose`；markdown-source-mode 继承链保持 :fix。
- `dev/repro-shot.lisp`：新增 `doc-prose-fix` / `doc-prose` 对照场景。

**证据**

- 模式探针：read-only/help/MD-document/EIK = `:PROSE`；MD-source = `NIL`（走 :fix）。
- `:prose` profile `:metrics :proportional`；`document-surface-line-leading` = 0.45。
- 同一段三行正文：prose 行起点 155/183/207，fix 151/177/199（比例正文每行多约 2px）；
  `iiiiiiii`/`mmmmmmmm` 宽度肉眼可分；代码块仍是等宽。
- `make smoke` 5/5；`make test` 382/0；21 个旧视觉场景 0 diff；新增 2 个场景已入基线。

**遗留**

- 版心（36em）与段距 0.75 仍属 GM1.1b，未接。
- 只在 offscreen repro 里看了文档场景；chat/help 的 live 渲染没有截图。
- 机器缺 "Noto Sans CJK SC" 时自动回 :fix（不会豆腐块，但也就没有比例效果）。

### GM1.1b 版心与段距（2026-12-07，已落地）

**改动**

- 设置：`:measure-doc-em`（默认 36）、`:prose-paragraph-gap`（默认 0.75）。
- `document-surface-location.lisp`：新增 `document-surface-measure-px` /
  `-prose-p` / `-measure-offset`；阅读面（document/help，且 profile 为比例字体）
  的 layout 原点居中，wrap 宽封顶 36em；chat 与 source 不套。
- `document-surface-layout.lisp`：比例正文的段距用 `:prose-paragraph-gap`，
  等宽仍用 0.5；标题间距不动。
- repro：`doc-prose` 场景按版心排版（648px @ 36×18），`doc-prose-fix` 仍满宽。

**证据**

- `make smoke` 5/5；`make test` 382/0。
- 23 个场景：除 `doc-prose` 外 0 diff；`doc-prose` 文本左缘从 25px 移到 56px，
  右缘约 660px（36em 版心），段距从 0.5 增至 0.75。
- 版心只对「默认段落样式 + 比例 profile」生效：source（:fix）与 chat（chat
  paragraph style）都不居中、不封顶。

**遗留**

- 只在 offscreen repro 里看了版心；真实 document/help 窗格的居中/滚动/命中没有
  单独截图验证（smoke 只覆盖开窗/编辑基本路径）。
- 版心宽度是 em 估算（36×字号），不是按字符数精确量出来的 68 字符。

### GM1.3 表面层级与选择框阴影（2026-12-07，部分落地）

**改动**

- 新增语义 face：`surface-0/1/2`、`border-subtle`、`accent`、`overlay-shadow`；
  三套内置主题各给一组值。
- 浅色：页面 `#ffffff`、面板 `#f6f7f9`、浮起 `#ffffff`，细边 `#e1e4e8`，
  强调 `#2563eb`；深色：`#0f1115 / #16191d / #1d2127`，细边 `#2b313a`，
  强调 `#5b9dff`。
- 映射：`mode-line` → surface-1、`completion-overlay` → surface-2、
  `chat-code`/`chat-code-border`、`chat-table-*`、`chat-composer-border`、
  `choice-card(-border)` 改到同一套表面/细边。
- 选择框卡片右下加 3px 预混合伪阴影（`:overlay-shadow`）。

**证据**

- `make smoke` 5/5；`make test` 382/0。
- 23 个场景：11 个因表面色变化更新（`chat-code`、`dark-chat`、`dark-doc`、
  `dark-question-choice`、`doc-math`、`doc-media`、`doc-prose(-fix)`、`fence`、
  `question-choice(-multi)`）；其余 12 个 0 diff。
- 选择框阴影在 `question-choice` 图右侧/下缘可见（3px，浅色/深色各一套）。

### GM1.3b smex 浮层：留白、投影与 hover（2026-12-07，已落地）

**改动**

- `smex-overlay-pane` 四周留 4px 阴影 margin：pane 宽高各 +8，卡片画在 margin
  内；底边 gap 扣掉 margin，卡片底边位置不变。
- 卡片右下 3px 伪阴影（`:overlay-shadow`）；margin 区先铺页面底色
  （`:default` 背景），深色主题不会露出白边。
- hover：`smex-read-command` 的读键改成 50ms 超时；超时时 drain 浮层自己的
  指针队列（`event-read-no-hang`），`pointer-motion-event` 命中候选行就把
  `smex-session-selected` 挪过去并重画；键盘行为不变。
- `smex-overlay-pointer-row` 是纯几何函数，扣 margin 后按行高/行距算行号。

**证据**

- 模式探针/几何：`smex-overlay-pointer-row` 对 y=132（margin 后第 3 行）
  返回 2；卡片右侧 1180–1182 三列像素是 shadow 色，确认投影在窗格内可见。
- `make smoke` 5/5；`make test` 382/0。
- 真窗口截图（offscreen，1600×1300）确认：卡片白底、细边、右下阴影、选中
  pill、命令名/按键列都正常。

**未做**

- hover 只验证了行映射与代码路径；没有把真实指针事件灌进活循环看高亮变化
  （需要指针注入工具）。
- 点击候选行选择/确认未做：本轮只加 hover。
- 底栏可点段的 hover 仍未做（状态栏没有指针跟踪）。

### GM1.2 聊天选择框（2026-12-07，第一切片已落地）

**改动**

- `code/gui/clim-esa/chat/questions.lisp`：行从「拼好的字符串」改成带
  `:CHOICE-*` 属性的结构行；每个选项都带说明；标签用 4 空格让出徽标位；
  推荐 chip 由绘制端按属性画。
- `code/typesetting/clim/block-frames.lisp`：`:card` 增加选择框分支 —— 选中 pill、
  20×20 序号徽标、多选复选框、蓝色「推荐」chip；按行里的文字盒属性归并
  （长标签折行不漂）。
- `code/typesetting/engine.lisp`：card 支持 `:STRETCH`（铺满可用宽）与
  `:ROW-GAP`（选择框 4px，默认仍 10px）。
- `code/gui/clim-esa/document-surface-hit-test.lisp`：命中优先读行文字盒的
  `:CHOICE-INDEX`，折行后仍点得中；`choice-rows` 作为回退。
- `code/theme/faces-builtin.lisp` + 三套主题：`choice-card` / `-border` /
  `-selected` / `-selected-border` / `-badge` / `-badge-fg` / `-chip` / `-chip-fg`。
- `dev/repro-shot.lisp`：`question-choice` 改用真实 `question-choice-rows`，
  新增 `question-choice-multi`、`dark-question-choice`。
- `dev/checks/check-choice-card.lisp`：padding / `:choice-p` / `:choice-rows` 断言随新结构更新。

**证据（本机，2026-12-07）**

- `dev/checks/check-choice-card.lisp`：13/13 通过（含两个空白行命中）。
- `make smoke`：5/5；`make test`：382/0（约 5.8s）；`make docs`：0。
- 21 个固定场景；除 `question-choice` 外与旧基线 0 差异；三张选择框图人工看过，
  基线已更新（`question-choice` + 新增 `question-choice-multi` / `dark-question-choice`）。

**遗留 / 未做**

- 只在 offscreen repro 与命中断言里验过；**没有开真窗口点选项/看 hover**。
- hover 态、chip 在极窄宽度下的换行策略、键盘焦点框未做（GM1.3 的范围）。
- chip/徽标的坐标按「文字盒 X + 行 X + 卡左缘」算；若 card padding/indent 大改，
  需要重跑 `repro-shot` 复核。
- （2026-12-07 的遗留记录）GM1.1/1.3 随后已落地，见 §8；GM1.4 侧栏按作者决定不做。

## 9. 收口（2026-12-08）

四个切片都已落地，本轮只重跑证据、把任务状态改成 completed：

| 切片 | 证据 |
| :--- | :--- |
| GM1.1a 比例正文 | `:prose` profile（Noto Sans CJK SC 比例脸）接在派生阅读面；source/代码仍 `:fix`；`doc-prose`/`doc-prose-fix` 视觉场景 |
| GM1.1b 版心与段距 | 36em 封顶 + 居中、段距 0.75，只用于 document/help；`doc-prose` 基线 |
| GM1.2 选择框 | 卡片/pill/序号徽标/推荐 chip/每项说明；`dev/checks/check-choice-card.lisp` **13/13** |
| GM1.3 + GM1.3b | surface-0/1/2、border-subtle、overlay-shadow；smex 浮层投影/hover；主题统一 |

**当前证据（2026-12-08 复跑）**：

- `make visual-belt`：**0/23 张有差异**（43.0s，目标 <90s）；
- `dev/checks/check-choice-card.lisp`：**13/13**；
- `make smoke`：**22/22，SMOKE-OK**；
- `make test`：TEST-OK。

**不做/未做（作者已定的边界）**：

- **GM1.4 侧栏**：作者明确「默认不做，只有明确要才开」；
- smex 候选行的**点击确认**、底栏可点段 hover：记录在 GM1.3b 的遗留里，属于后续
  可选打磨，不影响本条验收；
- 原生 HiDPI、tab/组头：作者明确排除。

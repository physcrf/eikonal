# CL1 CLIM 机制回流：字体后端与公开 API

> 状态：`completed`（待效果确认；CL1.1/CL1.2/CL1.3 已落地；2026-12-22 立案）。
> 来源：作者 2026-12-22 问「eikonal 的显示组件是否应该都收进 eikonal.clim」
> 「现在有哪些组件应该收进 clim」；按 [clim-foundation.md](../clim-foundation.md) §1
> 与 [architecture.md](../architecture.md) §2.1 判据盘点后，结论是**没有整个显示系统
> 需要搬**，只把不懂 document 的 GUI 机制切片回 CLIM。
> 范围：把 eikonal 侧仍属于 CLIM 的字体家族解析/face 注册机制回收到 eikonal.clim 字体
> 扩展；把 eikonal GUI/math 直接使用的 CLIM 内部符号收敛为公开 API。theme、chooser、
> text-editing/print-items 只记录归属结论，本轮不搬。
> 不做：搬 `eikonal.typesetting(.clim)`、`eikonal.presentation`、`eikonal.display`、
> `eikonal.export`、`eikonal.sketch`、`eikonal.rich-text`/image/math、
> `eikonal.editor.base`/`eikonal.editor` 或 `eikonal.theme` 整体；不改字体/主题/选择器
> 的视觉与交互；不引入第二个窗口后端。
> 相关：[cjk-font.lisp](../../code/gui/clim-esa/base/cjk-font.lisp)、
> [ui-font.lisp](../../code/gui/clim-esa/base/ui-font.lisp)、
> [eikonal.clim fontconfig.lisp](../../../eikonal.clim/extensions/fonts/fontconfig.lisp)、
> [clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)、
> [gui.lisp](../../code/gui/clim-esa/gui.lisp)、
> [gui-commands.lisp](../../code/gui/clim-esa/gui-commands.lisp)、
> [formula-draw.lisp](../../code/math/formula-draw.lisp)、
> [l5-break.lisp](../../code/math/l5-break.lisp)、
> [check-fontconfig-face-cache.lisp](../../dev/probes/check-fontconfig-face-cache.lisp)、
> [check-font-fallback.lisp](../../dev/probes/check-font-fallback.lisp)。

## 0. 一句话

只回收「CLIM 机制、eikonal 策略」的东西：**fontconfig 家族解析与 FreeType face 注册**
回 eikonal.clim 字体扩展；eikonal GUI/math 对 CLIM 内部符号的依赖改成 CLIM 公开 API。
主题、悬浮选择器（chooser）和通用编辑库不属于这一轮搬运对象。

## 1. 现状（2026-12-22）

### 1.1 边界已经成立，不需要推翻

- `eikonal.clim` 的 `.asd` 不依赖任何 eikonal domain 系统；依赖方向只有
  eikonal → eikonal.clim。搬整个显示系统会形成反向依赖或把 document 一起拖进 CLIM。
- `eikonal.clim` 已经拥有 presentation 实现、output record/replay、damage/repaint、
  decoration、projection 生命周期、focus API、layout protocol、gadget、ESA、SDL3。
- 见 [clim-foundation.md](../clim-foundation.md) §1 与
  [clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md) §2.5。

### 1.2 仍留在 eikonal 的 CLIM 字体机制

[cjk-font.lisp](../../code/gui/clim-esa/base/cjk-font.lisp) 目前同时装有机制和应用策略：

- `%fontconfig-face-query` / `%fontconfig-face`：跑 `fc-match -f` 取
  `(path, index)`，并带内存/落盘缓存。CLIM 已有
  `eikonal.clim.truetype:find-fontconfig-font`，但那条只取 path、不带 index 和缓存；
  文件里的注释也明确说这是「另一条查询」。
- `%register-body-face` / `%unregister-body-face` / `%install-font-family` /
  `%uninstall-font-family`：把 family + face 写进
  `eikonal.clim.truetype:*freetype-families/faces*`，并按
  `:bold`/`:italic`/`:bold-italic` 多键写法补齐映射。
- `font-profile` / `define-font-profile`：profile 名、family、fallback 链、度量档、
  `manual` 标记与 `*style-epoch*`。这里一部分是 CLIM 字体配置机制，一部分是 eikonal
  的 `:fix` / `:chat` / `:ui` / `:prose` 应用策略。
- [ui-font.lisp](../../code/gui/clim-esa/base/ui-font.lisp) 复用同一套 `fc-match`
  path+index 解析和 profile 注册；[appearance-fonts.lisp](../../code/gui/clim-esa/base/appearance-fonts.lisp)
  则保存 fontconfig 族名的应用设置。

CLIM 侧已经拥有 FreeType font/face、逐字回退链和 `find-fontconfig-font` 的基础设施；
缺的是**带 index 的解析与 family→face 安装/卸载**这一层，而它现在长在 eikonal 里。

### 1.3 仍直接吃 CLIM 内部符号的 GUI/math

- 重画/输出历史：[gui.lisp](../../code/gui/clim-esa/gui.lisp) 直接使用
  `eikonal.clim.internals::stream-clear-output-history`、
  `updating-record`、`with-output-to-parent-record`、
  `stream-pop-dirty-region`、`pane-display-function`；
  [gui-commands.lisp](../../code/gui/clim-esa/gui-commands.lisp) 直接读写
  `eikonal.clim::pane-needs-redisplay`。
- 高亮/事件：[ai-status-bar.lisp](../../code/gui/clim-esa/ai-status-bar.lisp)、
  [gui-events.lisp](../../code/gui/clim-esa/gui-events.lisp) 还在用
  `frame-highlited-presentation`、`top-level-sheet-pane` 等内部包符号。
- 数学绘制：[formula-draw.lisp](../../code/math/formula-draw.lisp) 2 处
  `with-sheet-medium`；[l5-break.lisp](../../code/math/l5-break.lisp) 直接
  `setf medium-clipping-region`。CLIM 已有 `with-drawing-clip` /
  `call-with-drawing-clip`；[clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)
  §2.5 已把这两处标成待迁移。

这些不是「组件搬进去」，而是**责任本来就在 CLIM，eikonal 应只调用公开 API**。

### 1.4 不搬的归属结论

- **theme**：[eikonal.theme.asd](../../code/theme/eikonal.theme.asd) 只依赖
  `eikonal.clim` + `asdf`，但命名 face、`custom-theme-set-variables`、主题 load-path
  和 appearance hook 是应用策略，不是 CLIM 机制；要搬得先拆出通用 face/theme 核心，
  本轮不做。CLIM 自己的组件视觉主题令牌与现代化另见
  [CL3-modern-widget-visuals.md](CL3-modern-widget-visuals.md)，不改变本归属结论。
- **选择器/选择框**：CLIM 侧已有标准组件 `list-pane`、`option-pane`、`radio-box`、
  `check-box`、`menu-button-pane`，以及 `menu-choose` / `accepting-values`；
  eikonal 现在使用的是自己实现的非阻塞浮层
  [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp) +
  [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp) +
  [ask-pane](../../code/gui/clim-esa/gui-layout.lisp)，它依赖
  `eikonal.focus` 的 list cursor/picker、eikonal.theme 和 rich-text，属于应用 UI。
  标准 CLIM 的 `menu-choose`/`accepting-values` 已在
  [ai-status-bar.lisp](../../code/gui/clim-esa/ai-status-bar.lisp)、
  [buffer-switch.lisp](../../code/gui/clim-esa/buffer-switch.lisp)、
  [math/input-mode.lisp](../../code/math/input-mode.lisp) 等处使用。结论：**标准选择
  组件已经在 CLIM；eikonal 的自绘非阻塞选择框不是 CLIM 组件，整块不搬**。只有将来
  把 `focus` 的 list cursor/picker 抽成通用协议后，才重新评估「通用 overlay 宿主」
  是否回 CLIM。多层级选择框的 eikonal 侧设计见
  [MC1-multilevel-chooser.md](MC1-multilevel-chooser.md)，它不改变本归属结论。
- **text-editing / print-items**：通用编辑/打印协议，CLIM 自己不使用（Drei 已删），
  不是 GUI 机制，留在 eikonal；搬进去只会给 CLIM 增加无消费者依赖。

## 2. 目标与非目标

目标：

- CL1.1 将 fontconfig 家族解析（path+index）和 FreeType family→face 注册/卸载机制
  收进 `eikonal.clim` 字体扩展；eikonal 只保留字体选择、profile 名字、appearance
  设置与缓存目录策略。
- CL1.2 为 eikonal 需要的重画/输出历史能力提供 CLIM 公开 API；eikonal GUI 不再直接
  引用 `eikonal.clim(.internals)::` 内部符号（测试探针可按约定单独记录）。
- CL1.3 eikonal.math 的裁剪迁移到 CLIM 公开绘图 API，消除
  `with-sheet-medium` / 直接 `setf medium-clipping-region`。
- 字体回退、字号、face 映射与视觉效果不变；CLIM 侧新增的机制有独立测试，eikonal
  原有字体/CLIM 探针继续通过。

非目标：

- 不把任何完整内容系统或应用系统搬进 eikonal.clim。
- 不搬 `eikonal.theme`、`chooser-pane`、`ask-pane`、`detail-pane`、text-editing/
  print-items。
- 不改字体默认值、主题配色、选择器交互、焦点协议或文档模型。
- 不把 CLIM 内部包整体导出；只提供窄的公开入口。

## 3. 边界与不变量

### 3.1 CL1.1 字体边界

- **CLIM 拥有机制**：给定 fontconfig 查询取 `(path, index)`（含必需的缓存钩子/可配置
  缓存）；给定 family 安装/卸载 `:roman` / `:bold` / `:italic` / `:bold-italic`
  四种 face 映射到 CLIM 的 FreeType family 表；保留既有 fallback 注册语义。
- **eikonal 拥有策略**：Inter / Noto / DejaVu 等默认族名与文件路径、`:fix`/`:ui`/
  `:chat`/`:prose` profile 的名字与度量、appearance 设置、状态目录下缓存文件的位置。
- CLIM 不得依赖 `editor-state-directory`、`eikonal.appearance` 或任何 eikonal 包；
  落盘缓存由 eikonal 传入目录/回调，或留在 eikonal，CLIM 只保留内存缓存。
- 不破坏“同一查询只 fork 一次”的目标和既有的缓存失效规则（路径 probe、换字体重查）。

### 3.2 CL1.2 公开 API 边界

- 不把 `eikonal.clim.internals` 整包导出；为下列用途增加窄的公开 accessor/函数：
  pane 是否需要重画、输出历史清理、当前 updating record、父 record 录制、
  dirty region 消费、pane display function、frame 高亮 presentation、顶层 sheet 谓词。
- 公开 API 用 CLIM 术语命名并写清生命周期/线程归属；eikonal 只消费它们，不再依赖
  内部符号。若某项无法给出干净 API，先在任务记录里列例外，不为凑数字硬包。

### 3.3 CL1.3 数学裁剪边界

- 用 CLIM 的 `with-drawing-clip` / `call-with-drawing-clip` 等公开能力替换
  `with-sheet-medium` 和直接写 `medium-clipping-region`；不得重新引入内部 symbol。
- 公式/断行的度量、裁剪与现有像素结果不变。

## 4. 切片与验收（默认一次一个）

### CL1.1 字体解析与 face 注册回 CLIM（先做）

- 从 [cjk-font.lisp](../../code/gui/clim-esa/base/cjk-font.lisp) 提取 CLIM 机制到
  eikonal.clim 的 `extensions/fonts/`（系统名/包名定案时再写进 eikonal.clim）；
  eikonal 保留应用侧配置，必要时把落盘缓存路径作为参数传入。
- 验收：`eikonal.clim` 有自己的字体解析/face 注册测试；CLIM 不依赖 eikonal；
  `eikonal` 的 [check-fontconfig-face-cache.lisp](../../dev/probes/check-fontconfig-face-cache.lisp)、
  [check-font-fallback.lisp](../../dev/probes/check-font-fallback.lisp)、
  [check-font-mapping-refresh.lisp](../../dev/probes/check-font-mapping-refresh.lisp)、
  [check-font-scopes.lisp](../../dev/probes/check-font-scopes.lisp) 通过；字体映射与
  现有 fallback 语义不变。
- 改 eikonal.clim 后按 [clim-foundation.md](../clim-foundation.md) §2 更新
  `dev/deps.sexp` 锁点并跑最小冒烟。

### CL1.2 CLIM 公开 API 化（可并行后做）

- 在 eikonal.clim 增加 CL1.2 列的窄公开 API；逐一替换
  [gui.lisp](../../code/gui/clim-esa/gui.lisp)、
  [gui-commands.lisp](../../code/gui/clim-esa/gui-commands.lisp)、
  [ai-status-bar.lisp](../../code/gui/clim-esa/ai-status-bar.lisp)、
  [gui-events.lisp](../../code/gui/clim-esa/gui-events.lisp) 等处的内部符号引用。
- 验收：`rg 'eikonal\.clim(\.internals)?::' code --glob '*.lisp'` 只剩任务记录中的
  例外/测试探针；`eikonal.clim/test`、eikonal `make test`、`make smoke` 以及相关
  重画/高亮/事件探针通过；[clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)
  §2.5 同步更新。

### CL1.3 数学裁剪公开 API 化（可后做）

- 替换 [formula-draw.lisp](../../code/math/formula-draw.lisp) 的 2 处
  `with-sheet-medium` 与 [l5-break.lisp](../../code/math/l5-break.lisp) 的
  `medium-clipping-region` setf。
- 验收：数学裁剪/断行相关探针与导出像素对比不变；CLIM 内部符号扫描无新增。

### 待作者确认的归属项（不默认开工）

- theme：只有明确要做通用 named-face/theme 核心时才拆写；否则保持现状。
- chooser：CLIM 标准组件已在，eikonal 的非阻塞选择框依赖 `eikonal.focus`；只有先
  抽出通用 list cursor/picker 协议并确认第二个消费者后，才立项评估通用 overlay
  宿主回流。

## 5. 记录

- 2026-12-22：立案为 `design`；只做归属盘点，未改生产代码。结论是整系统级候选为
  零，明确切片为 fontconfig/FreeType 家族机制与 CLIM 内部 API 公开化；theme、
  chooser、text-editing/print-items 记录为不搬/待确认。
- 2026-12-22：CL1.3 落地。`formula-draw.lisp` 的两处 `with-sheet-medium` 改为
  公开 `eikonal.clim:with-drawing-options` 做平移、`eikonal.clim:sheet-medium`
  取当前 medium；`l5-break.lisp` 的 `medium-clipping-region` 直接 setf 改为
  `eikonal.clim:with-drawing-clip`（`:intersect nil` 保持原替换语义）。数学代码
  不再出现 `with-sheet-medium`/`medium-clipping-region`。验证：
  `check-optimal-break`、`check-formula-retained-translation` 3/3、
  `check-math-render-gui` 4/4、`check-formula-surface-move` 19/19、
  `check-math-big-delimiters` 4/4、`check-mathcal-cm-outline` 22/22、
  `check-clipping-slot` 3/3、`check-math-svg-export` 3/3、`make test`（388，
  0 失败）与 `make smoke` 通过。同步更新 eikonal.clim 的
  [`../../../eikonal.clim/documentation/clim-capabilities.md`](../../../eikonal.clim/documentation/clim-capabilities.md)
  §2.5。CL1.1/CL1.2 仍未开工。
- 2026-12-22：CL1.1 落地。fontconfig 带 index 查询（内存缓存、路径失效重查、
  写钩子）、缓存快照/恢复/清理、FreeType face 注册/卸载与 family 四 face 安装/卸载
  机制移入 `eikonal.clim.extensions/fonts/`（`find-fontconfig-face`、
  `*fontconfig-face-cache*`、`*fontconfig-face-cache-write-hook*`、
  `fontconfig-face-cache-entries/store`、`clear-fontconfig-face-cache`、
  `register-font-face`/`unregister-font-face`、`install/uninstall-font-family`）。
  eikonal `cjk-font.lisp` 只保留默认族/路径/profile、状态目录文件与写钩子接线，
  旧 `%fontconfig-face`/`%register-body-face`/`%install-font-family` 名字保留为
  薄包装；`fontconfig-face-cache` 探针仍通过。CLIM 新增 `tests/fonts.lisp`
  （缓存存取、写钩子、face 注册、安装与无斜体回退），`eikonal.clim/test`
  2258/2258 通过。eikonal 侧 `check-fontconfig-face-cache` 4/4、
  `check-font-fallback` 9/9、`check-font-mapping-refresh` 7/7、
  `check-font-scopes` 28/28。`dev/deps.sexp` 的 eikonal.clim pin 待这批改动
  提交后按规则更新；CL1.2 仍未开工。
- 2026-12-22：CL1.2 落地。`eikonal.clim` 新增窄公开口：
  `clear-output-history`、`stream-updating-record`（含 setf）、
  `with-output-to-record`、`pop-output-dirty-region`、
  `call-pane-display-function`、`frame-highlighted-presentation`（含 setf）、
  `top-level-sheet-p`；`pane-needs-redisplay` 本来已公开，改用单冒号。
  eikonal 的 `gui.lisp`、`gui-commands.lisp`、`document-surface-paint.lisp`、
  `ai-status-bar.lisp`、`gui-events.lisp` 不再直接引用这些内部符号；事件方法改
  特化到公开的 `eikonal.clim.extensions:top-level-sheet-mixin`。验证：
  `check-info-bar-caret-line` 4/4、`check-info-bar-percent` 4/4、
  `check-topbar-hover` 4/4、`check-topbar-hover-repaint` 5/5、
  `check-overlay-damage-repaint` 6/6、`check-refresh-clip-whole-pane` 4/4、
  `check-os-focus` 17/17、`check-event-queue` 3/3、`eikonal.clim/test`
  2258/2258、`make test`（388，0 失败）与 `make smoke` 通过。`rg
  'eikonal\.clim(\.internals)?::' code --glob '*.lisp'` 的剩余引用按例外记录：
  `formula-draw.lisp` 的 `defrecord-predicate`/`transform-positions`（数学输出记录
  内部设施，未在本次公开口清单内）；`chat-status-render.lisp` 取 draw-text 记录
  的 `string` 槽做布局 dump（调试路径）；`code/eikon/tests/check-eikon-mode.lisp`
  的按键修饰符常量与 gesture 匹配函数（测试探针）。`eikonal.clim` 的这批公开口
  与 `dev/deps.sexp` pin 同样待提交后更新。CL1 另两个待确认归属项（theme、
  chooser 回流）保持不开工。

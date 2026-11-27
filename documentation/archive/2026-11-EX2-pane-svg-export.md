# EX2 · 窗格视图 SVG 导出（所见即所得）

> 状态：**completed**（2026-11-27 最小命令落地；2026-11-28 EX3 收口后归档）。
> 目标：给编辑器加一条命令，把**编辑面板当前显示的那一份 layout** 原样写成 SVG
> ——尺寸等于窗格可视区、断行与位置来自窗格自己缓存的 layout，用于与窗口逐像素
> 对比（prime 形态、公式位置、字重）。
> 非目标：不做截图（不抓窗口像素）；不导出光标/选区/焦点框/presentation 高亮；
> 不改 EX1 的「按 A4 重排」那条路（那条是排版导出，不是所见即所得）。

## 0. 一句话

EX1 的 SVG 导出是「document 按 A4 重新排版后出图」；本任务要的是「窗格已经排好
的那份 layout 直接出图」。两者共用同一个 SVG 后端，区别只在 layout 与页面尺寸从
哪来。

## 1. 背景与现状（2026-11-27 核实）

1. `eikonal.editor` **不依赖** `eikonal.export`（全仓 0 处引用），编辑器里没有任何
   导出命令；本轮 SVG/PNG 全部来自脚本调用 `eikonal.export:export-document`。
2. 窗格缓存着自己的 layout：`document-surface-layout (pane)`
   （`code/gui/clim-esa/document-surface-layout.lisp:193`，document 身份 / revision /
   宽度 / 注解指纹不变就复用）。也就是说"窗格显示的内容"是可取的，不必重排。
3. SVG 后端入口 `eikonal.export::svg-for-page (page)` 只吃一个 `page` 结构
   （`:width` `:height` `:margins` `:layout` `:y0` `:y1` `:document`）与 background；
   它自己建字体解析端口、写 `<svg viewBox>`、逐盒绘制。给一个"窗格页"就能直接用。
4. 字体重建：`svg.lisp` 的 `*svg-font-port*` 由 `svg-for-page` 内部创建并释放；
   文字按 TTF 轮廓写成 `<path>`（EX1 之后补的能力），因此 SVG 与窗口的字形同源。
5. 现状偏差（EX1 的按页导出）：断行按 A4 正文栏（483pt）而非窗格宽度，所以与窗口
   不是同一份断行；超宽 display（layout 803.9pt）会被页面右缘裁掉。本任务不做这两
   件事，只是让"窗格那份"也能出图。

## 2. 设计

### 2.1 命令

- `M-x export-pane-svg`：把当前窗格的视图导出成 SVG。
  - 默认路径：同目录 `<basename>-pane.svg`（已存在则加序号，不覆盖）；
  - `C-u`：先读路径（`mini` 输入，默认同上）；
  - 成功后 `mini` 提示写出的路径与尺寸（`宽×高 px`），失败给条件文本，不静默。
- 依赖懒加载：命令体内 `(asdf:load-system "eikonal.export")`；加载失败（例如
  `eikonal.export` 未安装）给一条明确消息，**不**把 `eikonal.export` 加进
  `eikonal.editor.asd` 的 `:depends-on`（保持编辑器启动不背导出栈）。
- 命令元数据：`:safety :write :approval :never :agent-callable :yes`
  （与 `page-set-node` / `save-buffer` 同级）。

### 2.2 取 layout 与页面几何

```lisp
;; 实际实现（document-export-commands.lisp）：主窗格 + 窗格坐标。
(let* ((pane (document-surface-pane-of-frame frame))   ; 不是焦点窗格
       (session (document-surface-session pane))
       (layout (document-surface-layout pane))
       (scroll (min (base:view-state-scroll (base:session-view-state session))
                    (document-surface-scroll-limit pane)))
       (width  (round (bounding-rectangle-width pane)))
       (height (document-surface-view-height pane))
       (inset  +document-surface-inset+)
       (page (eikonal.export:make-page
              :index 1 :width width :height height
              ;; layout 画在 (inset, inset)；左右上下各留 inset 才能与窗格同坐标
              :margins (list inset 0 0 inset)
              :layout layout
              :y0 scroll
              :y1 (+ scroll (- height inset))
              :document (base:session-document session))))
  (eikonal.export:render-page-svg page pathname
                                 :base-text-style (medium-text-style pane)
                                 :text-as-paths t))
```

要点：

1. `y0/y1` 用窗格的滚动位置换算，导出"当前可见区"而不是整份 layout（整份 layout
   可能高 20 800pt）。
2. `:margins` 不能全 0：layout 的 (0,0) 在窗格里的位置是 `(inset, inset - scroll)`；
   上下左右都不留 inset 会让内容左移 12px（实现时已改）。
3. `document-surface-layout` 的缓存键本来就含宽度，重新调用即会在 resize 后重排；
   不需要额外的“强制重排”开关。

### 2.3 明确不做

- 光标、选区、焦点框、presentation 高亮：它们是**绘制装饰**，不在 layout 里。要
  它们就得抓窗口像素或用 recording stream 重画一遍窗格，另开任务。
- 滚动条、行号、边栏：同上，属于窗格 UI。

## 3. 出口判据

1. **可用性**：打开 `quapi.eikon` 的窗格里 `M-x export-pane-svg` 成功，`mini` 报出
   路径与尺寸；`eikonal.export` 未安装时给明确失败消息而不是 Lisp 栈。
2. **同一份 layout**：导出的 SVG 的断行与窗格逐个段落一致（抽 3 段用像素行投影
   比对：每行的墨迹起止 x 与窗格截图一致，容差 1px）。窗格 resize 后导出前会重排
   （`layout` 宽度 == 窗格内容宽）。
3. **尺寸**：`viewBox` 等于窗格可视区（`宽×高` pt），位图回栅格后像素等于窗格像素
   （`scale = dpi/72`）。
4. **与窗口一致**：同一视图的 SVG 回栅格 vs 窗格截图，墨量比在 0.95–1.05，最佳
   重合位移为 (0, 0)（本轮 EX1 的对比方法，脚本见
   `paper13/draft/quapi/_export/compare-*.png` 的生成过程）。
5. **不泄漏**：命令结束时释放临时设备（`device-end`）与字体端口；连续导出 20 次
   不增长 `*raster-device-counter*` 之外的资源。
6. **门禁**：新命令进 `command-argument-types` / `documentation-coverage` 审计；
   `dev/audits` 加一条 `export-pane-svg` 检查（无窗口环境用 fake pane 或跳过并
   显式标注 `@@@ 跳过`）。

## 4. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/gui/clim-esa/document-export-commands.lisp` | 新建：命令 + layout/几何换算 |
| `code/gui/clim-esa/eikonal.editor.asd` | 加组件（**不加** `eikonal.export` 依赖） |
| `dev/audits/check-export-pane-svg.lisp` | 待建：§3.2/§3.3 的可自动化部分 |
| `documentation/tasks/2026-11-EX2-pane-svg-export.md` | 本文件 |
| 另仓 | `eikonal.export` `b61bb65`、`eikonal.clim` `ebe5dc5`（命令能用的前提） |

只 `git add` 这四个文件。

## 5. 风险与遗留

- **窗格 layout 的复用条件**：`document-surface-layout` 在宽度/revision 不变时复用；
  导出要在"重排完成之后"取，否则拿到上一版断行。§2.2 第 3 条是硬要求。
- **滚动位置的负坐标**：`y0` 可能为负（顶部 inset 之外），SVG 后端按 `clip-y0/y1`
  裁，不依赖坐标非负；需在验收时覆盖"滚到中部"的用例。
- **超宽 display**：本任务不做缩放；窗格里它本来就溢出（GUI 也不裁），
  导出同样溢出到窗格外，属预期。
- **prime 参数仍在调整**：`eikonal.math` 的 `*prime-size-factor*` 1.30 /
  `*prime-drop*` 330 是 2026-11-27 的中间值（实测 0.77 x-height），用户尚未最终
  确认；本任务的对比正好用于验收它。

## 6. 结果（2026-11-27，最小可用版）

### 6.1 落地

- `code/gui/clim-esa/document-export-commands.lisp`：`export-pane-svg-file` +
  `M-x export-pane-svg`；主编辑窗格、窗格缓存的 layout、页面几何、写文件、重名
  加序号。`eikonal.export` 懒加载（FIND-SYMBOL，读取期不出现导出包前缀）。
- `code/gui/clim-esa/eikonal.editor.asd`：`/editing` 加一个组件。
- eikonal 仓 `3d4edf6c`；配套修复：`eikonal.clim` `ebe5dc5`（raster medium 的
  `stream-string-width` 取错 TEXT-SIZE 值）、`eikonal.export` `b61bb65`（SVG 无
  style 文字、freetype 字体族、逐字 offsets、`:text-as-paths`）。

### 6.2 验收（真实窗口，quapi.eikon）

- 命令导出 `quapi-pane-7.svg`：1009×842pt，2087 条 `path`/527 条 `text`（公式
  走轮廓，CFF 正文走 `<text>` + 同家族）；无内联对象失败注释。
- SVG 回栅格 1009×842；与窗口截图裁剪（x=393, y=0）比：**mean 10.59、
  墨量比 0.985、最佳位移 (0,0)**。满足 §3.4 的 0.95–1.05 / (0,0)。
- 断行与窗口一致（侧边对比）；公式内部间距仍略宽（公式 draw-text record 用字体
  advance，不走 layout offsets）。

### 6.3 遗留

- `C-u` 先问路径未做（当前只有默认文件名 + 自动加序号）。
- §3.5 的 20 次连续导出/设备计数未写成审计。
- §3.6 的 `check-export-pane-svg` 审计未加。
- 公式内部字距：需要把 draw-text record 的 origin 也按 TeX 盒位置对齐（或让
  formula-draw 在导出时给出逐字位置）。
- CFF 正文仍是 `<text>`（Noto Sans Mono CJK SC 等），不是轮廓；如需完全矢量，
  要给 FreeType 加 outline 提取。

上述五条已排进 [2026-11-EX3-pane-svg-parity.md](2026-11-EX3-pane-svg-parity.md)（EX3.0–EX3.4），
EX2 保持 in-progress 直到 EX3 的公式 bbox / CFF 轮廓 / 资源审计达标。

### 6.4 EX3 收口（2026-11-28）

EX3 完成后 EX2 的五条遗留全部有交代：

- `C-u`：`export-pane-svg-file` 加 `:pathname`；命令读
  `eikonal.esclados.command-processor:*current-numeric-argument*`，前缀存在时用
  `accept` 读路径，默认名仍不覆盖。显式路径在真实窗口验证（写出
  `custom-pane.svg`，1120×846）。
- 20 次连续导出：`*raster-device-live-counter*` 每次回 0；导出测试里固化为
  76 项中的 2 项，审计里再跑 20 次。
- `check-export-pane-svg`：31 项，`--only` 1/1 绿；不进日常 8 条。
- 公式字距：`formula-draw` 本来就是一次 `draw-text*` 一个字；SVG 走
  `draw-text` record 的 origin，三个固定公式（上下标/积分/分式）都是逐字
  `<g>` + `<path>`，无 `<text>`、无失败注释。
- CFF 正文：`font-glyph-outline`（freetype + zpb 两方法）落地；Noto CJK 正文
  现在全部 `<path>`，CJK 样例 0 个 `<text>`、7 条 path、无空 path。
- 真实窗格（2026-11-28，sample.eikon 1120×846）：`compare-pane-svg.py`
  `mean=0.1441 ink_ratio=0.9706 best_shift=(0,0)`（`--scale 0.75` 后 1:1），
  满足 §3.4 的 0.95–1.05/(0,0)。

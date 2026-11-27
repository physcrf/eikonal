# EX1 · eikonal.export 输出层（PNG / SVG / LaTeX）

> 状态：**design**（2026-11-27 规划；未开工）。
> 目标：在独立的 `eikonal.export` 仓库里，把 eikonal 已排版的页面/文档输出成
> **PNG、SVG、LaTeX** 三种格式；页面几何来自 `eikonal.typesetting`，光栅/绘制
> 来自 `eikonal.clim`，格式编码不回流到 CLIM。
> 非目标：PDF、JPEG/WebP、HTML；不跑 TeX 引擎；不做字体子集；不做块级分页
> 规则（只做行分页）；不做文档编辑 UI。

## 0. 一句话

`eikonal.export` 只做“**已排版内容 → 文件**”：PNG 走 CLIM 光栅设备，SVG 走矢量
painter，LaTeX 复用现有的语义投影器；三者共用同一份 layout，不重新排版外观。

## 1. 背景与现状（2026-11-27 核实）

1. `eikonal.export` 是空仓库（无提交、无工作树文件）。
2. `eikonal.clim`（CD1，已合并 `ca6f264`）提供：
   - `device` 协议与 `make-raster-device`：逻辑尺寸/scale/背景/alpha、物理像素
     读写、`device-end` 快照；
   - 文字仿射、dash/cap/join、medium 级裁剪、字体回退链；
   - `eikonal.clim.bitmaps` 的 PNG/JPEG/TIFF/GIF 写出（`climi::write-bitmap-file`，
     目前是内部 API；**没有 WebP**）。
3. `eikonal.typesetting` 提供：
   - `typeset-document (document metrics &key width …)`：按宽度排版，产出 layout；
   - `paginate (layout page-height)` 与 `page-*`：按页高切行（不拆行，超高行独占一页）；
   - `paint-box` / `paint-block-frame` 绘制协议；CLIM 实现目前在 GUI 侧的
     `eikonal.editor.base`（`paint-typeset-layout`、`clim-metrics`）。
4. LaTeX 现状：
   - `eikonal.latex`：`.tex` ↔ `.eikon` 的**无损页面格式桥**（raw block 往返），
     不含 TeX 引擎/语义编号；未知元素默认报错。它适合 TeX 来源页面的回写，
     **不作为本任务的依赖**。
   - `eikonal.eikon` 的 `export-latex.lisp`：原生 document/book → 带编号/引用/
     图题/bib 的 `.tex`（`eikon-export-latex`），以及跑 XeLaTeX 的
     `eikon-export-pdf`（本任务不使用）。
5. 没有 PDF 写出器；`eikonal.pdf` 是 poppler/mupdf 的查看器。

## 2. 范围

| 格式 | 本次 | 说明 |
| :--- | :--- | :--- |
| PNG | ✅ | 单页/多页，1×/2×/3×，白底或透明底 |
| SVG | ✅ | 页面矢量输出；矩形/线/多边形/图片/文字 run |
| LaTeX | ✅ | document/book → `.tex`；只写文件，不编译 |
| PDF | ❌ | 留给后续任务；本任务不跑 XeLaTeX/rsvg |
| JPEG/WebP/HTML | ❌ | 本任务不考虑 |

## 3. 分层与依赖

```text
eikonal.export
  ├─ eikonal.export            ; 页面模型、编排、PNG/SVG 后端
  │    依赖：eikonal（document、typesetting）、eikonal.clim（device、bitmaps）
  └─ eikonal.export/latex      ; LaTeX 后端（语义投影）
       依赖：eikonal.document、eikonal.math、eikonal.image（不含 GUI/TeX 引擎）
```

- **不依赖 `eikonal.latex`**：TeX 来源页面的 `.tex` 回写仍由 `eikonal.latex`
  自己的命令负责，不属于本输出层。
- **核心不依赖 `eikonal.editor`/`eikonal.eikon`**：避免 PNG/SVG 导出背上 GUI。
- 共享绘制代码：把 GUI 的 `paint-typeset-layout` 与 `clim-metrics` 下沉为
  `eikonal.typesetting.clim`（见 EX1.1），GUI 与 export 都用它；painter 协议仍由
  `eikonal.typesetting` 定义，`eikonal.typesetting` 不引入 CLIM。

## 4. 工作包

| # | 工作包 | 内容 | 验收 |
| :-- | :--- | :--- | :--- |
| EX1.0 | 设计/API | 本文档；页面模型、格式后端协议、错误条件 | 评审通过 |
| EX1.1 | painter/metrics 下沉 | 把 `paint-typeset-layout`、`clim-metrics`、行内对象绘制从 `eikonal.editor.base` 抽到 `eikonal.typesetting.clim`（新系统，CLIM 依赖集中在此）；GUI 改为调用 | GUI quick/full 绿；文档窗口/聊天外观不变；无重复 painter |
| EX1.2 | PNG | 页面模型（A4/边距/scale/dpi）；`typeset-document` + `paginate`；CLIM painter → `make-raster-device`；PNG 写出；单页 → 多页 | 页尺寸/像素尺寸正确；与 GUI 同页逐点对比（容差）；每原语 golden；A4@2× 单页时间预算 |
| EX1.3 | SVG | 矢量 painter：`paint-box` 的 SVG 实现；坐标 y 翻转；文字 run → `<text>`（第一版，明确字体依赖）；图片 → `<image>`/嵌入；多页 | SVG 可被 `rsvg-convert` 回栅格；与 PNG 同页容差对比；XML 结构断言 |
| EX1.4 | LaTeX | 把 `eikonal.eikon/export-latex.lisp` 的语义导出搬到 `eikonal.export/latex`（命令壳留在 `eikonal.eikon`，调用 export）；不跑 TeX | 现有 XR1 导出测试迁入/通过；编号/引用/图题/bib 输出正确；`eikonal.latex` 不进入依赖 |
| EX1.5 | 收口 | 能力文档、审计脚本、示例、归档 | 审计/门禁全绿；文档与示例可跑 |

## 5. API 草案

```lisp
;;; 页面模型
(defstruct page
  (index 0)
  (width 595) (height 842)      ; pt（A4）
  (margins '(56 56 56 56))      ; 上 右 下 左，pt
  (layout nil)                  ; eikonal.typesetting layout
  (y0 0) (y1 0))                ; 本页在 layout 里的纵向范围

;;; 单页 / 多页
(export-page document pathname
             :page 1
             :format :png            ; :png | :svg
             :scale 2                ; PNG: 设备 scale；SVG: 几何缩放
             :page-size :a4
             :margins '(56 56 56 56)
             :background :white)     ; :transparent 也行

(export-document document directory
                 :format :png
                 :pages :all
                 :basename "page"
                 :scale 2)

;;; LaTeX（语义投影；不编译）
(export-document document directory :format :latex :basename "book")

;;; 后端协议（内部）
(defgeneric export-page-to-backend (backend page document pathname &key))
```

错误条件：`export-error`、`export-unsupported-format`、`export-page-range-error`、
`export-latex-error`。路径与命名约定在 EX1.2 定稿。

## 6. 页面与分页约定

- 页面尺寸用 **pt**（A4 = 595×842），边距默认 56pt；内容宽 = 页宽 − 左右边距。
- 先 `typeset-document`（宽度取内容宽）再 `paginate`（页高取内容高）；只做行分页，
  块级分页/孤行寡行规则不在本任务。
- PNG：`device scale = dpi/72`，默认 dpi 96（PX = pt × dpi/72）；透明背景用
  `+transparent-ink+` 或设备 alpha。
- SVG：用户坐标 = pt，y 轴翻转到 SVG 的 y-down；页面尺寸写 `width`/`height` +
  `viewBox`。
- 多页文件名：`<basename>-<page>.png|svg`；`page` 从 1 开始，补零宽度在 EX1.2 定。
- 每页绘制时把 layout 的 `y0` 平移到页顶，并裁剪到内容框；页面外围留边距白底。

## 7. 验收矩阵

| 场景 | 通过标准 |
| :--- | :--- |
| 单页 PNG | 像素尺寸 = 页 pt × dpi/72；非空；背景/透明正确 |
| 与 GUI 一致 | 同页窗口帧 vs PNG，采样点平均差在 CD1 的容差内（mean<20、85% 点 ≤60） |
| 多页 | 页数 = `paginate` 页数；页边界不串内容；末页空白符合预期 |
| 每原语 golden | 矩形/线/dash/文字/图片各一张固定容差 golden |
| SVG | XML 合法；`rsvg-convert` 回栅格后与 PNG 同页容差对比；文字可选中（第一版 `<text>`） |
| LaTeX | 现有导出测试（编号/引用/图题/bib）迁入后全绿；`;` 不出现在 `.tex`；不调用 TeX |
| 依赖 | `eikonal.export` 的基础系统不加载 editor/eikon/latex；`eikonal.latex` 不在 asd 依赖里 |
| 性能 | A4@2× 单页 PNG ≤ 500ms（先测，再按实测调）；多页线性 |

## 8. 风险与回退

1. **painter 下沉影响 GUI**：`paint-typeset-layout`/`clim-metrics` 行为必须逐字不变；
   用现有 GUI/quick/full 门禁兜底，必要时先复制到新系统、GUI 再切换调用。
2. **SVG 文字依赖查看端字体**：第一版用 `<text>`，字体不嵌入；CJK/特殊符号在
   查看端缺字体时会变。后续可只对 zpb 字体做轮廓化（FreeType 面需扩展绑定）。
3. **LaTeX 归属**：搬运 `export-latex.lisp` 会动 `eikonal.eikon`；保留命令壳并
   保持现有测试，必要时退回“export 提供薄封装、实现留在 eikonal.eikon”。
4. **页面单位/字体度量**：pt ↔ device px 的换算要用实测校准；CLIM 的 text-style
   在 scale 下的度量需在 EX1.2 先做 spike。
5. **图片/公式的绘制**：行内对象目前由 GUI painter 特化；下沉后要保证图片、
   公式、presentation 的路径只有一条。

## 9. 开放问题

1. SVG 第一版文字：`<text>`（可选中、依赖字体）还是只做轮廓（自包含、需字体
   轮廓 API）？建议先 `<text>`，轮廓作为后续。
2. LaTeX 后端：搬运 `export-latex.lisp` 到 export，还是 export 只做薄封装、
   实现留在 `eikonal.eikon`？建议先搬运（同一套语义只有一处）。
3. 页面尺寸/边距是否要按文档/书配置，而不是 API 参数。
4. 多页命名与覆盖策略。
5. 图片：嵌入原始字节还是重新编码？第一版建议嵌入原图字节。

## 10. 结果

（完成后填写：改动文件、跑过的命令、数字、遗留。）

## 11. 进度

- 2026-11-27：EX1 设计立项；范围锁定 PNG/SVG/LaTeX，PDF/JPEG/WebP 不在本次。

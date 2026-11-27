# EX1 · eikonal.export 输出层（PNG / SVG / LaTeX）

> 状态：**completed**（2026-11-27 完成；结果与偏差见 §10）。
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
   - **EX4 之后的边界**（2026-11-27）：前导按 `:engine` 分叉——`:xelatex` 保持
     `ctex` + Unicode 数学，`:pdflatex` 用 T1/`inputenc`/`lmodern`/`amssymb`/
     `geometry` + `:ascii` 符号通道，含中文题注/标题时明确拒绝；`.tex` 与
     `eikon-export-pdf` 共用同一份前导。引用另有 `:citations :cite` 通道，
     默认仍是 XR1 的 `:hyperlink`。EX1 归档时的“只验证过 XeLaTeX 能编”不再成立。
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

## 10. 结果（2026-11-27）

### 10.1 落地

| 工作包 | 结果 |
| :--- | :--- |
| EX1.0 设计/API | 本文；API 与错误条件按 §5 实现 |
| EX1.1 painter/metrics 下沉 | 新系统 `eikonal.typesetting.clim`：`clim-metrics`、样式解析/`clim-style-context`、`render-text`、`typeset-painter`、`paint-typeset-layout`、结构盒、行内对象协议/实现、块框、`with-noted-errors`。GUI 删四份实现文件，只留 `typeset-hooks.lisp` 的 presentation 钩子；GUI 与导出共用一份遍历与度量 |
| EX1.2 PNG | 页面模型（pt/A4/边距/页码）、`typeset-document` + `paginate`、离屏 raster 设备、PNG 编码、多页命名、透明底 |
| EX1.3 SVG | `svg-painter` 子类（同一遍历）：`<text>`、矩形/线/块框、pattern → PNG base64 `<image>`、多页、`viewBox` |
| EX1.4 LaTeX | `eikonal.export/latex` 后端（薄封装，见 10.4）；`eikonal.eikon` 命令壳改走导出层 |
| EX1.5 收口 | README/审计/示例/本归档；`make example` 可跑 |

### 10.2 提交

- `eikonal` `74c85e70`：EX1.1（绘制层下沉；GUI 只留钩子）。
- `eikonal.export` `daa2c96`：新仓库（页面模型/PNG/SVG/LaTeX 适配/测试/golden）；
  `793f5e7`：页边界/每行唯一页断言。
- `eikonal.eikon` `ca1824c`：`eikon-export-book-latex` 优先走导出层。
- `eikonal` 另提交：EX1 归档与文档。

### 10.3 证据（2026-11-27 实测）

- `./dev/check-all.sh --quick`：`CHECK-ALL-OK`；`--full`：`CHECK-ALL-OK`（8/8）。
- `check-presentation`：48 项 0 失败（含“500 节同一节点多盒共用 handle”）。
- `eikonal.eikon make test`：9 个脚本全绿；`check-eikon-book` 59 项 0 失败
  （31 文件 LaTeX 结构导出、label/\hyperref、特殊字符、tabular）。
- `asdf:test-system "eikonal.export"`：53 项 0 失败（页面/PNG/SVG/golden/依赖）；
  `eikonal.export/latex/tests`：10 项 0 失败。
- PNG：A4@2× = 1190×1684；A4@96dpi = 794×1123；透明底角点 alpha=0；
  120 段文档 11 页、`long-01.png`…`long-11.png`，每页非空。
- 性能：A4@2× 单页 398ms（预算 500ms）；5 页 354ms（70.8ms/页）。
- SVG：`rsvg-convert` 回栅格 1190×1684；同页 PNG vs SVG mean 6.68、
  3.04% 像素差 >60；XML 结构断言通过；图片以 `data:image/png;base64` 内嵌。
- 依赖闭包：`eikonal.export` 不依赖 editor/eikon/latex/math/image；
  `eikonal.export/latex` 依赖 eikonal.eikon（薄封装）。
- 示例：`make example` 生成 `examples/output/sample.png|svg`。

### 10.4 与设计的偏差与边界

1. **LaTeX 是薄封装，不是搬运**（§8 风险 3 的回退形态）：语义投影仍在
   `eikonal.eikon/export-latex.lisp`，因为它依赖 XR1 的 cross-reference 索引/
   figure/bibliography；`eikonal.export/latex` 只把 `export-document
   :format :latex` 接到那份实现。命令壳（`eikon-export-book-latex`）已改走
   导出层；没有第二份投影。
2. **SVG 的公式/任意 CLIM 对象不矢量化**：第一版只保证文字/形状/块框/图片；
   公式盒留 `<!-- unsupported inline object -->`。`eikonal.math` 已有
   `render-to-svg`，接入是后续工作。
3. **dash 不是 typeset 原语**：golden 覆盖文字/矩形/线/图片；dash/cap/join 是
   CD1 的设备能力，已由 `check-clim-capabilities` 覆盖，导出层没有再加一条。
4. **GUI 窗口逐点对比未自动化**：GUI 与导出现在调用同一个
   `paint-typeset-layout`、同一 `clim-metrics` 与同一块框/样式代码；CD1 的
   SDL2 窗口↔离屏一致性（104 点 mean 0.00）覆盖设备层。窗口级导出对比仍值得
   未来补一条脚本。
5. **PNG 编码入口是 CLIM 内部 API**（`WRITE-BITMAP-FILE`；CD1 把格式编码留给
   导出层，CLIM 还没有公开面），只在 `eikonal.export/png.lisp` 一处。
6. **分页已修复（`abd71bcc`）但超高行不做页面级裁剪**：分页现在按绝对行 Y
   切页，普通行不会丢；一行高于整页时按 §6「超高行独占一页」画，溢出内容框的
   部分不会被裁掉。
7. **导出默认不加载主题**：行内代码 chip 用内置浅灰；GUI 加载主题时用主题值。

### 10.5 遗留

- 公式 SVG（`eikonal.math.typesetting:render-to-svg` + 坐标/缩放/换行）。
- 真正的 GUI 窗口帧 vs 导出 PNG 对比脚本。
- 页面级裁剪、页眉页脚、块级分页/孤行寡行。
- SVG 任意 CLIM 图元（输出记录重放或矢量 medium）；PDF（不在 EX1 范围）。
- LaTeX 实现搬到 `eikonal.export/latex`（需要同时搬 cross-reference/index/
  figure/bibliography）。

## 11. 进度

- 2026-11-27：EX1 设计立项；范围锁定 PNG/SVG/LaTeX，PDF/JPEG/WebP 不在本次。
- 2026-11-27：EX1.1 下沉完成（`eikonal.typesetting.clim`，quick/full 绿，
  presentation 48/48）。
- 2026-11-27：EX1.2 PNG + EX1.3 SVG + 页面模型/分页完成；`eikonal.export`
  测试 53 项、golden 3 张、示例可跑。
- 2026-11-27：EX1.4 LaTeX 薄封装与命令壳改道完成；eikonal.eikon 9 脚本全绿。
- 2026-11-27：EX1.5 收口并归档。

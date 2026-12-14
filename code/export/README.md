# eikonal.export

`eikonal.export` 是 eikonal 的**输出层**：把 `eikonal.typesetting` 已经排好的
layout 写成文件。它不重新排版外观；页面几何、文字度量、块框与行内对象绘制都来自
`eikonal.typesetting.clim`（与 GUI 同一个 painter）。

> 状态：current；最后核对：2026-12-09。
>
> 它**不是**可安装运行时包，不在 [eikonal 包索引](../../documentation/package-index.md)
> 的四个包里；作为 core 的输出层随 eikonal 源码树分发，源码在 `code/export/`。

## 范围

| 格式 | 本仓库 | 说明 |
| :--- | :--- | :--- |
| PNG | ✅ | 单页/多页，device scale = `dpi/72`，白底或透明底 |
| SVG | ✅ | 页面矢量输出；文字是可选中的 `<text>`，矩形/线/图片 |
| LaTeX | ✅ | 语义投影（编号/引用/图题/bib）；只写 `.tex`，**不跑 TeX** |
| PDF | ❌ | 后续任务；LaTeX 后端不调用 XeLaTeX |
| JPEG/WebP/HTML | ❌ | 不在输出层 |

SVG 的文字优先写成字形轮廓（`<path>`），不是 `<text>`：`eikonal.clim.truetype:font-glyph-outline`
（EX3.1）对 zpb-ttf 与 FreeType 各有一个方法，输出统一的
`(:move/:line/:quad/:cubic/:close)` 段，CFF 正文字体（Noto CJK）因此也是完全矢量的。

## 依赖分层

```text
eikonal.export
  ├─ eikonal.typesetting.clim   ; 度量/样式/绘制遍历/行内对象（与 GUI 共用）
  ├─ eikonal.typesetting        ; 盒模型、断行、分页
  ├─ eikonal.clim (+ raster-image, bitmaps)
  └─ eikonal / eikonal.document / eikonal.theme / eikonal.base

eikonal.export/latex
  └─ eikonal.export + eikonal.eikon 的语义投影（XR1 编号/引用/图题/bib）
```

**基础系统不加载 `eikonal.editor` / `eikonal.eikon` / `eikonal.math` /
`eikonal.latex`**：离屏导出不用背 GUI。带公式/图片的文档由调用方按需加载
`eikonal.math` / `eikonal.image`（它们自带 CLIM 绘制方法）。

## 用法

```lisp
(asdf:load-system "eikonal.export")

;; 单页 PNG（A4，2×，透明底）
(eikonal.export:export-page document #p"page1.png"
                             :format :png :scale 2 :background :transparent)

;; 多页 PNG：<basename>-<n>.png，页码补零到总页数宽度
(eikonal.export:export-document document #p"out/"
                                :format :png :dpi 96 :basename "book")

;; 多页 SVG
(eikonal.export:export-document document #p"out/" :format :svg :basename "book")

;; LaTeX：语义投影，不编译
(asdf:load-system "eikonal.export/latex")
(eikonal.export:export-document document #p"out/" :format :latex :basename "book")

;; EX4：前导/引用通道由语义投影决定（默认 :xelatex + :hyperlink）
(eikonal.export:export-document document #p"out/" :format :latex :basename "quapi"
                                :engine :pdflatex :citations :cite)
```

页面参数：`:page-size`（`:a3`/`:a4`/`:a5`/`:b5`/`:letter`/`:legal` 或
`(宽 高)`，单位 pt）、`:margins`（上 右 下 左，pt，默认 `'(56 56 56 56)`）、
`:dpi`（PNG，默认 96）或 `:scale`（显式覆盖 dpi）、`:background`
（`:white` 或 `:transparent`）。`export-page` 的 `:page` 从 1 开始。

默认 A4 = 595×842 pt；`dpi=96` 时像素是 794×1123，`scale=2` 时 1190×1684
（`ceiling` 取整）。

## 页面与分页

1. `typeset-document`（宽度 = 内容宽）→ layout；
2. `paginate`（页高 = 内容高）→ 行分页；行不拆，超高行独占一页；
3. 每页绘制时把 layout 的 `y0` 平移到内容框顶部，页面外围留给背景。

只做行分页；块级分页、孤行寡行、页眉页脚不在输出层范围。

## SVG 的第一版边界

- 文字：默认写 TTF 字形轮廓 `<path>`（`:text-as-paths nil` 可退回 `<text>`）；
  字体族/字号/粗斜体/颜色来自 CLIM text style。freetype/CFF 字体（如 Noto CJK）
  没有 zpb-ttf loader，退回 `<text>`，但 `font-family` 从 FreeType 的 face 解析，
  查看端应挑回同一家族。
- 窗格导出（eikonal 的 `M-x export-pane-svg`）传 `:base-text-style`（窗格的
  medium style）与 `:text-as-paths t`；`svg-for-page` 没有显式 style 的文字盒
  （公式号）也用它。
- 图片（CLIM pattern）：重新编码为 PNG 后以 `data:` 内嵌。
- 公式/其它行内对象：第一版留 `<!-- unsupported inline object -->` 注释；
  公式的 SVG 渲染（`eikonal.math` 的 `render-to-svg`）是后续工作。
- 坐标：排版与 SVG 都是 y-down；页面用户坐标 = pt，`viewBox` 与页尺寸一致。

## 测试

```sh
sbcl --non-interactive \
  --eval '(load "../../dev/bootstrap.lisp")' \
  --eval '(asdf:test-system "eikonal.export")'

# LaTeX（会加载 eikonal.eikon，较重）
SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
  --eval '(load "../../dev/bootstrap.lisp")' \
  --eval '(asdf:test-system "eikonal.export/latex/tests")'
```

审计覆盖：页面尺寸/边距/文件名/页号范围、PNG 像素尺寸与透明底、多页页数与命名、
SVG XML 结构 + `rsvg-convert` 回栅格、依赖闭包（基础系统不加载 GUI/LaTeX）、
LaTeX 特殊字符与“不跑 TeX”。

## 已知限制

- PNG 编码经由 CLIM 的 `clim.bitmaps`；CLIM 还没有公开的位图写出面，暂用内部
  `WRITE-BITMAP-FILE`（只在这一处）。
- SVG 的公式/复杂行内对象未做；第一版只保证文字/形状/图片。
- 超高行（一行高于整页）会画出内容框；页面级裁剪是后续工作。
- 导出默认不加载主题：行内代码底色用内置浅灰；GUI 加载主题时仍用主题值。

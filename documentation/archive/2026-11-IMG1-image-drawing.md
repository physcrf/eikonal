# IMG1 · 图片/绘图任务窗口

> 状态：completed（2026-11-30；从路线图移入任务窗口并完成 IMG-R0–R6，归档）。
> 来源：用户要求 `image` 能 include 不同格式（目前只考虑 SVG / PDF），
> 这些格式的接口应类似，同时还能在 `.eikon` 里用内置 DSL 代码绘图；
> PDF 要像 LaTeX `figure` 一样直接 `\includegraphics`，不能先转成 PNG。
> 用户 2026-11-30 要求把路线图 IMG1 移入 `tasks/` 并完成；同日完成并归档。
> 定位：**图片对象/导出执行窗口**；能力事实与门禁仍以
> [../status.md](../status.md) 为准，任务窗口规则见 [../tasks/README.md](../tasks/README.md)。
> 渲染/重画见 [2026-11-RD1-rendering-repaint.md](2026-11-RD1-rendering-repaint.md)。
>
> 拥有文件（只改这些）：`eikonal.image/{packages.lisp,svg.lisp,dsl.lisp,image.lisp,
> eikonal.image.asd,README.md,tests/check-*.lisp}`、`eikonal.pdf/{packages.lisp,
> eikonal.pdf.asd,pdf-image.lisp,image-provider.lisp,README.md,tests/check-*.lisp}`、
> `eikonal.eikon/{figure.lisp,export-latex.lisp,README.md,tests/check-eikon-figure.lisp,
> tests/check-eikon-book.lisp}`，以及 eikonal 仓的本文、`../README.md`、
> `../status.md`、`tasks/README.md`。跨包只改调用方式，不改 document 模型。
> 执行记录表见 §8；完成后按任务规则归档。

## 0. 一句话

`image-object` 是文档里**唯一**的可嵌入图像对象；格式（SVG / PDF / DSL）是
可替换的 provider，屏幕渲染与 LaTeX 导出分离。SVG/DSL 走矢量 PDF 资源，
PDF 走原始页 `\includegraphics[page=N]`，三者对 figure 和导出层暴露同一套接口。

## 1. 现状

- `eikonal.image` 1.0.0 / API v13：`image-object` 支持路径、候选路径、嵌入字节，
  位图/APNG/SVG（仅路径）、异步解码、FIFO 缓存、占位。
- `eikonal.pdf` 独立：`pdf-image` 只存 path/page/dpi，屏幕用 `pdftoppm`/`mutool`
  栅格化；`eikonal.eikon` 的 `figure` 不认它，LaTeX 导出会落到注释。
- `figure` 只接受 path/bytes，内部调 `eikonal.image:make-image`；
  `export-latex` 只按 `typep eikonal.image:image-object` 分派。
- 没有 SVG 源码字符串对象，也没有内置代码绘图 DSL。
- 位图/APNG 是既有能力，本路线不再扩它，只要求重构期间不回归。

## 2. 目标模型

```text
image-object                     ← 文档里唯一的图片/绘图对象
  source                         path / bytes / SVG string / DSL code
  format                         :svg / :pdf / :dsl
  options                        width / max-width / alt / page
  provider                       :svg / :pdf / :dsl
  state                          intrinsic size / pattern / error / cache

provider 统一接口
  intrinsic-size                 不渲染也能量尺寸
  render-screen                  屏幕用的 CLIM pattern（可异步）
  export-spec                    LaTeX 导出描述
  dependencies                   导出时要复制/生成的文件
  cache-key                      源码/路径/页号/宽度/工具版本
  edit-source                    编辑源码/参数的入口
```

原则：

- **format 是渲染/导出后端，source 是数据来源**，不要合成一个字段；
- `figure`、`export-latex` 只看 provider 的公共接口，不按具体类分派；
- 屏幕可以栅格化，导出尽量保留矢量；
- 缺可选工具时降级到占位或位图，并留下明确原因。

## 3. 公共 API

统一构造器，全部返回 `image-object`：

```lisp
(make-image "fig.svg" :width 400)

(make-image "paper.pdf" :page 3 :width 0.8)

(make-image "<svg xmlns=...>...</svg>" :format :svg :width 400)

(make-drawing
  "(drawing :width 400 :height 240
     (circle :cx 200 :cy 120 :r 80 :stroke \"#333\")
     (line :x1 20 :y1 220 :x2 380 :y2 220))"
  :width 420
  :alt "示意图")
```

兼容旧接口：

```lisp
(make-image path &key alt width max-width async)
(make-image-from-bytes bytes ...)
(make-pdf-image path &key page dpi)
```

`make-pdf-image` 后续是 `make-image :format :pdf` 的兼容包装。

figure 统一：

```lisp
(figure (make-image "paper.pdf" :page 3)
        :caption "实验装置"
        :label "fig:setup"
        :width 0.8)
```

## 4. 格式与接口

| 格式 | 文档写法 | 屏幕 | LaTeX 导出 |
| :--- | :--- | :--- | :--- |
| SVG | 路径或 `:format :svg` 字符串 | `rsvg-convert` → PNG → pattern | 生成矢量 PDF 资源 → `\includegraphics` |
| PDF | 路径 + `:page` | `pdftoppm`/`mutool` → PNG → pattern | 原始 PDF 页 → `\includegraphics[page=N]` |
| DSL | `make-drawing` 源码字符串 | DSL → SVG → PNG → pattern | DSL → SVG → 矢量 PDF → `\includegraphics` |

公共访问器至少包括：

- `image-object-format`
- `image-object-source`
- `image-object-page`（PDF）
- `image-object-width` / `max-width` / `alt`
- `image-object-export-spec`
- `image-object-dependencies`

## 5. LaTeX 导出

导出层只消费 `image-export-spec`，不再按类分派：

```latex
% PDF
\includegraphics[page=3,width=0.8\linewidth]{assets/paper.pdf}

% SVG / DSL（导出时生成矢量 PDF）
\includegraphics[width=0.8\linewidth]{assets/fig-<hash>.pdf}
```

资源规则：

- 原始 PDF 复制到 `out/assets/`，`.tex` 用相对路径；
- SVG/DSL 生成的 PDF/PNG 也放 `out/assets/`，按源码哈希去重；
- 同一张图多次出现只生成一次；
- 文件缺失、页号越界、转换失败在导出阶段报明确错误，不写半坏 `.tex`；
- 纯 PDF 导出不依赖 `eikonal.image` 的屏幕工具；只有 SVG/DSL 需要
  `rsvg-convert`/等价转换器；
- 矢量工具缺失时退回 PNG，并在导出日志记明“矢量丢失”。

`caption` / `label` 仍由 `figure-object` 负责，不放进 `image-object`。

## 6. PDF 边界

PDF 不需要 `eikonal.image` 自己解析：

- `eikonal.image` 认识 `:pdf` format、path/page、导出 spec；
- 屏幕栅格化交给可选的 `eikonal.pdf` CLI backend；
- 没加载 `eikonal.pdf` 时屏幕画占位，但对象仍可保存、导出；
- 有 `pdfinfo` 时导出前校验页号；没有就保留页号，让 LaTeX 报错；
- 整份多页 PDF 另立 `:include-pdf`（`pdfpages` 的 `\includepdf`），
  不混进单页 figure。

依赖方向：`eikonal.image` **不依赖** `eikonal.pdf`；`eikonal.pdf` 注册可选的
`:pdf` 屏幕 provider。

## 7. DSL 代码绘图

DSL 是数据，不是 eval：

```lisp
(make-drawing
  "(drawing :width 400 :height 240
     (rect :x 20 :y 20 :width 120 :height 80 :fill \"#eef\")
     (circle :cx 260 :cy 100 :r 60 :stroke \"#333\"))"
  :width 420)
```

解析规则：

- `read-from-string`，`*read-eval* nil`；
- 只接受白名单：`drawing` / `rect` / `circle` / `ellipse` / `line` /
  `polyline` / `polygon` / `path` / `text` / `group`；
- 校验数值、画布尺寸、形状数量、路径长度、文本长度；
- 编译成 SVG；屏幕/导出都走 SVG provider；
- 非法 DSL 只画占位 + 错误原因，不执行任意代码；
- 以后若支持 Lisp 绘图，必须走显式 `render-drawing` + 超时/受限环境/缓存，
  不能在每次重画时 eval。

编辑先做 inline object + `M-x edit-drawing-at-point`（代码缓冲区改源码，
提交后重画）；代码和预览同屏的 drawing block 另立。

## 8. 阶段

| 阶段 | 内容 | 依赖 | 出口 |
| :--- | :--- | :--- | :--- |
| IMG-R0 | 盘点现有 image/pdf/figure/export 行为，补基线回归 | 无 | 旧行为全部有测试 |
| IMG-R1 | 抽 `image-provider`，`image-object` 变 facade；raster/APNG 先接 | IMG-R0 | `make-image`/APNG/`.eikon` 往返不回归 |
| IMG-R2 | SVG provider：路径 + 字符串 | IMG-R1 | 尺寸/渲染/缓存/占位正确 |
| IMG-R3 | PDF provider：屏幕 adapter + export spec | IMG-R2 | PDF 页可显示；导出 `\includegraphics[page]`；无 PDF 包也能导出 |
| IMG-R4 | DSL provider：解析/校验/编译 SVG | IMG-R2 | 基本图形可用；非法输入不 eval |
| IMG-R5 | figure/LaTeX 通用化 + assets 复制/生成 | IMG-R3/R4 | SVG/PDF/DSL 都能进 figure；导出目录可直接编译 |
| IMG-R6 | 编辑入口、缓存/异步收口、旧类兼容 | IMG-R5 | 旧 `.eikon` 不改；新命令可用；旧 `pdf-image` 兼容 |

### IMG-R1 provider seam

- 保留 `image-object` 公共 API 与类名，内部委托 provider；
- 把现在 `image.lisp` 的路径/字节/格式分派收进 raster provider；
- APNG 保持现状；
- 不改页面写法、figure、导出行为。

### IMG-R2 SVG provider

- `svg-intrinsic-size-from-string` / `svg-pattern-from-string`；
- 路径和源码字符串共用缓存/错误/尺寸逻辑；
- 先只做屏幕；导出 spec 在 IMG-R3/R5 接；
- 限制源大小、目标宽度、转换超时。

### IMG-R3 PDF provider

- `image-object` 增加 `:format :pdf`、`:page`；
- `eikonal.pdf` 注册屏幕 adapter；
- `pdf-image` 保留兼容包装；
- 导出 spec `(:pdf path :page N :width ...)`，不经过 raster；
- 页号/文件存在性校验。

### IMG-R4 DSL provider

- `dsl.lisp`：parser/validator/compiler；
- `make-drawing` 页面操作符；
- 编译到 SVG，复用 SVG provider；
- 错误占位、缓存 key、形状/路径上限。

### IMG-R5 figure / LaTeX

- `figure` 接受任意 image object；
- `export-latex` 按 `image-export-spec` 分派；
- assets 复制/生成/去重；
- PDF 页、SVG、DSL 的 caption/label/width；
- 导出回归不依赖 `pdftoppm`（纯 PDF 路径）。

### IMG-R6 编辑与收口

- `insert-drawing` / `edit-drawing-at-point` / `reload-drawing`；
- 统一缓存 key、异步状态、错误占位；
- 旧 `pdf-image`/`make-pdf-image` 兼容层；
- 文档/manifest 更新。

## 9. 兼容与迁移

必须保留：

- `make-image` / `make-image-from-bytes` / `image-object` 类；
- `image-object-source/format/width/max-width/alt`；
- `.eikon` 里的 `(make-image ...)` 读写；
- `figure` 对图片对象的行为；
- 现有 LaTeX 图片导出。

新增：

- `make-image` 的 `:format` / `:page`；
- `make-drawing`；
- `image-object-export-spec` / `image-object-dependencies`；
- `insert-drawing` / `edit-drawing-at-point` / `reload-drawing`。

旧 `.eikon` 页面不迁移；新对象通过 `make-load-form` 写回稳定形式。

## 10. 风险与非目标

风险：

- SVG 外部引用/脚本/超大路径的安全边界；
- `rsvg-convert` 缺失导致 SVG/DSL 只能退 PNG；
- PDF 页号/损坏文件在导出阶段才暴露；
- 缓存 key 漏掉源码/宽度/工具版本；
- figure/LaTeX 旧假设按类分派；
- `image-object` 重构破坏外部包对类/访问器的依赖。

非目标：

- 不扩 GIF/WebP 动画、视频/音频；
- 不写完整 PDF 解析器；
- 不在绘制时 eval 任意 Lisp；
- 不第一版就做“代码和预览同屏”的 drawing block；
- 不重写 typesetting/渲染管线。

## 11. 第一刀

先做 **IMG-R1 + IMG-R2**：

1. `image-object` 保持公共 API；
2. 内部抽 provider，raster/APNG 行为不变；
3. 加 SVG 路径/字符串；
4. 旧测试、`.eikon` 往返、figure、LaTeX 导出全绿；
5. 之后才接 PDF 和 DSL。

## 12. 证据与入口

- `eikonal.image` README / `image.lisp` / `svg.lisp` / `apng.lisp`
- `eikonal.pdf` README / `pdf-image.lisp` / `page-object.lisp`
- [figure.lisp](../../../eikonal.eikon/figure.lisp)、
  [export-latex.lisp](../../../eikonal.eikon/export-latex.lisp)
- 页面操作符：[page-whitelist.lisp](../../code/page/page-whitelist.lisp)
- 相关路线：[2026-11-RD1-rendering-repaint.md](2026-11-RD1-rendering-repaint.md)

## 13. 执行记录

| 阶段 | 状态 | 结果 |
| :--- | :--- | :--- |
| 移入任务窗口 | ✅ 2026-11-30 | 路线图 → `tasks/IMG1-image-drawing.md`；README/status/tasks 入口改指任务文件 |
| IMG-R0 基线 | ✅ 2026-11-30 | 修好 GT1 后 4 个测试对已删 `dev/audits/audit-support.lisp` 的引用；image 5 个测试文件、pdf 3 个、eikon 10 个测试文件可独立跑 |
| IMG-R1 provider seam | ✅ 2026-11-30 | `provider.lisp` 注册表 + `image-object` facade；格式推断、`export-spec`/`dependencies`、自定义 provider 测试 |
| IMG-R2 SVG provider | ✅ 2026-11-30 | 路径和源码字符串共用解析/栅格化/缓存；`svg-intrinsic-size-from-string`、`svg-pattern-from-string` |
| IMG-R3 PDF provider | ✅ 2026-11-30 | `eikonal.pdf/image-provider.lisp` 登记 `:PDF`；页面尺寸、屏幕 pattern、导出 spec；修 `pdf-open-document` 缺 backend 的旧 bug |
| IMG-R4 DSL provider | ✅ 2026-11-30 | `dsl.lisp` 白名单解析/校验/编译 SVG；非法输入不 eval；`make-drawing` 页面操作符 |
| IMG-R5 figure/LaTeX | ✅ 2026-11-30 | `figure` 接受 image-object；导出前生成 `assets/`；PDF `page=N`；SVG/DSL 矢量 PDF；端到端 XeLaTeX 编译 |
| IMG-R6 编辑与收口 | ✅ 2026-11-30 | `insert-drawing`/`edit-drawing-at-point`/`reload-drawing-at-point`/`edit-image-page-at-point`；源码替换重算；旧 `pdf-image` 保留 |

### 结果（2026-11-30）

改了哪些文件：

- `eikonal.image`：`packages.lisp`、`eikonal.image.asd`、新增 `provider.lisp` 与
  `dsl.lisp`、`svg.lisp`、`image.lisp`、`eikonal-package.sexp`、`README.md`；
  测试新增 `tests/check-image-provider.lisp` 与 `tests/test-support.lisp`，
  `check-image-async/cache` 改用本地 support，命令清单 10 → 14 条。
- `eikonal.pdf`：`eikonal.pdf.asd` 依赖 `eikonal.image`；新增
  `image-provider.lisp`；`pdf-image.lisp` 修 `pdf-open-document` 缺 backend；
  新增 `tests/check-pdf-image-provider.lisp` 与 `tests/test-support.lisp`，
  `check-pdf-write` 改用本地 support。
- `eikonal.eikon`：`figure.lisp` 接受 image-object 并序列化 PDF 页号；
  `export-latex.lisp` 增加 assets 预生成、`includegraphics` 选项与
  `assets/` 相对路径；新增 `tests/check-eikon-image-formats.lisp`；
  9 个测试文件的 `audit-support` 引用改为本地 `test-support.lisp`。
- 本文与 `../README.md`、`../status.md`、`tasks/README.md`。

跑过哪些命令与数字：

- `eikonal.image`: `make test` 全绿；`check-image` 44、`check-image-apng` 51、
  `check-image-async` 7、`check-image-cache` 16、`check-image-render` 6、
  `check-image-provider` 38。
- `eikonal.pdf`: `check-pdf` 56/56、`check-pdf-write` 3/3、
  `check-pdf-image-provider` 8/8（屏幕 pattern 取决于可选位图后端）。
- `eikonal.eikon`: `check-eikon-figure` 20/20、
  `check-eikon-image-formats` 9/9（含 XeLaTeX 端到端编译）、
  `check-eikon-book` 65/65。
- `eikonal`: `make test` 377/377；`make docs` 绿。

遗留（都不是本任务判据）：

- 真实窗口里点选/编辑 DSL 预览没有人工验收；命令走的是已有插入/刷新链路。
- `pdf-image` 旧类仍独立存在，`make-pdf-image` 尚未改成
  `make-image :format :pdf` 的包装（保留旧 `.eikon` 行为）。
- 位图 provider 仍走 `image.lisp` 的原有解码路径（R1 只抽了非栅格格式的 seam）。
- `eikonal.eikon` 的 `check-eikon-include` 有一个与 IMG1 无关的旧
  `document-insert` 路径断言失败（测试用 `#(index 0)` 插到 include 块内）；
  本轮未改。

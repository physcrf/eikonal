# 图片支持（eikonal.image）设计与规划

> 状态：design（P0–P5 的历史规划稿）；最后核对：2026-12-04（默认包加载口径复核）。
> 本文是 `eikonal.image` 的规划稿：目标、边界、现状缺口、分阶段落地与验收。
> 当前能力与已知缺口以 [status.md](status.md) 为准。
>
> **IMG1（2026-11-30）**：图片/绘图路线已从本规划延伸并完成（provider facade、
> SVG 路径/源码、PDF 页、DSL 代码绘图、LaTeX assets）；落地细节以
> [../code/eikon/image/README.md](../code/eikon/image/README.md) 与
> [archive/2026-11-IMG1-image-drawing.md](archive/2026-11-archive-batch5.tar.gz) 为准。
> 本文 §5 的 PDF 边界仍是设计背景，实际 PDF 屏幕 provider 在 `eikonal.pdf`。
>
> **MG1（2026-12-03）**：`eikonal.image` 不再是同级可安装包，源码并入
> `eikonal.eikon`（系统名与 Lisp 包名保留）；安装/加载按 `eikon` 包，图片命令与
> teardown 也归 `eikon` 运行时包。
>
> **UD3（2026-12-14）**：`eikonal.eikon` 也并入 core（`code/eikon/`）；图片/sketch
> 随 core 分发，不再有 `eikon` 同级 checkout 或包清单。
>
> **SK2（2026-12-11）**：`eikonal.sketch` 也收进 `eikonal.image` 子系统：源码在
> `code/eikon/image/sketch/`，系统定义 `code/eikon/eikonal.sketch.asd`，
> `eikonal.image` 依赖它；sketch 仍只依赖 CLIM，不认识 document/editor。

## 0. 一句话

`image-object` 是文档里的一个盒子：**源 + 显示尺寸 + alt**。像素/矢量怎么来由后端决定，
屏幕一律画成 CLIM pattern；缓存按**文件身份**；缺解码器/工具就画占位框并说明原因。

> **2026-10-30 复核**：P0/P1 已落地（`../eikonal.image` `f2f2108`、`79caf42`；
> 通道归一化在 `../eikonal.clim` `b1b99a1`）：后端懒加载、显式 `:format`、文件头 sniff、
> 失败原因；文件大小/像素数上限（PNG/GIF/JPEG 头解析）、缓存字节预算、
> 16 位/浮点通道归一化。P2 完成（`a7f61af`、`70050e6`）：`width`/`max-width` 显示尺寸、
> `M-x insert-image`、`M-x image-open` 只读查看器、alt 编辑进 document 事务；
> P3 完成（`1d4b819`）：SVG 固有尺寸（px/pt/mm/cm/in/viewBox）+ `rsvg-convert`
> 栅格化（目标宽 ≤4096、20s 超时、缺工具占位）。P4 部分完成（`333fd8f`、
> `d783181`）：聊天 Markdown 图片按会话锚点解析相对路径（`*IMAGE-BASE-DIRECTORY*`）；
> 页宽自适应（`ac7b4b3`、`6184f16`）：没写 `:width`/`:max-width` 时按栏宽等比缩小，
> 量盒与画盒用同一宽度。预缩放缓存/缩略图重采样、剪贴板/拖放仍未做；大图异步解码
> 已落地（`image-object-start-async-decode`，APNG 绘制路径会自动走）。

## 1. 现状（2026-10-27）

### 1.1 已经有的

- `image-object` 是 eikonal.image 子系统定义的文档对象，加载时注册 document kind `:image`；
  作为 buffer 行里的一个 item，整体移动/删除、复制粘贴、presentation 指认都通。
- 源：路径、候选路径列表、内嵌字节；相对路径按文档目录解析；`alt` 保留。
- **延迟解码**：第一次度量/绘制才读文件；缺 reader/缺图时画 160×100 占位框。
- `.eikon` round-trip：路径/字节、`alt`、候选列表都能存回；`make-load-form` 只存引用。
- 命令（图片子系统随 eikon 加载后）：`edit-image-alt-at-point`（`C-c C-i`）、`edit-image-alt`、
  `reload-image`（`C-c C-d`）。**eikon 包后加载时会覆盖这两个键**：`C-c C-i` 变成
  `eikon-insert-image`，`C-c C-d` 变成 `eikon-insert-document`；显式 `EIKONAL_PACKAGE_AUTO_LOAD=all` 启动下
  这两个键不再编辑 alt / reload。
- 显示路径是 CLIM `image-pattern` + `draw-pattern*`；离屏渲染（`eikonal.clim.raster-image`）
  也走同一套，审计可验像素。

### 1.2 默认可用性：两个可选层

| 层 | 是否默认加载 | 作用 |
| :--- | :--- | :--- |
| `eikonal.image` | 是：随 core 默认内容加载（UD3 起 `eikon` 在 core；`EIKONAL_CONTENT=0` 可关） | 图片对象、命令、`.eikon` 形式 |
| `eikonal.clim.bitmaps`（opticl） | 否（不在默认构建），但**首次解码时自动 `asdf:load-system` 一次** | 位图解码（PNG/JPEG/…） |

普通 `./run.sh` 下 `eikon` 包（含图片子系统）已经在；bitmaps 缺省不在镜像里，第一次
画位图时按需加载，加载失败才降级成占位框（`code/eikon/image/image.lisp` 的
`%ensure-bitmap-backend`）。
**“框架已实现”与“默认能看”现在是同一件事，除非 bitmaps 装不上。**

### 1.3 加载 bitmaps 后的实际格式（2026-10-27 开工前快照，已过时）

> **2026-11-04 复核**：这一节记录的是 P0 之前的扩展名分派与格式缺口；P0 之后改为
> 显式 `:format` + 文件头 sniff（PNG/JPEG/GIF/TIFF/BMP/PNM），SVG 另有后端。
> 当前能力见 status.md §2「图片缓存/格式」。下面保留当时的事实作为历史。

eikonal 调 `make-pattern-from-bitmap-file` 时不带 `:format`，走的是 opticl 的**扩展名
分派**，不是 CLIM 的 reader 表：

| 格式 | 结果 | 说明 |
| :--- | :--- | :--- |
| PNG / JPG / JPEG | ✅ |  |
| GIF | ✅ | 只第一帧，不会动 |
| TIF / TIFF | ✅ |  |
| TGA | ✅ | opticl 扩展名表里有 |
| PBM / PGM / PPM | ✅ | PNM 家族走具体后缀 |
| `.pnm` | ❌ | CLIM 注册了 `:pnm` reader，但调用时不传 `:format` |
| `.xpm` | ❌ | 同上；CLIM 的 XPM reader 用不到 |
| SVG / WebP / BMP / AVIF / HEIC | ❌ | 没有 reader |

### 1.4 已确认的问题（2026-10-27 快照，P0–P5 后多数已修）

> **2026-11-04 复核**：1（默认加载）、2（显式 format + sniff）、3（16 位归一化）、
> 4（共享缓存 + 字节预算）、5（`max-width`/auto-fit）、6（`insert-image`）、7（alt 进
> 撤销）、8（SVG 后端）、9（聊天相对路径）都已落地；未做的是缩略图重采样、GIF/WebP
> 动画、剪贴板贴图/拖放。下面保留开工时的清单。

1. **默认不显示**：eikonal.image 与 bitmaps 都不在核心默认加载路径上（见 1.2）。
2. **格式分派错位**：依赖扩展名 fallback，`.pnm`/`.xpm` 名存实亡；无后缀/改名的文件
   也识别不了。
3. **16 位/浮点颜色错误**：`convert-opticl-img` 按每通道 8 位打包，16 位 PNG 能解但
   颜色不对。
4. **没有共享缓存/上限**：每个对象各自解码一次；大图首次绘制在主线程解码，可能卡 UI；
   没有像素/文件大小上限。
5. **没有缩放/页宽约束**：按原始像素尺寸进版面，超宽图只换行不缩小，会溢出。
6. **没有插入入口**：没有 `M-x insert-image`，没有图片 file type；`C-x C-f x.png` 会按
   UTF-8 文本读。
7. **alt 编辑不进撤销栈**：命令直接改槽，没走 `NOTE-DOCUMENT-OBJECT-EDIT`；文档会变脏、
   能存盘，但 `C-_` 撤不回。
8. **SVG/PDF 没有显示路径**：SVG 无后端；PDF 属于独立的 `eikonal.pdf`（见 §7）。
9. **聊天侧只认本地路径**：`:image` resolver 用 context 的 `:base-directory` 解析相对
   路径，只把已存在的本地文件变成对象，URL 不下载。

## 2. 边界与非目标

`eikonal.image` 负责：图片对象、位图/SVG 两个后端、尺寸/缓存/占位、插入与 `.eikon` 形式。

**不负责**：

- 完整 SVG 引擎（CSS、渐变、clipPath/mask/filter、`<text>` 排版）；
- PDF 解析/渲染（归 `eikonal.pdf`，见 §7）；
- 图片编辑（裁剪/旋转/调色）；
- GIF/WebP 动画（APNG 已支持；GIF 仍只取第一帧）；
- ICC/CMYK 色彩管理、EXIF orientation（后续可单列）；
- 远程 URL 抓取（默认不做，安全/缓存策略另议）；
- 系统剪贴板贴图、拖放（需要系统层，后续）。

## 3. 设计不变量

1. **只有一个 `image-object`**，document kind 仍是 `:image`；`.eikon`、Markdown、kill ring、
   undo 不新增类型。
2. **显示只用 CLIM pattern + `draw-pattern*`**；不接 SDL texture/独立窗口，裁剪、滚动、
   离屏渲染、presentation 才能免费。
3. **后端在 image 内部可插拔**：位图（opticl）、SVG（`rsvg-convert`）；以后换 resvg/FFI
   只换后端函数，不改 document。
4. **缓存键必须含文件身份 + 渲染参数**：路径、mtime、size、目标宽高/DPI、crop。
   **mtime 是刷新语义的核心。**
5. **优雅降级**：缺依赖/坏文件 → 占位框 + 原因 + alt；`reload-image` 可重试，不把错误
   抛进命令循环。
6. **依赖策略**：`eikonal.image` 依赖 `eikonal.api` + `eikonal.editor.api` +
   `eikonal.clim` + `bordeaux-threads`（异步解码）；`opticl` 与 `rsvg-convert` 仍是
   可选后端，不变成核心硬依赖。

## 4. 分阶段

> 以下阶段除上面注明的已落地部分外，其余尚未实现；按 P0 → P1 → P2 → P3 → P4 落地。

### P0 — 默认可用（止血）

- 图片子系统首次解码时尝试 `(asdf:load-system "eikonal.clim.bitmaps")`，只试一次；失败
  缓存，`reload-image` 重试。
- 按扩展名**显式传 `:format`**（`:png`/`:jpeg`/`:gif`/`:tiff`/`:pnm`/`:xpm`…），扩展名
  不认识再 sniff PNG/JPEG/GIF/TIFF 魔数；TGA 走 fallback。
- 占位框写原因：缺 reader / 文件不存在 / 格式不支持 / 太大。
- 审计：格式矩阵（有条件时）、无 reader 降级、`.pnm`/`.xpm` 回归。

**验收**：加载 eikon（含图片子系统）后，上表全部格式可显示；没有 reader 时是带原因的占位框；`make test` 与 `check-image-object` 通过。

### P1 — 正确性与资源

- `convert-opticl-img` 归一化成 8-bit RGBA：16 位除 257、float 0–1 映射、灰度/调色板/alpha
  统一。
- 上限：文件大小 + 解码后像素数；能读头部就先读（PNG IHDR、JPEG SOF），超限直接占位。
- 共享 pattern 缓存：键 `(kind, namestring, mtime, size, 目标尺寸)`，LRU + 字节预算；
  同一文件多处只解一次；文件变了失效。
- `reload-image` 清对象与共享缓存里的对应项。

**验收**：16-bit PNG 颜色正确；超大图不 OOM、不卡死；同文件多对象只解一次；改文件后
重绘/reload 生效。

### P2 — 尺寸与入口

- `image-object` 增加 `:width` / `:max-width`（文档像素）；默认原始尺寸，超过页宽时按页宽
  缩放（需要布局把可用宽度传给对象；见 §9）；`inline-object-metrics` 返回显示尺寸，位图
  在解码时预缩放（按尺寸档缓存）。
- `M-x insert-image`：文件补全 + 可选宽度，插入当前缓冲区/文档。
- 图片后缀注册只读查看器（或 `M-x image-open`），不再按 UTF-8 文本读。
- alt 编辑走 `NOTE-DOCUMENT-OBJECT-EDIT`，进撤销栈。

**验收**：插图不溢出列宽；`M-x insert-image` 可用；`C-x C-f x.png` 不是乱码；`C-_` 能撤 alt。

### P3 — SVG 后端（放在 image 里，不另起包）

- `svg.lisp`：只解析根元素 `width/height/viewBox` 拿固有尺寸（px/pt/mm/in；`%`/em 退回
  viewBox 比例；都没有用 300×150）。
- `rsvg-convert` 按**目标像素宽**栅格化：argv 列表、临时文件、超时、输出像素上限；
  **不用 `--unlimited`**；无工具/失败 → 占位 + 原因。
- 缓存键 `(源, mtime, 目标宽高)`；缩放变化才重渲染；源保留，屏幕只贴 pattern。
- 不做完整 SVG 解析；不新建 document 类型。

**验收**：`.svg` 能显示；无 `rsvg-convert` 时有明确占位；viewBox/单位正确；缓存命中；
坏 SVG/超时/路径带空格不崩。

### P4 — 体验与性能

- 大图异步解码**已落地**（`image-object-start-async-decode`，后台线程解完请编辑器
  重画）；剩下的只是低分辨率缩略图重采样。
- 聊天 Markdown 图片按会话锚点解析相对路径；URL 仍只显示 alt（除非另做抓取）。
- Markdown 编辑器里的 `![]()` 对象化：单独评估（涉及 `document-parse` 与源码 span 语义）。
- 系统剪贴板贴图、拖放：系统层，后续。

**验收**：大图首次显示不卡 UI；聊天本地图能显示；其余按需。

### P5 — APNG 文档内播放（已实现）

- `apng.lisp`：PNG chunk 解析、`acTL` 检测、每帧重建成独立 PNG、CRC32、
  opticl 内存解码、按 `fcTL` 的 offset / dispose / blend 合成全画布。
- `animation.lisp`：`image-animation`（帧、延时、前缀和、循环、总时长）、
  时间 → 帧、下一帧边界。
- `image.lisp`：APNG 检测/异步解码、共享动画缓存（128 MiB / 16 个）、单动画
  64 MiB / 2000 帧上限、播放/pause/resume/reset、两个 `M-x` 命令。
- `decode-apng-file` 的 `:tint (r g b)`：保留 alpha、把灰+alpha 蒙版按主题墨色
  染色；聊天状态行鲸鱼直接复用 `running-whale.png`，不再用折线向量近似。
- `eikonal.editor.base`：`animated-inline-object-p` / `-frame-token` /
  `-next-delay` 协议；`paint-typeset-layout :object-sink` 收集这一屏画到的动画
  对象；`repaint-pane-rects` 在 `:record nil` 下裁剪重画。
- `document-surface` / `document-window`：窗格登记动画对象，按最近的下一帧时间
  在 top-level sheet 上排 20fps 上限的 tick，tick 只重画图片矩形。

**验收**：`.eikon` 主编辑区、聊天 transcript、document window 里 APNG 自动播放；
滚动/resize 后位置正确；暂停/恢复/重播可用；静态 PNG/SVG/GIF 不回归；
`check-image-apng`、`check-image-render` 全绿。

## 5. 代码落点

```
code/eikon/             ; UD3 起 eikon/image/sketch 都在 core
  eikonal.image.asd        ; serial t
  image/image.lisp         ; 对象、make-load-form、metrics/draw、分派、缓存、命令
  image/animation.lisp     ; image-animation、时间 → 帧
  image/apng.lisp          ; APNG chunk 解析、帧重建、合成、预算
  image/svg.lisp           ; 固有尺寸、rsvg-convert、SVG 缓存
  image/dsl.lisp           ; 代码绘图 DSL
  image/packages.lisp
  image/provider.lisp      ; 格式 provider 注册表
code/gui/clim-esa/
  base/inline-object.lisp   ; 动画行内对象协议
  base/typeset-paint.lisp   ; paint 时的 OBJECT-SINK 收集
  document-surface.lisp     ; surface 动画时钟
  document-window.lisp      ; 独立窗口动画时钟
code/eikon/tests/
  check-image-apng.lisp     ; 解码/合成/时钟/缓存/降级
  check-image-render.lisp   ; 离屏两帧颜色与矩形收集
```

`image-object-pattern` 保持唯一入口，内部分派位图/SVG；以后加后端只动分派，不动 document。

## 6. 刷新与缓存语义

- **缓存键**：`(namestring, mtime, variant)`；位图 variant 为 NIL，SVG 用
  `(:svg 目标宽度)`；LRU + 字节预算。
- **位图**：按文件身份共享 pattern；`reload-image` 强制失效；默认不每帧 stat。
- **SVG**：按目标尺寸档缓存；缩放变化重渲染。
- **APNG**：按 `(namestring, mtime, size)` 共享已解码动画，LRU + 字节预算；
  单动画超预算退回静态首帧。播放时钟/暂停状态按已解码动画共享（builder 重建
  `image-object` 时接着走），不进文档或缓存键。
- **重绘触发**：任何重绘都会走对象绘制；如果要求“不操作也更新”，加一个低频 idle timer
  扫描可见图片，发现 mtime 变化就 `dispatch-repaint`（不要每帧 stat）。
- **失败缓存**：缺 reader/工具时记住失败，避免每次重绘重试；`reload-image` 清掉。

## 7. PDF：不在 image 里

PDF 是多页文档，不是图片格式；渲染/缓存/页语义归工作区的 `eikonal.pdf`。

- 已落地：`eikonal.pdf` 的 `pdf-image` 引用对象（`path / page / dpi` +
  `%page-object / %error`），懒渲染、缺后端占位、`make-load-form` 只存引用；
  `pdf-open` / `pdf-next-page` / `pdf-goto-page` / `pdf-zoom-*` / `pdf-reload` 等命令
  （`eikonal.pdf/commands.lisp`），以及 `pdf-document-source-changed-p`
  （`backend.lisp:95` / `document.lisp:163`，重开同一文件时会用）。
- 未做：`M-x pdf-insert-page` 这类把页面插进文档的入口，以及源文件变化后的自动轮询
  重开（检测函数已有，缺的是定时/sync 接线）。
- `.eikon` 里出现 `pdf:pdf-image`（`make-pdf-image` 的短别名；provider 写
  `eikonal.pdf`），打开文档需要 pdf 包；建议把 `eikonal.pdf` 变成内置/可安装包。
- 若要求“没有 pdf 包也能打开 `.eikon`（只占位）”，改用 image 的 `:page/:dpi` + 渲染 hook；
  代价是跨包注册。

`eikonal.image` **不**新增 PDF 后端：避免复制 `pdftoppm`/`mutool`、页缓存和错误处理。

## 8. 验收

- `make test`（核心数据）与 `make smoke`（离屏窗口）；`EIKONAL_RUN=0 ./run.sh`
  确认无窗构建。
- `check-image`：对象、`.eikon` round-trip、候选路径、字节来源、格式矩阵、降级。
- `check-image-cache` / `check-image-async`：缓存键与预算、后台解码完成后重画。
- `check-image-apng` / `check-image-render`：APNG 帧/像素/延时/循环/dispose/blend、
  坏文件降级、共享缓存、时钟/暂停/重播；离屏渲染两帧颜色变化。
- 真窗口手验：各格式显示、`M-x insert-image`、改文件后 reload、SVG/缺工具占位。
- 不回归：旧 `check-chat` / `check-document-surface` / `check-theme` 已退役；当前按
  `make test` 与 `make smoke` 覆盖（图片边框/主题相关项手工验）。

## 9. 未决问题

- 默认显示尺寸：原始像素 vs 页宽 fit；`*ui-scale*`/HiDPI 如何参与。
- 缓存预算（例如 64MB）与淘汰策略；是否跨会话。
- 缩略图重采样与取消策略（异步解码本身已落地）。
- 图片 file type 的 UX：只读查看器 vs 生成 `.eikon` 页。
- SVG 栅格器：`rsvg-convert`（本机已有）vs `resvg`（单二进制）；Windows 降级。
- PDF 引用方式：`pdf-image`（推荐）vs image hook（可移植性优先）。
- Markdown/聊天图片的范围：本地相对路径、URL、对象化到什么程度。
- EXIF orientation / ICC；GIF/WebP 动画是否复用 APNG 的动画模型。

## 10. 相关文档

- [rich-text.md](rich-text.md)：行内对象协议与图片作为例子的位置。
- [status.md](status.md)：当前能力矩阵与已知缺口。
- [architecture.md](architecture.md)：内置对象、包边界。
- [extending.md](extending.md)：对象/包扩展方式。
- [document-model.md](document-model.md)：`:image` 节点与事务。
- 工作区 `eikonal.pdf/README.md`：PDF 查看器、缓存与外部 CLI 的现状。

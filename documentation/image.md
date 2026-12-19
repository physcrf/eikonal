# 图片支持（eikonal.image）

> 状态：current；最后核对：2026-12-18。当前能力与已知缺口以 README.md 为准。

## 0. 一句话

`image-object` 是文档里的一个盒子：**源 + 显示尺寸 + alt**。像素/矢量怎么来由后端决定，
屏幕一律画成 CLIM pattern；缓存按**文件身份**；缺解码器/工具就画占位框并说明原因。

## 1. 对象与后端

- `image-object` 是 `eikonal.image` 定义的文档对象，加载时注册 kind `:image`；作为 buffer
  行的 item，整体移动/删除、复制粘贴、presentation 指认都通。源可以是路径、候选路径列表
  或内嵌字节；相对路径按文档目录解析；`alt` 保留。字段：`source` / `format` / `page` /
  `dpi` / `alt` / `width` / `max-width` / `async`；显示宽度未写时用原图宽，`max-width` 与
  布局自动适应宽度等比缩小。
- **延迟解码**：第一次度量/绘制才读文件；缺 reader/缺图时画 160×100 占位框，原因记在
  `image-object-failure-reason`；`reload-image` 可重试。`.eikon` round-trip 保留路径/字节、
  `alt`、候选列表、`width`/`max-width`；`make-load-form` 只存引用。
- 显示路径是 CLIM `image-pattern` + `draw-pattern*`；离屏渲染
  （`eikonal.clim.raster-image`）走同一套，审计可验像素。
- **provider seam**：`image-object` 仍是唯一公共对象；格式后端以数据登记：
  `register-image-format-provider` / `unregister-image-format-provider` /
  `find-image-format-provider`（`code/eikon/image/provider.lisp`），钩子有
  `intrinsic-size` / `render-screen` / `export-spec` / `dependencies` / `cache-key` /
  `edit-source` 等。`eikonal.image` 登记栅格与 `:svg`，`eikonal.pdf` 登记 `:pdf`，
  `dsl.lisp` 登记 `:dsl`；没有 provider 时对象仍可保存/度量占位。
- 位图格式（显式 `:format` + 文件头 sniff）：PNG / JPEG / GIF / TIFF / BMP / TGA / PNM
  家族 / XPM；SVG 走 `rsvg-convert`；PDF 归 `eikonal.pdf`；DSL 绘图归 `dsl.lisp`。SVG 只
  解析根元素固有尺寸与 `viewBox`，按目标像素宽栅格化，缺工具/失败画占位。
- 大图异步解码已落地（`image-object-start-async-decode`）；APNG 绘制路径自动走异步。
  GUI 的整页录制里 PDF/DSL/SVG 也自动异步（先占位、后台解码），导出流仍同步解码。

| 层 | 默认加载 | 作用 |
| :--- | :--- | :--- |
| `eikonal.image` | 是：随 core 默认内容加载（`EIKONAL_CONTENT=0` 可关） | 图片对象、命令、`.eikon` 形式 |
| `eikonal.clim.bitmaps`（opticl / XPM） | 否，但**首次解码时自动 `asdf:load-system` 一次** | 位图解码（PNG/JPEG/…） |

普通 `./run.sh` 下 `eikonal.image` 已在；bitmaps 缺省不在镜像里，第一次画位图时按需加载，
失败才降级占位（`ensure-bitmap-backend`）；`reload-image` 重置失败状态再试。

## 2. 边界与非目标

`eikonal.image` 负责：图片对象、位图/SVG 两个后端、尺寸/缓存/占位、插入与 `.eikon` 形式。
不负责：完整 SVG 引擎（CSS、渐变、clipPath/mask/filter、`<text>` 排版）；PDF 解析/渲染
（归 `eikonal.pdf`）；图片编辑（裁剪/旋转/调色）；GIF/WebP 动画（APNG 已支持，GIF 只取
第一帧）；ICC/CMYK 色彩管理、EXIF orientation；远程 URL 抓取；系统剪贴板贴图与拖放。

## 3. 设计不变量

1. **只有一个 `image-object`**，kind 仍是 `:image`；`.eikon`、Markdown、kill ring、undo
   不新增类型。
2. **显示只用 CLIM pattern + `draw-pattern*`**；不接 SDL texture/独立窗口，裁剪、滚动、
   离屏渲染、presentation 才能免费。
3. **后端在 image 内部可插拔**：位图（opticl）、SVG（`rsvg-convert`）、DSL、PDF；换后端
   只换 provider，不改 document。
4. **缓存键必须含文件身份 + 渲染参数**：路径、mtime、size、目标宽高/DPI、crop。**mtime
   是刷新语义的核心。**
5. **优雅降级**：缺依赖/坏文件 → 占位框 + 原因 + alt；`reload-image` 可重试。
6. **依赖策略**：`eikonal.image` 依赖 `eikonal.api` + `eikonal.editor.api` +
   `eikonal.clim` + `eikonal.eikon` + `eikonal.page` + `eikonal.typesetting` +
   `eikonal.sketch` + `bordeaux-threads`；`opticl` 与 `rsvg-convert` 仍是可选后端。

## 4. 代码落点

实现集中在 `code/eikon/image/`（系统 `code/eikon/eikonal.image.asd`），时钟/收集在
`code/gui/clim-esa/` 的 `base/inline-object.lisp`、`base/typeset-paint.lisp`、
`document-surface.lisp`、`document-window.lisp`；测试在
`code/eikon/tests/check-image*.lisp`。

`image-object-pattern` 保持唯一入口，内部分派 APNG、provider、位图/SVG；以后加后端只动
分派，不动 document。

## 5. 刷新与缓存语义

- **位图**：按文件身份共享 pattern；FIFO 最多 32 张，总字节预算 64MiB；`reload-image`
  强制失效；默认不每帧 stat。
- **SVG**：按目标尺寸档缓存；缩放变化重渲染。
- **APNG**：按 `(namestring, mtime, size)` 共享已解码动画，最多 16 个、总预算 128MiB，单
  动画最多 2000 帧、64MiB；超预算退回静态首帧。播放时钟/暂停状态按已解码动画共享，不进
  文档或缓存键。
- **失败缓存**：缺 reader/工具时记住失败，避免每次重绘重试；`reload-image` 清掉。
- **DSL 数据源**（DD1.1/DD1.2）：`(data …)` 声明只在模板解析后的绘制/展开阶段读取；
  文件快照按解析路径共享，解析值按路径/格式/options/代际和内容哈希共享，pattern
  键含数据指纹；根文档与 include 子页按各自目录解析相对路径。活动绘图登记数据
  路径，`document-watch-tick` 调 `sweep-drawing-data` 仅在文件内容/错误状态变化时
  失效依赖 pattern 并重画；自动刷新不修改文档。导出的 `image-object-dependencies`
  包含数据文件，`image-object-export-hash` 含数据内容身份，缺数据导出报
  `IMAGE-EXPORT-ERROR`。
- **DSL 渲染实现重载**：缓存键含 `*drawing-render-generation*`。热加载绘图渲染代码
  后运行 `reload-all-drawings`（或调 `invalidate-drawing-render-cache`）：递增代际、
  清工具/字体缓存，已解码绘图在下次绘制时自动重算。单个绘图用
  `reload-drawing-at-point`；改绘图源码本来就会按源码哈希失效，无需重启。
- **重绘触发**：普通重绘都会走对象绘制；异步解码完成后后台线程请编辑器重画一次。

## 6. 播放与命令

APNG 在 `.eikon` 主编辑区、聊天 transcript、document window 自动播放；动画 tick 上限
20fps，只重画图片矩形；暂停/恢复/重播可用。常用命令：`insert-image`、`image-open`（只读
查看器）、`edit-image-alt-at-point`、`edit-image-alt`、`reload-image`、
`image-toggle-animation-at-point`、`image-restart-animation-at-point`，以及 eikon 的
`eikon-insert-image`（`C-c C-i`）/ `eikon-insert-document`（`C-c C-d`）。**全局键最终以
eikon 的绑定为准**：`C-c C-i` 是插入图片，`C-c C-d` 是插入嵌入文档，不是 alt 编辑/重载。
`edit-image-page-at-point` 改光标处 PDF 图片的页号/DPI。

## 7. PDF：不在 image 里

PDF 是多页文档，不是图片格式；渲染/缓存/页语义归 `eikonal.pdf`（可安装包，见
[package-index.md](package-index.md)）。`pdf-image` 引用对象（`path / page / dpi` +
`%page-object / %error`）懒渲染、缺后端占位、`make-load-form` 只存引用；`pdf-open` /
`pdf-next-page` / `pdf-goto-page` / `pdf-zoom-*` / `pdf-reload` 等命令在
`../eikonal.pdf/commands.lisp`，还有 `pdf-document-source-changed-p`。未做：
`M-x pdf-insert-page` 与源文件变化后的自动轮询重开（检测函数已有，缺定时/sync 接线）。
`.eikon` 里的 `(pdf …)`（Lisp 构造器 `pdf:pdf-image`，provider 写 `eikonal.pdf`）需要
pdf 包。

`eikonal.image` **不**新增 PDF 后端：避免复制 `pdftoppm`/`mutool`、页缓存和错误处理。

## 8. 验证与未决

`make test` 与 `make smoke`；`code/eikon/tests/check-image*.lisp` 覆盖对象、`.eikon`
round-trip、格式矩阵、降级、缓存、异步、provider、APNG 与离屏渲染；真窗口手验各格式
显示、`M-x insert-image`、改文件后 reload、占位。未决：默认显示尺寸（原始像素 vs 页宽
fit、HiDPI）；缩略图重采样；图片 file type 的 UX；SVG 栅格器 `rsvg-convert` vs `resvg`；
Markdown/聊天图片范围；EXIF orientation / ICC；GIF/WebP 动画模型。

## 9. 相关文档

行内对象协议见 [rich-text.md](rich-text.md)，`:image` 节点与事务见
[document-model.md](document-model.md)，内置对象/包边界见 [architecture.md](architecture.md)；
PDF 查看器、缓存与外部 CLI 现状见工作区 `../../eikonal.pdf/README.md`。

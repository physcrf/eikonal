# eikonal.image（eikonal.eikon 的图片与 sketch 子系统）

eikonal 的图片对象：文档里的 `image-object`，按路径延迟解码，缺图时画占位框；
APNG 在 document surface / document window 里按帧时钟自动播放。

**SK2（2026-12-11）**：`eikonal.sketch` 也并进本子系统：源码在 `sketch/`，系统定义
在包根 `../eikonal.sketch.asd`，系统名与 Lisp 包名保留；`eikonal.image` 依赖它，
所以加载 image 就带 sketch。`eikonal.sketch` 仍只依赖 CLIM，不认识 document/editor。

> 状态：current；最后核对：2026-12-11（SK2）。
>
> **MG1（2026-12-03）**：本子系统原先是对等的 `eikonal.image` checkout 与可安装包，
> 现在随 `eikonal.eikon` 一起分发：系统定义在同级 `../eikonal.image.asd`，源码在
> `image/`，测试在 `../tests/check-image*.lisp`。系统名与 Lisp 包名都保留
> `eikonal.image`，`eikonal.pdf`、`eikonal.markdown` 与 core 聊天的可选 APNG
> 照旧按系统名加载；不再有独立的 `image` 运行时包。

- Lisp 包名：`eikonal.image`、`eikonal.sketch`（sketch 子系统）
- ASDF 系统：`eikonal.image`（依赖 `eikonal.sketch`），随 `eikonal.eikon` 清单分发
- 清单：`../eikonal-package.sexp` 的 `:systems` 含 `eikonal.image` 与 `eikonal.sketch`
- 包索引：[../../eikonal/documentation/package-index.md](../../eikonal/documentation/package-index.md)
- 源码：`packages.lisp`、`provider.lisp`、`animation.lisp`、`apng.lisp`、
  `image.lisp`、`svg.lisp`、`dsl.lisp`；sketch 在 `sketch/`（系统定义
  `../eikonal.sketch.asd`）
- 测试：`../tests/check-image*.lisp`，APNG 样本在 `../tests/fixtures/`；
  sketch 套件在 `sketch/test/`（`eikonal.sketch/tests`）

## 是什么

状态：IMG1 已落地——位图格式分派（png/jpeg/gif/bmp/tiff/xpm）、路径解码
FIFO 缓存（上限 32）、SVG（路径与源码字符串）、异步解码、APNG 解码/合成/播放、
缺图/未知格式占位；`image-object` 是统一 facade，格式 provider 可替换
（`eikonal.image` 自带栅格化 + SVG + DSL，`eikonal.pdf` 登记 PDF）。

`image-object` 是文档里的一个盒子：**源 + 显示尺寸 + alt**。源可以是路径、候选
路径列表或嵌入字节；位图在第一次度量/绘制时才解码并缓存。Markdown 图片通过
`register-inline-resolver :image` 接入，相对路径用 resolver context 的
`:base-directory` 解析。这样打开 `.eikon` 不要求本机装了 bitmap reader，也不要求
图片文件就在手边：读回来仍是一个 `image-object`，画的时候解不出来就画
160×100 占位框并写 alt，另存时仍写回原来的来源。

显示路径是 CLIM `image-pattern` + `draw-pattern*`；位图解码由
`eikonal.clim:make-pattern-from-bitmap-file` 完成，需要可选系统
`eikonal.clim.bitmaps`（opticl / XPM）。没有它时对象仍可读写、度量、占位。

## APNG

`apng.lisp` 解析 PNG chunk，把每个 `fcTL` 对应的 `IDAT`/`fdAT` 数据重建成独立
PNG，交给 opticl 解码，再按 `offset` / `dispose_op` / `blend_op` 合成到完整画布。
支持 8/16 位、调色板、alpha、`dispose` NONE/BACKGROUND/PREVIOUS、`blend`
SOURCE/OVER，以及有限/无限循环。

- 检测到 APNG 时默认**异步解码**：先用 IHDR 画占位，后台解完请编辑器重画。
- 帧按 `fcTL` 的 `delay_num/delay_den` 播放，单帧下限 10ms；无限循环回绕，
  有限循环播完停在最后一帧。
- 播放状态按已解码动画共享：同一张图出现在多个窗口、或 builder 重建了
  `image-object` 时都接着同一个时钟走，不会每 0.5 秒重头播。时钟在
  第一次真正绘制时启动，暂停/恢复从暂停帧继续，`reload-image` 回到第 0 帧。
- 文档 surface 与 document window 都只重放**动画图片那块矩形**（裁剪显示函数），
  不重排整页；20fps 上限，滚出视口的图片不启动时钟。
- 全画布预合成帧：单个动画 64 MiB / 2000 帧上限，全局动画缓存 128 MiB；超限
  退回静态首帧并写失败原因，不 OOM。
- `decode-apng-file` 支持 `:tint (r g b)`：保留每帧 alpha，把灰+alpha 蒙版按
  主题墨色染色（聊天状态行那只鲸鱼就是这么直接复用这张 APNG 的）。
- 没有 `eikonal.clim.bitmaps` 时退回普通静态 PNG 路径（首帧）或占位。

暂不做：GIF/WebP 动画（模型可复用，解码另做）、视频/音频、动图编辑、裁剪、逐帧控制。
APNG 的 `.eikon` 序列化仍是 `image-object`，动画状态不进文档。

## Provider / 格式（IMG1）

`image-object` 仍是文档里的唯一图片对象；格式只是可替换 provider：

| 格式 | 来源 | 屏幕 | 导出 |
| --- | --- | --- | --- |
| 位图 | 路径/嵌入字节 | 本包解码 | 复制原文件 |
| `:svg` | 路径或 `<svg …>` 源码字符串 | `rsvg-convert` → PNG → pattern | 生成矢量 PDF |
| `:dsl` | `make-drawing` 源码字符串 | DSL → SVG → pattern | DSL → SVG → 矢量 PDF |
| `:pdf` | 路径 + `:page`/`:dpi` | `eikonal.pdf` 登记的 provider | 复制原 PDF，保留页号 |

```lisp
(make-image "fig.svg")
(make-image "<svg xmlns=...>...</svg>" :format :svg :width 400)
(make-image "paper.pdf" :page 3)
(make-drawing "(drawing :width 400 :height 240
                 (circle :cx 200 :cy 120 :r 80 :stroke \"#333\")
                 (line :x1 20 :y1 220 :x2 380 :y2 220))"
              :width 420 :alt "示意图")
```

公共访问器：`image-object-format` / `source` / `page` / `width` / `max-width` /
`alt` / `export-spec` / `dependencies`。`image-object-latex-asset` 把一个对象写成
`assets/` 下的文件；导出层只消费 spec，不按类分派。

`.eikon` 页面里的构造器有短别名：`image`（`make-image`）与 `drawing`
（`make-drawing`）；保存页面写回短名，`make-…` 只是 Lisp 构造器、页面不认。

## 代码绘图 DSL

DSL 是数据，不 eval：`*read-eval* nil`，只接受 `drawing` / `rect` / `circle` /
`ellipse` / `line` / `polyline` / `polygon` / `path` / `text` / `group` 与白名单
属性；限制源码大小、形状数、嵌套、点数、路径/文本长度。非法输入变成占位 + 失败
原因。编辑命令 `insert-drawing` / `edit-drawing-at-point` /
`reload-drawing-at-point`；PDF 对象用 `edit-image-page-at-point` 改页号/DPI。

## 依赖

- SBCL 与同级 `eikonal` checkout（提供 `eikonal.api`、`eikonal.clim`）；
- 测试需要 Quicklisp（从 `eikonal.eikon/tests/` 看，`../../eikonal/dev/bootstrap.lisp`
  会加载工作区的 setup）；
- 真正显示像素——包括 APNG——还需要可选后端 `eikonal.clim.bitmaps`，它不是硬依赖。

系统依赖只有：

```lisp
:depends-on ("eikonal.api" "eikonal.editor.api" "eikonal.clim" "bordeaux-threads")
```

`eikonal.eikon` 依赖本系统；图片系统本身不反向依赖 eikon，所以 `eikonal.pdf`
仍能只加载 `eikonal.image`。

## 安装 / 加载

图片随 `eikonal.eikon` 可安装包分发，不再有独立的 `image` 包清单或安装目录。两种加载方式：

```lisp
;; 只要图片子系统（eikonal.pdf / eikonal.markdown / core 聊天都这么用）
(asdf:load-system "eikonal.image")
```

```text
;; 连同 .eikon 文档模式一起（eikonal-package.sexp 的 :systems 已含 eikonal.image）
M-x load-package eikon
```

图片系统**不声明** `:file-types`：图片不是由 eikonal 按后缀打开的文本文件；需要时由
其他包（例如 eikonal.pdf）把图片对象嵌入文档。

## 命令

加载后登记到全局命令表（命令归 `eikon` 运行时包，`package-unload "eikon"` 一并摘掉）：

| 命令 | 说明 | 默认键 |
| --- | --- | --- |
| `edit-image-alt-at-point` | 改光标处图片的 alt | `C-c C-i` |
| `edit-image-alt` | 改选中图片的 alt | — |
| `reload-image` | 清缓存并重新解码/从第 0 帧播放选中图片 | `C-c C-d` |
| `insert-image` | 插入本地图片（可选宽度） | — |
| `image-open` | 只读 document 窗口看图 | — |
| `image-toggle-animation-at-point` | 暂停/恢复光标处 APNG | — |
| `image-restart-animation-at-point` | 从第 0 帧重播 | — |
| `insert-drawing` | 插入 DSL 代码绘图 | — |
| `edit-drawing-at-point` | 改光标处绘图源码 | — |
| `reload-drawing-at-point` | 清缓存重画绘图 | — |
| `edit-image-page-at-point` | 改 PDF 图片页号/DPI | — |

对应的内部实现 `com-edit-image-at-point`、`com-edit-image-alt`、`com-reload-image`
也登记在命令表里，清单的 `:commands` 一并列出，方便 `package-unload` 摘干净。

注意：随 `eikon` 一起加载时，`C-c C-i` 被 `eikon-insert-image`、`C-c C-d` 被
`eikon-insert-document` 覆盖（与合并前的默认启动一致）；单独
`(asdf:load-system "eikonal.image")` 时上表键位才生效。

## 测试

测试在 `eikonal.eikon` checkout 的 `tests/` 里，和 eikon 的检查共用入口：

```sh
make -C .. test          # eikonal.eikon 的全部 tests/check-*.lisp
```

或单独跑（从 `eikonal.eikon/` 根目录）：

```sh
sbcl --non-interactive --load tests/check-image.lisp
sbcl --non-interactive --load tests/check-image-apng.lisp
sbcl --non-interactive --load tests/check-image-render.lisp
sbcl --non-interactive --load tests/check-image-provider.lisp
```

测试需要同级的 `eikonal` checkout（提供 `dev/bootstrap.lisp`）。测试文件显式
`asdf:load-asd` 本仓库的 `eikonal.image.asd` 后再 `asdf:load-system`，只测普通
ASDF 系统；不使用 `eikonal.package:load-package`（清单里的命令/生命周期一致性
在 eikon 的 `tests/check-eikon-package.lisp` 覆盖）。

覆盖：对象作为单个 buffer item、缺图占位尺寸、`.eikon` 往返（路径/候选列表/嵌入
字节/alt）、候选路径缓存与共享、光标定位、刷新缓存；APNG 的 chunk 解析、帧重建、
像素、延时、循环、dispose/blend、坏文件降级、共享缓存、播放时钟/暂停/重播；
离屏渲染两帧的颜色变化与动画矩形收集；SVG 尺寸/缓存/降级。

## 目录

```text
../eikonal.image.asd    系统定义（顶层 .asd，随 eikonal.eikon 包分发）
image/packages.lisp     包与导出
image/provider.lisp     格式 provider 注册表
image/animation.lisp    image-animation、时间 → 帧
image/apng.lisp         APNG chunk 解析、帧重建、合成
image/image.lisp        对象、make-load-form、度量/绘制、缓存、命令
image/svg.lisp          SVG 固有尺寸、rsvg-convert、源码字符串
image/dsl.lisp          代码绘图 DSL 解析/校验/编译与编辑命令
../tests/check-image*.lisp  独立测试
../tests/fixtures/      APNG/PNG 样本与生成脚本
```

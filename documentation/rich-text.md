# 富文本框架（decorations / segment / 行内对象）

> 状态：current；最后核对：2026-12-21。本文只讲框架：一行之内多种样式、嵌入任意对象所需的接口。标记
> 语言解析、具体公式排版、图片加载属于扩展。document 目标模型见
> [document-model.md](document-model.md)。

## 0. 一句话

**缓冲区是字符（或任意对象）的序列，属性是 document 的 annotations（decorations
是它在 (行, 列) 上的投影）；显示层把每行切成 segment，必要时折成多个显示行
（row），逐段实测。** 框架不知道什么是 LaTeX/PNG：想放进行里，实现三个方法即可。

```
text-buffer / document  一行 = 节点序列（字符 run、断行或任意对象）
   ├── annotations      属性（:text-style :ink :background-ink …），document 位置区间
   │                    decorations 是它的 (行,列) 投影
   ▼
行布局                 行 -> segment 序列 ->（超窗格宽时）display row 序列
   │                    :text   = 连续同属性 item，逐 item 的 x 偏移
   │                    :object = 恰好一个 item，自报宽度/ascent/descent，自绘
   ▼
几何协议               (行,列) <-> 像素：行顶表、段内偏移、二分反查、显示行定位
   ▼
绘制                   逐段画（底色 → 文字；对象调自己的 draw），光标落在 item 左缘
```

## 1. 框架的三块

### 1.1 内容：item + decorations

`code/buffer/decorations.lisp`

- item 是 buffer 行的内容（text-run / line-break / inline-object）；编辑命令按
  item 移动/删除，行内对象在光标看来就是一个位置。
- decoration = 半开区间 `[start, end)`（行/列）+ plist，**新的覆盖旧的**。框架认识
  `:text-style`、`:ink`、`:background-ink`、`:presentation`，其余原样携带。
- `decorated-buffer-mixin` 挂在 `text-buffer` 上，每次增删记录最小受影响行；
  `consume-decoration-change` 生产路径当前无消费者（仅探针调用），surface 在注解指纹变化时整篇重排。
- API：`add-decoration`、`clear-decorations`、`line-decoration-list`、
  `decoration-attributes-at`、`decoration-covers-p`。annotations 是唯一存储，
  decorations 是它的 (行, 列) 投影；不维护独立的 decorations 平移函数。

### 1.2 显示：annotation → typeset 盒 / 行

`code/buffer/storage/text-document-edit.lisp`、`code/gui/clim-esa/base/renderer.lisp`
与 `code/typesetting/`。

- buffer 的 decoration 是 annotation 的 (行, 列) 投影：端点在存储层是 document
  position，区间随编辑移动；同位置仍新的覆盖旧的。
- `eikonal.typesetting` 把节点序列排成盒/行（`typeset-node` /
  `typeset-document`）；`text-attributes-text-style` / `text-attributes-ink` 解析
  文本属性，`content-text-style` / `content-ink` 解释整体内容样式。
- 折行由 `%wrap-boxes` 贪心断行（单盒超宽再按字符拆）；行高累加盒的
  ascent/descent；段落共享排版缓存（`%paragraph-key`）。
- 绘制走 `paint-typeset-layout`，`render-text` / `render-inline-object` 分工，
  `:presentation` 交给 `present-text-span`。

### 1.3 几何

`document-surface-layout.lisp`、`document-surface-hit-test.lisp`

- 版面单位是 `line-box`（y/width/height/ascent/descent），屏幕行表由
  `layout-lines` 给出，`document-surface-wrap-width` 决定折行宽。
- 光标、滚动量、鼠标命中在 document position 与像素间换算；上下移动走**显示行**
  （`%document-surface-move-display-row`），不是源码行。`eikonal.typesetting` 只出
  盒与行，不认识窗口；通用 view-services/投影协议见
  [focus-model.md](focus-model.md)。

## 2. 扩展点

| 想做 | 实现 |
| :--- | :--- |
| 给一段文字加样式/颜色/底色 | `add-decoration`（`:text-style` / `:ink` / `:background-ink`） |
| 给正文加上下角标 | text-run 属性 `:script :super` / `:sub`（排版层缩放字号并偏移基线） |
| 让文字可点/可 describe | decoration 加 `:presentation`，或用 `present-text-span` |
| 行内嵌对象 | 实现 `inline-object-p`、`inline-object-metrics`、`draw-inline-object` |
| 整个节点/块自绘 | `node-metrics` / `render-node` |
| 改内容样式 / 折行宽度 | `content-text-style` / `content-ink`；`document-surface-wrap-width`（断行在 `%wrap-boxes`） |

行内对象只需报宽度、ascent、descent 并自绘：

```lisp
(defmethod eikonal.editor.base:inline-object-metrics ((object my-object) stream)
  (values width ascent descent))
(defmethod eikonal.editor.base:draw-inline-object ((object my-object) stream x y ascent)
  ...)
```

`present-inline-object` 先画对象再在其上建立 CLIM presentation，鼠标和命令参数
都能指认它。

## 3. 已接入的例子与边界

- **图片**：`eikonal.image` 的图片是 buffer item，也是 document `image-object`；
  按路径延迟解码，缺 reader/缺图时画占位框。见 [image.md](image.md)。
- **公式**：`eikonal.math` 的 `formula` 持有 typesetting 的 TeX 盒，
  `inline-object-metrics` 从盒换算像素，`draw-inline-object` 用 CLIM 遍历盒树。
  公式内部命令与光标模型见 [math-mode.md](math-mode.md)。
- **富文本**：`eikonal.rich-text` 的 `make-rich-text` 返回带字符串与属性的对象；
  插入时把字符放进缓冲区并在同一区间加 decoration + presentation，文字仍可逐字
  编辑，又能作为整体被命令指认。
- **不在框架内**：Markdown/LaTeX 解析与序列化（`eikonal.chat` /
  `eikonal.markdown`）、字体/回退/CJK（CLIM 字体层与 `cjk-font.lisp`）、公式排版
  算法（`eikonal.math.typesetting`）、图片解码（eikonal.image 子系统）、折叠/分页/
  选区（聊天窗格自己的视图状态）。
- **目前还缺**：装饰失效粒度为整屏重画（未按受影响行增量）；无每模式折行开关/
  边距；首次 `bounding-rectangle*` 会量所有行；CJK 字体路径系统相关（Noto Sans
  Mono CJK SC，缺字退 DejaVu，在 `cjk-font.lisp` 调）；编辑器 Markdown 仍是
  行级 decoration，未整体迁到 text-run + annotation。

## 4. 验证与相关

- headless 覆盖：decorations/annotation 写路径见 document 测试；软换行/行盒在
  `eikonal.typesetting` 测试。
- 相关：[document-model.md](document-model.md)（annotation 与节点模型）、
  [architecture.md](architecture.md)（分层）、[focus-model.md](focus-model.md)
  （投影协议）。

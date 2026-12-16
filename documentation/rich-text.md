# 富文本框架（decorations / segment / 行内对象）

> 状态：current；最后核对：2026-12-04（文件路径按 buffer-storage/typesetting.clim 复核；旧富文本审计退役后的覆盖范围不变）。

> 2026-10-25。本文只讲**框架**：一行之内多种样式、嵌入任意对象所需的接口。
> 某种标记语言的解析、某一种公式的排版、某一类图片的加载都属于扩展，不属于框架。
> document 目标模型见 [document-model.md](document-model.md)；状态见 [README.md](README.md)。

## 0. 一句话

**缓冲区是字符（或任意对象）的序列，属性是 document 的 annotations（decorations 是
它在 (行, 列) 上的投影）；显示层把每行
切成 segment，必要时折成多个显示行（row），逐段实测。** 框架不知道什么是 LaTeX，
也不知道什么是 PNG：想放进行里，只要实现三个方法。

```
text-buffer / document  一行 = 节点序列（节点可以是字符 run、断行或任意对象）
   │
   ├── annotations   （属性：:text-style :ink :background-ink …，document 位置区间）
   │                  decorations 是它的 (行,列) 投影
   │
   ▼
行布局             一行 -> segment 序列 -> （超过窗格宽时）display row 序列
   │                 :text   = 连续同属性 item，逐 item 的 x 偏移
   │                 :object = 恰好一个 item，自己报宽度/ascent/descent，自己绘制
   ▼
几何协议           (行,列) <-> 像素：行顶表、段内偏移、二分反查、按显示行定位
   │
   ▼
绘制               逐段画（底色 → 文字；对象调它自己的 draw），光标落在 item 左缘
```

## 1. 为什么不是「把属性塞进 buffer item」

`text.editing` 的命令、buffer 的行、`whitespacep` / `insert-item` 都按 **item** 工作；
一旦 item 变成「带属性的字符」，每个编辑命令、每次比较都要认识属性。所以采用 Emacs 的
另一种思路：**属性在缓冲区之外**，由产生它的一方维护。代价是属性不会自动随编辑移动；
框架提供算术，调用与否由扩展决定。

## 2. 框架的三块

### 2.1 内容：item + decorations

`code/buffer/decorations.lisp`

- item 是 buffer 行里的内容（text-buffer 里是 text-run / line-break / inline-object）；
  编辑命令按 item 移动/删除，所以一个「行内对象」在光标看来
  就是一个位置。
- decoration = 半开区间 `[start, end)`（行/列）+ plist；**新的覆盖旧的**。
- 框架认识的属性：`:text-style`、`:ink`、`:background-ink`、`:presentation`；
  其余原样携带（链接、拼写状态、来源信息……）。
- `decorated-buffer-mixin` 挂在 `text-buffer` 上；每次增删记录**最小受影响行**。
  记录侧存在，但 `consume-decoration-change` 目前在 `code/` 里没有消费者：surface 在
  注解指纹变化时整篇重排（见 §6「装饰失效粒度」）。
- API：`add-decoration`、`clear-decorations`、`line-decoration-list`、
  `decoration-attributes-at`、`decoration-covers-p`。annotations 是唯一存储，
  decorations 是它的 (行, 列) 投影；不再维护独立的 decorations 平移函数。

### 2.2 显示：annotation → typeset 盒 / 行

`code/buffer/storage/text-document-edit.lisp`、`code/gui/clim-esa/base/renderer.lisp`、
`code/typesetting/engine-*.lisp`、`code/typesetting/clim/paint-boxes.lisp`

- buffer 里的 decoration 是 **annotation** 的 (行, 列) 投影：端点在存储层是
  document position，区间随编辑移动；同一位置仍是**新的覆盖旧的**。
- `eikonal.typesetting` 把节点序列排成盒/行（`typeset-node` / `typeset-document`），
  文本属性在 `text-attributes-text-style` / `text-attributes-ink` 里解析成最终样式；
  整体内容样式由 `content-text-style` / `content-ink` 统一解释。
- 折行由 `%wrap-boxes` 贪心断行（单个盒超宽再按字符拆）；行高按盒的 ascent/descent
  累加，同一段落共享一次排版缓存（`%paragraph-key`）。
- 绘制走 `paint-typeset-layout`：底色/文字/行内对象按盒画，`render-text` /
  `render-inline-object` 各管一半；`:presentation` 交给 `present-text-span`。
- 光标、滚动、鼠标命中由 document surface 的 layout/hit-test 提供（见 §2.3）。

### 2.3 几何

`code/gui/clim-esa/document-surface-layout.lisp`、`document-surface-hit-test.lisp`

- 版面单位是 `line-box`（y / width / height / ascent / descent），一屏的行表由
  `layout-lines` 给出；`document-surface-wrap-width` 决定折行宽度。
- 光标、滚动量、鼠标命中都在 document position 与像素之间换算；上下移动走**显示行**
  （`%document-surface-move-display-row`），不是源码行。
- 没有独立的 view 几何协议层：排版、绘制、命中都在 document surface 这一层，
  `eikonal.typesetting` 只出盒与行，不认识窗口。

## 3. 扩展点

| 想做 | 实现 |
| :--- | :--- |
| 给一段文字加样式/颜色/底色 | `add-decoration`（`:text-style` / `:ink` / `:background-ink`） |
| 给一段正文加上下角标 | text-run 属性 `:script :super` / `:sub`（排版层缩放字号并偏移基线） |
| 让一段文字可点/可 describe | decoration 加 `:presentation`，或用 `present-text-span` |
| 行内嵌一个对象 | 对象实现 `inline-object-p`、`inline-object-metrics`、`draw-inline-object` |
| 整个节点/块自绘 | `node-metrics` / `render-node`（document 视图） |
| 改内容样式 | `content-text-style` / `content-ink`（§2.2） |
| 改折行宽度 | `document-surface-wrap-width`；断行规则在 `%wrap-boxes` |

对象只需要报三样：宽度、ascent、descent，然后把自己画出来：

```lisp
(defmethod eikonal.editor.base:inline-object-metrics ((object my-object) stream)
  (values width ascent descent))

(defmethod eikonal.editor.base:draw-inline-object ((object my-object) stream x y ascent)
  ...)
```

`present-inline-object` 会先画对象，再在它上面建立 CLIM presentation，于是鼠标和命令
参数都能指认它。

## 4. 已接进来的例子

### 4.1 图片

`eikonal.image`：图片是一个 buffer item，也是一个 document `image-object`。按路径延迟
解码；缺 reader/缺图时画占位框，`.eikon` 里仍保存源路径或字节。Markdown 图片 resolver
可以把 URL 换成 image object。位图/SVG 后端、缓存、尺寸与插入的规划见
[image.md](image.md)。

### 4.2 公式

`eikonal.math`：`formula` 持有 typesetting 的 TeX 盒；`inline-object-metrics` 从盒的
宽/高/深换算像素，`draw-inline-object` 用 CLIM 遍历盒树。公式结构编辑有自己的命令与
光标/焦点模型（结构包装、空槽、真盒光标），不在本文范围。

### 4.3 富文本

`eikonal.rich-text`：`make-rich-text` 返回一个带字符串与属性的对象；插入时把字符放进
缓冲区，并在同一区间加 decoration + presentation，于是文字仍可逐字编辑，又能作为整体
被命令指认。

## 5. 明确不在框架内

- Markdown/LaTeX 的解析与序列化（在 `eikonal.chat` / `eikonal.markdown`）。
- 具体字体、字体回退、CJK 字形（在 CLIM 字体层与 `cjk-font.lisp`）。
- 公式的排版算法（在 `eikonal.math.typesetting`）。
- 图片格式解码（在 eikonal.image 子系统/CLIM 位图扩展）。
- 折叠、分页、选区（聊天窗格自己的视图状态）。

## 6. 还缺什么

- **装饰失效粒度**：decoration 一变就整屏重画；应该只重画受影响行往下的部分。
- **折行开关/边距**：现在只跟视口宽度；没有每模式的开关。
- **首次布局遍历所有行**：`bounding-rectangle*` 要总高/最宽，第一次会把每行都量一遍。
- **CJK / 字体回退**：已接 `cjk-font.lisp`（Noto Sans Mono CJK SC 正文，缺字退 DejaVu），
  但字体路径是系统相关的；换机器要在 `cjk-font.lisp` 调。
- **编辑器 Markdown 的 run 化**：仍以行级 decoration 为主，未整体换成
  text-run + annotation。

## 7. 验证与调试记录

当前覆盖（headless）：decorations/annotation 写路径由 `check-document-model`、
`check-document-shape`、`check-structured-presentation` 与
`asdf:test-system "eikonal.document"` 覆盖；软换行/行盒在
`asdf:test-system "eikonal.typesetting"`。原 `check-rich-text-framework` /
`check-rich-text` / `check-decoration-editing` / `check-formula-inline` /
`check-variable-text-layout` / `check-soft-wrap` 已随 2026-11-23 门禁收缩退役。

几条踩过的坑，改布局/重绘前值得看：

- **repaint 后整窗白**：每个 pane 带 `always-repaint-background-mixin`，repaint 先用
  背景刷一遍，若增量重绘按指纹跳过所有行，就永远白着。修法：`handle-repaint :after`
  里 `forget-painted-state` + 立刻 `clim:replay`。
- **指纹要含行的位置**：只含内容/装饰/光标列不够；上面一行变高会让下面各行挪位，
  但内容没变，指纹不变就不重画。现在指纹含行顶与行高。
- **擦的框 == 画的框**：擦除要取「这次要画的框 ∪ 上次画的框」；后端 `medium-clear-area`
  还要套设备变换，否则擦到上一行。细节见 `Makefile` 的调试约定与 git 历史。

## 8. 相关文档

- [document-model.md](document-model.md)：annotation 与节点模型
- [architecture.md](architecture.md)：分层
- ../Makefile：真窗口探针与重绘调试约定

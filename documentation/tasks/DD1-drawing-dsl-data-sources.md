# DD1 绘图 DSL 数据源、映射与刷新

> 状态：completed（待作者效果确认；DD1.1–DD1.3 已实现）；最后设计：2026-12-18。
> 范围：`eikonal.image` 的 `:dsl` 代码绘图，包括数据声明/读取、从数据到形状的
> 映射，以及数据变化后的刷新。本文是设计；DD1.1–DD1.3 的落地记录见 §8–§10；
> 当前实现见 [image.md](../image.md) 与 `code/eikon/image/dsl.lisp` /
> `dsl-data.lisp`。

## 0. 结论

绘图 DSL 可以读取外部数据，但读取必须被**显式声明、受缓存管理、按文件变化触发**：

1. DSL 用顶层 `(data …)` 声明数据源：稳定 id、路径、格式和格式选项；路径与格式
   都是静态值，不从数据或表达式里再推导路径。
2. 把「解析绘制源码」和「加载数据后展开/编译」分开。源码变成模板只做语法和白名单
   校验，不打开任何数据文件。
3. 每个数据源按**文件身份**缓存；只有在文件内容真正变化时才重新解析、重新生成 SVG
   和图像。单纯重新绘制、重新排版、切换窗口都不重读文件。
4. 文件变化由低频监视器用元数据 stamp 发现；stamp 变化时才打开文件验证内容。
   内容哈希没变就只更新 stamp，不刷新图像；哈希变了才发布新版本并请求重画。
5. 绘制缓存键包含数据**内容身份**，不包含「上次读到的时间」或单纯 mtime。数据
   依赖的变化只使依赖它的图失效；不重读 `.eikon`、不修改文档、不进撤销。
6. 数据通过受限的数据表达式/重复展开进入形状属性；仍是数据，不开放任意 Lisp。
7. 数据出错（缺文件、读失败、格式/类型错误、超限）显示有原因的图像错误占位，不用
   旧数据冒充新结果；文件恢复后自动重试。

数据声明只提供值，不隐式生成点、线、柱或坐标轴；图形由 §2.4 的形状模板展开产生。

## 1. 边界

- 数据文件是只读外部资源，不是文档内容。`.eikon` 只保存 DSL 源码里的 `(data …)`
  声明；保存、撤销、剪贴板和修改标记都不包含数据文件内容。
- 数据只影响绘图**形状**。画布 `:width` / `:height` 仍是源码里的静态属性；数据改变
  不改变图的固有尺寸，因此只刷新图像 pattern，不需要重排正文。以后若允许数据驱动
  画布尺寸，必须另加「固有尺寸失效 → 重排」路径，不和本条混用。
- 数据声明不定义图表 API。它提供数据值；形状仍是现有的 rect/circle/path 白名单，
  不使用数据时现有的静态绘图行为不变。
- 数据源路径、格式、选项都是字面量，不能由表达式计算。这样依赖集合和监视集合是
  静态可确定的，缓存身份不会变成动态执行结果。
- 数据表达式本身不读文件、不调用任意函数；它只能消费已经加载并校验过的数据。

## 2. 声明与读取

### 2.1 写法

建议在 `drawing` 顶层用 `(data …)` 声明（声明不渲染成 SVG）：

```lisp
(drawing :width 640 :height 400
  (data :id :points
        :path "data/points.csv"
        :format :csv
        :options (:header t :types (("x" :number) ("y" :number))))
  ...)
```

- `:id` 是绘图内唯一的关键字标识；数据表达式按它引用。
- `:path` 是字符串字面量。相对路径按**包含绘图声明的文档文件**所在目录解析；绝对
  路径原样使用。当前没有远程 URL 和 shell 展开。
- `:format` 是已登记的数据 reader 名（关键字/短名）；第一版至少提供表格型
  `:csv` / `:tsv`，reader 负责自己的 `:options`。
- `:options` 是静态数据。CSV/TSV reader 至少支持表头与列类型转换；具体选项在
  reader 契约里定，不在 DSL 解析器里散写。
- 同一 drawing 内 `:id` 不能重复；所有顶层 `(data …)` 声明都参与依赖集合和监视。
  「声明即依赖」：不用的数据应删除声明，不能靠运行时是否引用它来决定读不读。

路径按声明它的文档目录解析——根文档和每个已加载 include 子页各自按自己的文件
目录解析，不按进程 cwd，也不把子页的数据强行解释成根页相对路径。图片对象要记住
创建/载入时的这个基准目录（runtime 字段，不写回 `.eikon`）；DSL 源码保持相对路径。

### 2.2 数据格式

数据 reader 是注册表，reader 只拿到**已经由加载器读进内存的字节/文本**和静态
选项，返回受校验的不可变数据值；reader 自己不做文件 I/O。这样：

- 文件打开、大小上限、读取时机由数据层统一控制；
- 格式处理器可以单测、被显式登记/卸载；
- 新增格式不改变缓存和监视语义。

初始表格格式至少覆盖 CSV/TSV：列名（有表头时）或列下标、行、单元格。默认单元格
可以是字符串，`:types` 显式把它们转成数字/整数/字符串；类型转换失败是数据错误，
不能悄悄当 0 或空串。数值单元格进入计算前必须已经是数字，表达式里的类型错误同样
是明确的绘图错误。

后续可以登记 `:sexp`（安全 data reader，*read-eval* 关闭、只收纯数据形状）或其他
格式；它们必须遵守同一 reader 接口、大小限制和“不是 Lisp 代码”的边界。

### 2.3 使用方式

数据通过一个受限的数据表达式层进入属性；不从数据文件里执行形状或 Lisp。建议的
最小接口：

```lisp
(circle :cx (expr (cell row "x"))
        :cy (expr (cell row "y"))
        :r 2)

(polyline :points (expr (xy-points (rows :points) "x" "y"))
          :fill :none :stroke "black")

(for-each (row (rows :points))
  (circle :cx (expr (* (cell row "x") 2))
          :cy (expr (* (cell row "y") 2))
          :r 2))
```

- `(expr …)` 标记属性值里的表达式；普通数字、字符串和坐标列表仍是字面量，不因
  一个看起来像调用的表被误当表达式。
- `(rows :id)` 取数据行，`(cell row KEY)` 取字段；`xy-points` 把两列转成扁平的
  x,y 列表。运算只提供固定白名单的基本算术/比较/类型转换，具体集合在 DD1.1 冻结。
- `(for-each (变量 数据迭代) 形状…)` 在形状位置展开子形状；可嵌套、可位于
  `group` 内。展开后的形状仍要过原 DSL 的必填属性、颜色/路径/尺寸校验和总形状数
  上限。超过上限是错误，不能截断后悄悄画一半。
- 表达式和 `for-each` 只消费上游数据，不打开新文件、不修改数据、不定义新数据源。

这一层只需要最小纯表达式；如果以后采用共享的纯函数运行时，可以复用它做运算，
但数据声明、读取器、缓存和文件监视仍然归 image 自己的数据层。

### 2.4 数据如何变成形状

数据声明只提供不可变值，不会隐式生成任何 mark（点、线、柱、坐标轴）。把数据变成
图形的是模板展开，顺序固定：

1. `for-each` 在形状位置遍历 `(rows :id)` 或表达式返回的列表，为每行绑定一个变量。
2. 形状属性里的 `(expr …)` 读取循环变量、数据字段和基本运算，算出该项的坐标、尺寸、
   颜色或文字。
3. 一个形状要消费多行时，用聚合 helper 先把行变成点/路径数据，例如
   `polyline`/`polygon` 的 `:points` 用 `(expr (xy-points …))`。
4. 展开出的形状树整体再走原 DSL 的必填属性、数值范围、颜色、路径和形状数校验，
   之后才生成 SVG。展开后超限或类型错误是绘图错误，不截断。
5. 现有 `group` 可嵌套 `for-each`；生成的都是普通形状，没有独立的文档身份。

一个点图和一个折线图的展开示意（假设 `x`/`y` 已按 `:types` 转成数字；点图示例
使用 0–1 归一化数据并显式映射到画布，折线示例假定数据已经是 SVG 用户单位）：

```lisp
;; 每行生成一个圆
(for-each (row (rows :points))
  (circle :cx (expr (+ 40 (* 560 (cell row "x"))))
          :cy (expr (- 360 (* 320 (cell row "y"))))
          :r 2
          :fill "#3366cc"))

;; 多行组成一个形状
(polyline :points (expr (xy-points (rows :points) "x" "y"))
          :fill :none
          :stroke "black")
```

- **坐标是 SVG 用户单位（像素）**。数据单位不会自动变成像素；缩放、翻转 y 轴、
  留边距都由表达式或 helper 明确做。数据声明和展开器不偷偷补一个坐标系。
- **没有隐式图表类型**。现有的 circle/rect/line/polyline/path/text 就是 mark；
  `for-each` 是重复机制。散点、柱、折线是模板组合，不是新的核心元素。
- **比例尺、刻度和轴**是可复用的绘图辅助，不是数据源语义。要提供它们，应设计成
  纯的 `scale`/`ticks` helper（数据域 → 画面范围、刻度生成），普通地参与表达式和
  形状展开；不能把某一种图表类型或轴布局写进 `data` 声明。它的具体语法不在本轮
  数据源设计中冻结。
- **过滤、排序、分组、聚合**也不隐含在 `data` 里。最小接口只按文件顺序遍历行；
  需要这些变换时用纯 helper 或上层图表库，仍然遵守同样的数据版本和刷新规则。
- **数据更新只重跑展开**：模板已在，数据内容哈希变化后用新数据值展开、校验、重画；
  不重读源码。画布尺寸不变，所以只刷新 pattern，不重排正文。

因此核心 DSL 保持“低层、通用”：任意形状都能由数据驱动；常见图表如需更短写法，
由 helper/library 把它展开成这些普通形状，而不是在数据层写死 `line-chart`、
`bar-chart` 之类语义。数据读取、缓存和监视不依赖这些 helper。

## 3. 来源、身份与缓存

### 3.1 三阶段

1. **模板解析**：DSL 源码 → 声明表 + 形状模板 + 表达式树。只做源码、白名单和静态
   形状校验；不读数据文件。模板只依赖源码和 DSL/解析器代际。
2. **数据解析**：按声明的解析路径和 reader/选项找文件版本，读入、解析、校验，得到
   不可变数据值。
3. **展开与绘制**：用数据值执行表达式/重复、校验展开后的形状，生成 SVG 和 pattern。

当前 `parse-drawing` 同时完成形状校验和结果返回；为了支持数据，它必须拆成模板和
展开两层。画布尺寸来自模板，所以 `drawing-object-intrinsic-size` 可以不读数据；
`drawing-object-pattern` 才需要数据和展开后的形状。

### 3.2 三种身份不能混用

| 身份 | 内容 | 什么时候变化 |
| :--- | :--- | :--- |
| 源码身份 | DSL 源码哈希 + 模板/渲染代际 | 改绘制源码、重载 DSL 代码 |
| 文件 stamp | 解析后的真实路径、mtime、size（平台可得时再加 inode/ctime） | 文件元数据变化、被替换或消失 |
| 数据内容身份 | 读到的字节的内容哈希 + reader/选项/reader 版本 | 文件内容真的不同 |

文件 stamp 只负责发现「可能变化了」，内容哈希才决定「显示是否必须重算」。所以：

- mtime 被 touch、但字节相同：会验证读取一次，更新 stamp；不重新解析、不重画。
- 内容变了：更新数据值版本，图的数据指纹变化，重算图形。
- 文件消失：记住 missing 状态；重新出现时再读。

### 3.3 缓存键

至少分三层，不能互相冒充：

- **模板缓存**：由源码/解析代际决定；数据变化不重读源码。
- **数据缓存**：`(resolved-path, reader, options)` + 文件版本；存储数据值、错误状态、
  内容哈希和读入时间。同一文件被多个图/多个声明引用时共享一次读取和数据值。
- **pattern 缓存**：源码/模板身份 + 所有数据声明的内容指纹 + 目标显示宽度 +
  DSL/reader 渲染代际。数据指纹是有序的「声明 id → 路径/reader/选项/内容哈希或
  错误」列表；不能只用 mtime 或只用源哈希。

当前 `drawing-object-pattern` 的 key 是源码哈希 + 目标宽 + 渲染代际；DD1 要在
这组身份中加入数据指纹。reader/解析器/发射器代码重载时，旧的解析结果也不能复用，
要随代际一起失效。

## 4. 监视与刷新

### 4.1 监视集合

监视服务按**解析后的数据文件**去重，而不是按 drawing 或 `:id` 去重；同一文件可以
被多张图、多种 reader/选项引用。记录至少含 `path`、当前 stamp、当前内容哈希、
reader 结果状态。文件不可访问时仍要保留该路径的监视，才能发现它重新出现。

监视集合由活跃的数据声明/图纸驱动：模板首次投入使用并解析声明时注册全部声明；
模块卸载、图纸删除或不再引用时清理。清理不能把仍可能被现行图使用的记录丢掉。
轻量的文件版本记录和较重的解析数据值可以分开管理；数据值可清，但正在用的内容
身份和监视不能悄悄丢。

### 4.2 怎么发现变化

使用低频的监视节拍（可参照现有 `document-watch-tick` 的做法由 GUI 层调度），
在 image 层提供一个 sweep 操作：

1. 对监视集合做便宜的 `stat`，比较 stamp；
2. stamp 未变：不打开文件、不解析、不通知；
3. stamp 变了：读一次（带大小上限），再 stat 一次确认读期间没被改写；
   写在中途就丢弃本次，等下一拍；
4. 计算内容哈希；与上次相同就只更新 stamp，不发布新版本；
5. 不同才重新解析/校验，发布新数据版本并请求重画受影响的面板。

不能把 stat 放进每次 paint/render 的热路径。节拍应可配置、只在有活跃数据源时运行；
以后可以接入 OS 文件通知作为低延迟优化，但数据层接口仍是「发现新版本 → 发布」。

读取和解析可以放到工作线程，UI 线程只接收完整结果并发起重画；若不异步，数据文件
必须有严格的大小/行列上限，且不能在持锁或绘制过程中读。无论哪种实现，发布给 UI
的数据值必须是完整的新版本，不能是半解析结果。

### 4.3 刷新怎么做

- 数据版本变化只使**依赖该数据**的 drawing 的 pattern 失效；无关图继续 hit 自己的
  缓存。失效判断只读内存里的文件/数据版本，不做文件 I/O。
- 监视器通过 UI 刷新回调请求重画；重画时 drawing 发现数据指纹变了再重建图案。
- 不重新载入 `.eikon` 文档，不标记文档已修改，不产生撤销条目，不丢光标/选区/
  折叠/滚动。即使页面本身有未保存修改，也要能刷新它的外部数据。
- 画布尺寸不变，所以无需正文重排；若 pattern 重建失败，仍按图像错误占位处理。
- 现有 `reload-drawing-at-point` 要能强制重新读取该图的数据依赖并重建；
  `reload-all-drawings` 也要覆盖 reader/渲染代码重载后的数据解析缓存。自动监视
  是主路径，手动重载是不能信任元数据时的退路。

### 4.4 错误与恢复

- 缺文件、读取失败、格式解析失败、类型转换失败、超限、reader 缺失，都是带原因
  的 drawing 数据错误；图像显示错误占位，不继续展示旧 pattern 当作当前数据。
- 错误记录按 stamp 缓存：stamp 不变时不要在每次监视节拍重试失败读取；文件再变化
  或手动重载时重试。
- 文件重新出现、格式改正、数据补齐后，下一次 sweep 发布成功版本，图自动恢复。
- 单个数据源失败只影响依赖它的图，不影响同一文档里其他图，也不修改文档内容。

## 5. 与 image/provider 的接线

- `image-object` 要保存绘图创建/载入时的基准目录（runtime，不序列化），供数据路径
  解析；这与图片已有「创建时解析来源路径」的规则一致。include 子页按子页文件目录。
- DSL provider 负责模板/数据声明解析、数据指纹和 pattern 生成；image 对象负责
  pattern 缓存、错误状态和重画。provider 的 `dependencies` / `cache-key` 语义应统一：
  导出/依赖清单要能看到数据文件，导出哈希要包含数据内容身份，不能数据一改仍复用
  同一个导出资产。
- 导出时先生成当前数据对应的 SVG/PDF；缺数据或解析失败就报导出错误，不能用旧资产
  静默替代。数据文件本身仍以声明中的相对路径保留，除非导出实现明确复制依赖。
- 数据文件变化不触发 `eikonal.file-io` 的整页外部改动重载。两者是不同层：页面
  自动重读针对 `.eikon` 文件，数据监视只刷新图像依赖。
- `(data …)` 是 DSL 源码内部的新形式，不改 `.eikon` 页面结构，也不新增页面元素。
  旧 DSL 解析器会把它当未知形状而报绘图错误；这应表现为图像错误占位，不能悄悄
  忽略数据声明后画出静态图。新解析器仍能读取旧的无数据绘图。
- 图像 provider 现有的渲染代际缓存（`*drawing-render-generation*`）继续保留；
  数据版本是它的正交维度，两者都要进入 pattern 身份。

## 6. 安全与限制

- 数据读取是只读的；没有写、删除、shell、网络或远程 URL。路径必须来自源码字面量。
- 数据 reader 只能解析传入的字节/文本；不许 `eval` / `read` 任意对象图。若加
  `:sexp` reader，必须关闭 *read-eval*、限制形状/深度/大小并使用临时/受限读表。
- 数据不会成为可执行 Lisp 表达式，也不进入页面操作符白名单。数据表达式只提供
  固定函数表；未知函数、字段或数据 id 是错误。
- 每个数据文件限制字节数，每个 reader 限制行/列/单元格/字符串长度；展开后的形状数
  仍受 `+drawing-max-shapes+` 等上限约束。超限明确报错，不截断、不无限分配。
- 文档可以显式读取本地文件作为图像数据，这是本地编辑器的信任模型；相对路径是默认
  可移植形式。导出到别处时，缺失的数据文件必须暴露为错误。

## 7. 切片与验收（DD1.1–DD1.3 已实现）

DD1.1–DD1.3 已按 §8–§10 实现；作者效果确认待定。跨任务的重叠协议先约定。

| 切片 | 优先级 | 状态 | 出口 | 依赖 |
| :--- | :--- | :--- | :--- | :--- |
| DD1.1 数据声明、读取与数据展开 | P0 | 已实现（待效果确认） | 顶层 `(data …)`、CSV/TSV reader、路径基准、模板/展开分层、数据缓存/内容身份；`for-each`/`expr` 把行展开成普通形状并做展开后校验；错误占位 | — |
| DD1.2 文件监视与自动刷新 | P0 | 已实现（待效果确认） | 低频 sweep；仅 stamp 变化时读；哈希不变不重画；发布版本、失效依赖 pattern、请求重画；missing/错误恢复；手动重载 | DD1.1 |
| DD1.3 导出一致性与依赖 | P1 | 已实现（待效果确认） | 导出哈希含数据身份、导出用当前数据、依赖清单包含数据文件、导出失败不落旧资产 | DD1.1；DD1.2 的版本/状态接口 |

首批可用版本是 DD1.1 + DD1.2；没有 DD1.2 时只有手动重载，不算达到「数据文件变化
自动刷新」的出口。数据表达式的最小语法和 CSV/TSV 选项在 DD1.1 先冻结；新增数据格式
按 reader 注册表另行加，不改本设计的缓存/监视协议。

验收至少覆盖：

1. 静态绘图回归不变；含数据的图在源码解析阶段不打开数据文件。
2. 首次绘制读一次数据；连续重绘/换目标宽度/切换窗口不重读未变数据。
3. 数据文件 mtime 变但内容同：验证后不重画；内容变：自动刷新对应图，其他图不重算。
4. 文件缺失、父目录缺失、读取中再次改写、解析失败、类型错误都有明确原因；修正后
   自动恢复，不展示旧数据冒充当前。
5. 源码不变时数据更新不重读 `.eikon`、不标记修改、不产生撤销、不丢光标和选区。
6. 根文档、include 子页的相对路径各按自己的文件目录解析；保存—重开源码和路径保持。
7. 同一数据文件被多图/多 reader 引用时只读一次文件、按 reader/选项分别解析；共享
   缓存和监视不重复。
8. 超大数据、过多行/形状、未知 reader/字段、任意 `eval`/shell 都被拒绝；展开上限
   在生成形状前生效。
9. 导出使用当前数据；导出哈希随数据内容变化，缺失数据明确报错，不能复用旧资产。
10. 重载 DSL/reader 代码后旧模板/旧解析缓存失效；数据文件未变时不清空不相关图。
11. 数据行通过 `for-each` 展开为形状，字段表达式可映射到坐标/尺寸/颜色/文字；多行
    聚合（折线/多边形）可用；展开后形状仍通过原 DSL 校验和数量上限，不出现隐式
    mark、自动坐标轴或猜测的坐标单位。

## 8. 实施记录（2026-12-19）：DD1.1 数据声明、读取、展开与缓存

- 新增 `code/eikon/image/dsl-data.lisp`（在 `dsl.lisp` 之前加载），包含
  `drawing-error` / 数据声明结构、reader 注册表、CSV/TSV reader、受限数据表达式、
  数据文件 stamp/内容哈希缓存与数据指纹。`parse-drawing` 现在只产出模板：
  `(:width :height :background :data DECLARATIONS :shapes SHAPE-TEMPLATES)`；
  `drawing->svg` / pattern provider 才加载数据并展开。
- `(data :id :path :format :options …)` 是 drawing 顶层声明，id 规范化为关键字并
  去重；路径必须是字面量字符串，拒绝远程 URL。`drawing`、`make-drawing`、
  `parse-drawing`、intrinsic size 都不打开数据文件。相对路径按 image-object 创建/
  载入时捕获的 runtime `%data-directory` 解析（根页面、include 子页各用自身目录；
  该字段不写回 `.eikon`）。
- reader 注册表：`register-drawing-data-reader` / `unregister-…` /
  `find-drawing-data-reader`，reader 收到完整文本 + 静态 `:options`，不做文件 I/O。
  内置 `:csv` / `:tsv`：
  - `:header`（默认 `t`）；`:types` 是 `((列 :string|:number|:integer) …)`，
    `:number`/`:integer` 解析失败、列数不一致、表头重复/为空、未知列/选项都报
    `drawing-error`。
  - 支持双引号字段、引号内逗号和换行、BOM、CRLF/LF；列名查找大小写不敏感；无表头
    时列名为 `"0"`, `"1"`, …。
  - 上限：数据文件 4MiB、100000 行、1024 列、单元格 65536 字符；所有上限明确报错。
- 数据表达式/展开：
  - 属性值 `(expr FORM)` 标记表达式；`(for-each (VAR ITERATION) 形状…)` 在形状位置
    展开，可嵌套、可位于 `group` 内；迭代形式支持 `(rows :id)` 或表达式。
  - 白名单函数：`rows`、`cell`、`xy-points`，`+ - * /`、`min/max`、比较/布尔、
    `if`、`number`/`integer`、`abs/floor/ceiling/round/truncate/sqrt/expt/mod/rem`。
    模板阶段检查未知函数、未绑定变量、表达式深度；展开后仍走原 `%validate-shape`
    的必填属性/类型/颜色/路径/大小校验，并在展开过程中执行形状总数上限。
  - 数据只提供值；没有隐式 mark、坐标轴、比例尺或自动坐标系。多行聚合用
    `(expr (xy-points (rows :id) "x" "y"))`。
- 缓存与身份：
  - 数据缓存键为（解析路径、格式、options、渲染代际）；条目记录文件 stamp
    （mtime+size 或 missing/unreadable）、内容哈希、数据值或缓存错误。stamp 未变不
    重读；stamp 变且内容哈希相同只更新 stamp、不重新调用 reader；内容变才重新
    解析。错误按 stamp 缓存，文件变化/重开时重试。
  - pattern 缓存键是 `(:dsl 源码哈希 目标宽 渲染代际 数据指纹)`；数据指纹含每个
    声明的 id、解析路径、格式、options 和内容哈希/错误。源码解析和 intrinsic size
    不读数据，数据变化只会影响依赖它的图（DD1.2 的自动监视尚未实现）。
  - `clear-drawing-data-cache` 与 `invalidate-drawing-render-cache` 联动；
    `image-object-latex-asset` 的 DSL 导出传入对象的 data directory。
- 验证：
  - 新增 `code/eikon/tests/check-drawing-data.lisp` **34/0**：CSV/TSV 读取、引号/
    换行、无表头、类型/表头/列数错误；解析阶段不读缺文件、intrinsic size；for-each/
    expr 展开、文本/颜色/坐标、`xy-points`；展开后校验与形状上限；未知函数/变量/
    数据 id/列；数据缓存只读一次、mtime 变内容同不重解析、内容变重解析、跨绘图共享；
    pattern 键含数据指纹；根页面与 include 子页各自的数据目录。
  - 既有 image 检查通过：provider/SVG/DSL 42/0、render 6/0、image cache 16/0、
    image async 7/0、image 42/0、image APNG 51/0、sketch 30/0；静态
    `check-drawing-centered-math-font` 14/0。make test 388/0、typesetting 6424/0。
  - 说明：`check-eikon-image-formats` 在 clean HEAD（d000c333）也因无 style 页面的
    `OBJECT-NAME` 显示槽输出 NIL 失败，属于独立既有问题，未在本切片改动。
- 仍待：DD1.2 低频文件监视/自动重画、手动强制重读；DD1.3 导出依赖/哈希与
  `image-object-dependencies`/export-hash 接线；reader/表达式语法的作者效果确认。

## 9. 实施记录（2026-12-19）：DD1.2 文件监视与自动刷新

- 数据读取拆成两层缓存：
  - **文件快照** `*drawing-data-file-cache*` 按解析路径共享关键信息（stamp、内容
    哈希、原文、读取错误），同一文件被多个绘图/多个 reader/options 引用时只读一次。
    读取期间再次 stat；若仍在变化，重试一次，仍不稳定则不发布半读快照，等下一拍。
  - **解析值**仍按（路径、格式、options、渲染代际）缓存；stamp 变化但内容哈希相同
    只更新 stamp，不重跑 reader；内容变化才重新解析；解析/读取错误按 stamp 缓存。
- 活动依赖与 sweep：
  - `drawing-object-pattern` 在展开前把 image-object 的声明路径登记到弱哈希表
    `*drawing-data-watch-objects*`；对象被回收后记录可自然消失。
    `clear-drawing-data-watchers` 供模块卸载/测试清理。
  - `sweep-drawing-data` 对当前被声明的文件去重后每个只 stat 一次；
    `%drawing-data-file-refresh` 仅在 stamp 变化时读取，用内容哈希判断是否真正变化。
    只有内容变化、错误↔有效状态变化才调用 `refresh-image-object` 使依赖文件的对象
    失效；stamp-only 变化不使任何绘图失效。返回失效对象数。
  - 数据刷新不修改 document tree，不标脏、不进撤销；每次 sweep 只动匹配文件依赖的
    image-object。
  - 缓存、watcher 注册和 sweep 共用一把 `*drawing-data-lock*`；GUI DSL 图像本来就走
    异步解码，观察 tick 的 sweep 读取只发生在 stamp 变化时且有文件大小上限。当前
    sweep 在帧线程执行（同步读取变更文件），更细的异步/文件通知留待后续。
- GUI 接线：`document-watch-tick` 事件处理器增加可选
  `sweep-image-data-watches`（运行时查找 `EIKONAL.IMAGE:SWEEP-DRAWING-DATA`，
  GUI 不硬依赖 image）；有对象失效时对当前 frame 重画。`image` 未加载时返回 NIL。
- 手动重载：`clear-drawing-data-cache-for-source` 解析该 drawing 的声明并只清对应
  文件/解析缓存；`reload-drawing-at-point` 在 `refresh-image-object` 前调用它，强制
  重读该图依赖。`reload-all-drawings`/`invalidate-drawing-render-cache` 清全部数据
  与文件快照缓存。
- 验证：
  - 新增 `check-drawing-data-watch.lisp` **15/0**：内容变化只失效依赖该文件的绘图、
    无关绘图 pattern 键保持；stamp 变内容同不失效；缺失→出现→删除→恢复的错误
    占位与恢复；手动清 source 缓存强制重读；数据刷新不改 document revision/
    modified 标记。
  - 新增实框探针 `dev/probes/check-drawing-data-auto-refresh.lisp` **4/0**：live
    editor frame 打开数据绘图页面，改盘上 CSV 后等 watch tick，绘图 pattern 指纹
    更新且文档 revision 保持 0。
  - 既有 image 检查：provider 42/0、render 6/0、cache 16/0、async 7/0、image 42/0、
    APNG 51/0、sketch 30/0；静态居中数学字体探针 14/0；make test 388/0、
    typesetting 6424/0。
- 仍待：DD1.3 导出依赖/哈希与导出侧数据一致性；作者对监视节拍、同步读取策略及
  自动刷新样张的效果确认。`check-eikon-image-formats` 的既有 `OBJECT-NAME` 失败
  与数据源无关（clean HEAD 同样失败）。

## 10. 实施记录（2026-12-19）：DD1.3 导出一致性与依赖

- DSL provider 新增两个钩子：
  - `:dependencies` → `drawing-object-export-dependencies`：由模板声明解析数据文件
    的真实路径（不读文件）；`image-object-dependencies` 因此能看到所有数据文件。
  - `:cache-key` → `drawing-object-cache-identity`：源码哈希 + 当前数据内容指纹
    （调用数据缓存/内容哈希；缺失或解析失败会抛出，不会把旧内容身份当当前）。
- `image-object-export-hash` 将 provider 的 `:cache-key` 并入资源哈希；数据内容变化
  后同一 DSL 源码生成不同的资产名，不再复用旧资产。`image-object-latex-asset`
  先把身份计算错误转成 `IMAGE-EXPORT-ERROR`，DSL 渲染错误也明确转成该条件；数据
  文件缺失时在写资产前中止（旧资产名不会以新数据身份被引用）。
- 验证：新增 `check-drawing-data-export.lisp` **6/0**：
  - `image-object-dependencies` 含解析后的数据文件；
  - 同一数据重复计算的导出哈希稳定，数据内容变化后哈希变化；
  - 数据变化后资产文件名不同、资产实际内容不同（当前数据被用于导出）；
  - 数据文件缺失时导出明确报 `image-export-error`。
  既有 image 各检查、drawing 数据/监视测试与 make test 388/0、typesetting 6424/0
  通过。
- 已知限制（留给作者确认）：文件 stamp 目前使用 `file-write-date`（秒级）+ 大小/
  存在性；同一秒内等长改写可能不触发 stamp 变化，需要下一次元数据变化或手动重载
  才能发现。监视 sweep 目前在帧线程同步读取变更文件（文件有上限）；更细的
  子秒 stamp / 异步读取/OS 通知尚未实现。

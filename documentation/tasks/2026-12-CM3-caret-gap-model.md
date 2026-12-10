# CM3 光标缝隙模型：位置 / 几何 / 移动 / 编辑的一次性归一

> 状态：**完成**（2026-12-10）。T1–T5 全部落地；旧几何入口已删除，测试迁到新入口。
> 目标：把「文档位置 = 缝隙」补成完整契约，让光标只由**停靠点 + 版面行**决定；
> 删掉对象侧别、块路径光标、扁平/路径两套几何、六种边界猜测。
> 非目标：A 方案（把偏移改成字符原子序号）、bidi、前缀以外的虚拟文本、公式内部结构编辑。

## 0. 为什么必须一次做完

现状不是「某个坐标算错」，而是同一个问题有多个回答处：

- 对象之后的缝隙 `#(17 1)`：`document-position-from-path` 接受、fragment 切片接受、
  注解校验拒绝、`document-node-at-path` 答 NIL、几何/命中/移动完全不认识；
- 「光标在哪」还取决于 `caret-affinity`、`caret-goal`、`caret-prefix`、
  `caret-object-side` 四个窗格标志；
- 几何有两套入口（`layout-caret` / `layout-path-caret`），同一位置给不同 y；
- 「对象右边」有命中、移动、绘制、窗格侧别四份实现。

只要其中任何一处留着旧机制，行为就会重新分叉。所以本任务按「一个模型、五个切片、
每个切片在同一次提交里删掉被替代的旧机制」推进；**不留两套并存的中间态**。

## 1. 模型

### 1.1 文档位置（document position）

位置是节点树里的**缝隙**，不是字符：

```
位置 = (path, offset)
path = (c1 ... cn);  ci 是第 i 层容器里的子节点槽位
  非末段：0 <= ci < count(level i)
  末段：  0 <= cn <= count(level n)          ; cn == count 即「容器尾隙」
offset 只在 cn < count 且第 cn 个子节点是 text-run 时有意义：0 <= offset <= len
其余情况 offset 一律 0
```

- `cn == count` 是**合法位置**（容器末尾），不是「找不到节点」。
- `offset == len` 是兼容写法，规范化时折叠成 `(c1 ... cn+1, 0)`：
  这是「run 末尾写成下一个缝隙」的现行约定的唯一实现。
- **规范化是唯一的**：`document-position-canonical` 幂等，非法位置显式报错。
- 排序：按 `(path, offset)` 字典序；上述规范化保证同一缝隙只有一种写法
  （容器边界上的父子两个结构点仍不同，见下）。

**光标规范化**（只用于光标，不用于选区端点）：

```
caret-canonical(pos):
  pos := position-canonical(pos)
  while pos 解析到一个 block 节点且 offset = 0:
      pos := (pos.path ++ [0], 0)        ; 空块得到 slot 0 == count 的尾隙
  return pos
```

即：**光标永远不落在块路径上**，块开头折到它的第一个叶子缝隙；块末尾的尾隙保留
（它是块最后一行行尾，和父层「块之后」的缝隙不是同一个视觉点）。
选区/注解仍可使用块路径（它们选的是节点，不是点）。

### 1.2 光标停靠点（caret stop）

```
stop = (:document position)        ; 文档缝隙，可带 object internal
     | (:prefix position k)        ; 第 k 个字符位的行首生成前缀（节号/圆点）
```

- `position` 对 `:prefix` 是「前缀所在行的第一个文档缝隙」，前缀停靠位由
  `(position, k)` 定位，版面重排后仍然成立。
- `affinity`（软换行侧，NIL / `:next`）是 stop 的可选细化：同一个 offset 有两个
  视觉行时选哪一行。它不是位置。
- `goal-x` 是上下移动的瞬态策略，不属于 stop，存在窗格的移动状态里，任何非上下
  移动都清掉。
- `internal` 仍是文档位置的细化：只在位置解析到 inline-object 时有效；几何等同于
  该对象盒，删除等同于整个对象，选区交给对象自己裁剪。core 不解释它。

**唯一写入点**：`apply-caret`（位置、stop、goal、选区、滚动、重画）；外部入口
`set-caret` 只做规范化并清瞬态。`view-state-caret` 存 stop，不再存裸位置。

### 1.3 版面行（visual line）

行是位置与像素的唯一桥梁。**每个内容行盒携带两个文档缝隙**：

```
line-box: start-position, end-position     ; 顶层/块内/表格单元格内都如此
```

- 由排版引擎在成行时写入：行的第一个/最后一个内容盒给出 `(path, start)` /
  `(path, end)`（对象盒用对象路径 / `after-path`；文字盒用 `(path, start)` /
  `(path, end)`，并走 `position-canonical`）。软换行两侧共享同一个缝隙。
- 空行（连续 line-break）：`start = end = (后一个 break 的路径, 0)`；文档末尾空行
  用文档末尾缝隙。
- **包装行**（顶层行里只有一个 block-box 的外层行）不写位置（NIL），不进入内容行
  索引：它的内容在块自己的行里。这样「块路径光标」在几何层没有落点。
- `layout-content-lines`：按文档顺序收集所有带位置的行（含嵌套/表格内的行），
  缓存键 = layout 的 lazy tick；每项带绝对 y、ascent/descent、boxes、prefix box。
  用新的走盒器计算绝对坐标（现有 `map-box-tree` 对嵌套行不累加 line-box-y，不能
  直接用来建这个索引）。

### 1.4 几何

单一入口：

```
layout-stop-geometry(layout, stop) -> (values x y ascent descent boundary-p)
layout-line-index(layout, position, affinity) -> line
layout-gap-at-pixel(layout, x, y) -> stop            ; 命中
```

- 先在内容行索引里按缝隙二分（缝隙有序）；软换行边界两行都含同一缝隙，用
  `affinity` 选。
- 行内：文字盒按 offsets 插值；对象盒取盒左缘（`:document` 对象位置）或前一个
  内容盒的右缘（尾隙）；行首/行尾取第一个/最后一个内容盒的边缘（前缀不算内容）。
- `:prefix` 停靠点：前缀盒 + offsets[k]；y 取行。
- 命中：y → 行；x → 盒：
  - 文字盒 → `(path, start+column)`；
  - 对象盒 → `(object path, 0)`；
  - 前缀盒 → `(:prefix 行首缝隙, k)`；
  - 行内空白 → 该行最后一个内容盒之后的缝隙；
  - 空行 → 行的 start=end；
  - y 在行外 → 夹到最近一行（首/末行）。
- 删除 `layout-caret`、`layout-path-caret`、`layout-position-at`、`layout-path-at`
  及对象矩形/对象侧别的全部辅助函数。

### 1.5 移动

```
document-gap-prev(document, position) -> position | nil
document-gap-next(document, position) -> position | nil
```

递归定义（`prev-at-gap(container, slot)`）：

- 位置在 text-run 内、offset > 0：`(path, offset-1)`；
- 否则看 `(container, slot)` 这个缝隙：
  - `slot > 0`：取第 `slot-1` 个兄弟的**最后一个光标缝隙**——文字取
    `(sibling, len-1)`，对象/line-break 取 `(sibling, 0)`，块递归到它最后一个内侧
    缝隙；
  - `slot == 0`：容器是根就 NIL；否则看容器的前一个兄弟（同父层），没有就继续
    向上一层。这就是「从块首往左走出块」。
- `next` 对称：`slot < count` 取第 `slot` 个兄弟的第一个光标缝隙（块递归到第一个
  叶子缝隙）；`slot == count` 看父层下一个兄弟，没有就继续向上。

这一对函数取代：`%document-surface-move-left/right`、`%document-surface-move-path-position`、
`%document-first/last-leaf-position`、`%document-position-before-top`、
`%document-position-after-path`、`%document-text-end-before-break`、
`%document-text-start-after-break`、`%document-flat-line-break-range*`。

- 水平：先处理前缀停靠位（进入/退出/逐字符），再走 `gap-prev/next`；软换行边界上
  先切 `affinity` 再前进（同一个 offset）。
- 垂直：`layout-content-lines` 的相邻行 + goal-x → 命中；跨块/跨表自然工作，不再有
  `%document-surface-move-block-row`。
- 前缀：行首缝隙处按左进入前缀最后一个字符位；前缀内左右逐字符；最右一位按右回到
  行首缝隙；最左一位按左到上一行的最后一个缝隙。

### 1.6 编辑

- `document-replace` 接受**任意深度的同容器缝隙区间**；`document-insert` /
  `document-delete` 是它的两个退化形态（空区间 / 空节点表）。
  - `simple-document` 实现：定位区间所在的最近容器；把端点落在 run 内的部分拆成
    prefix/suffix；重建该容器；再沿祖先链重建到顶层，最后 `document-swap-node`
    换掉顶层节点。撤销记录仍是一条**顶层 `:replace`**，复用现有事务/撤销/注解映射，
    不改 undo 记录格式。
  - `text-buffer` / `text-document`：只有根级，嵌套路径报 boundary error（它们没有块）。
- 退格/删除由 `gap-prev/next` 推导：`[prev(caret), caret)` / `[caret, next(caret))`；
  **端点允许是对象/line-break/块边界**。区间必须同容器；跨容器的行为是结构命令
  （合并块），不在文本编辑里猜。
- 选中/复制/注解：沿用现有 path 端点与 fragment 嵌套切片；只把校验器换成同一个。
- `document-gap-atoms` 提供「这个缝隙左右各是什么原子」，删除/复制/诊断共用一处。

### 1.7 投影（不是位置）

- `node-plain-text` 只表示**内容文字**：text-run 原文、line-break 换行、block 拼接、
  inline-object 的「内容文字」——rich-text 返回它的文字，公式/图片返回空串。
  math 包的 `"$G$"` 迁到新的 `document-object-display-text`。
- 搜索/导出需要「渲染文字」时用 `document-rendered-text`（对象用 display text），
  与 plain text 分开命名、分开测试；不做渲染文字 ↔ 文档位置的换算（公式内部搜索
  不在本任务）。
- `document-character-count = length(document-plain-text)`，契约与实现一致。
- text-buffer 的「对象占 1 列」是**网格投影**，写进 §2.4 作为投影，不当第二套位置。

## 2. 可执行不变量

1. `document-position-valid-p` 全函数；`canonical` 幂等，非法输入显式报错。
2. `position<` 在规范缝隙上是全序；`gap-prev` / `gap-next` 互为逆（边界除外）。
3. 任意缝隙：`stop-geometry` 返回有限 x/y；`gap-at-pixel(geometry(stop))` 回到同一
   stop（软换行允许 affinity 双胞胎）。
4. 行索引：`start <= end`；相邻行 `end_k <= start_{k+1}`，取等仅限软换行。
5. 任意缝隙：`gap-atoms` 给出的左右原子确实夹住它。
6. `replace`：删掉区间再插回原节点，`document-shape` 相同；注解按现有映射还原。
7. `plain text` 与 `character count` 相等；rendered text 是另一个函数。
8. 光标 stop 不落在块路径；`internal` 只在对象位置；前缀 stop 只在该行有前缀盒时成立。

## 3. API 增删（文件级）

新增：

- document：`document-position-valid-p`、`document-position-canonical`、
  `document-position-gap-p`、`document-gap-prev`、`document-gap-next`、
  `document-gap-atoms`、`document-gap-container`；
  `document-replace` 嵌套实现（`simple-document`）；
  `document-rendered-text`、`document-object-display-text`。
- typesetting：`line-box` 的 `start-position` / `end-position`；
  `layout-content-lines`、`layout-line-index`、`layout-stop-geometry`、
  `layout-gap-at-pixel`、`layout-line-prefix-stops`。
- surface：`caret-stop` 结构（kind/position/prefix/affinity）；
  `apply-caret` 收 stop；`document-surface-stop-at-pixel`。

删除：

- document：`%position-in-document-bounds-p`、`check-slice-position` 的独立规则
  （委托同一谓词）、`objects-resolve.lisp` 里公式的 `node-plain-text` 覆盖。
- typesetting：`layout-caret`、`layout-path-caret`、`layout-position-at`、
  `layout-path-at`、`layout-path-object-rect`、`layout-path-line-prefix`（并入行索引）。
- surface：`document-surface-caret-object-side`、`-object-side-target`、
  `-block-content-object-rect`、`-object-on-caret-line-p`、
  `-inline-object-before-caret`、`+inline-object-caret-gap+`（位置避让）；
  `document-surface-caret-prefix` 槽；`canonical-document-position`（GUI）与
  `%canonical-document-position`（base）；`%document-surface-move-*` 旧移动族；
  `document-layout-has-blocks-p` 的命中分流；`%document-nested-sibling-nodes` 如
  可被通用 gap 选区替代则删。

## 4. 切片（每片可编译、可开窗；旧机制同片删除）

| 片 | 内容 | 主要文件 | 用户可见变化 |
| :--- | :--- | :--- | :--- |
| T1 | 位置代数：valid/canonical/gap-p/prev/next/atoms；五个校验器合一；契约写进 document-model.md；property test | `code/document/*`、`documentation/document-model.md`、`code/document/test/*` | 无（只换底层判定） |
| T2 | 行携带位置 + 内容行索引；stop 几何与命中；GUI 切换；删两套几何与对象矩形补丁 | `code/typesetting/*`、`document-surface-location/hit-test/paint` | 点击/光标几何按缝隙走；块路径不再是光标落点 |
| T3 | caret-stop 类型、prev/next 移动、前缀停靠位、垂直走行；删侧别/前缀槽/旧移动族 | `document-surface*`、`surface-packages`、`document-surface.lisp` | 对象左右/退格/跳行/节号行为统一 |
| T4 | 嵌套 `document-replace`；退格/删除的节点区间；选区/复制/注解；撤销 | `code/document*`、`code/base/document-session-*` | 对象可删、块内编辑不再只有 text 端点 |
| T5 | plain / rendered 投影分开；搜索/导出消费者；删剩余适配；CHANGELOG | `code/document`、math 包一个方法、搜索/导出调用点 | 公式文本不再进 plain text；搜索行为按 decide 执行 |

T1 纯层可先合；T2/T3 是同一次结构改动（改 `line-box`/`caret` 槽），需要重启；
T4 依赖 T1–T3；T5 最后。

## 5. 验收

纯层（`make test-fast` / `eikonal.document/tests`）：

- 缝隙枚举器：对每种形状（纯文本、嵌套块、空块、对象、line-break、表格）枚举全部
  缝隙，断言 §2 的 1/2/5/6/7。
- 跨后端：同一内容用 text-document 与 tree-document 读，文本 run 上的缝隙一致。
- 几何快照：合成版面（块、对象、前缀、软换行）逐缝隙的快照（x/y 四舍五入）。
- 往返：`gap-at-pixel(stop-geometry(g)) == g`。

活窗口（按 AGENTS.md，不开新门禁）：

- `dev/repro/2026-12-11-caret-gap.lisp`：`$G$` 标题（左/右/退格/点右侧空白/上下）、
  空块、行首/行尾、软换行、表格单元格、节号前缀。
- `mnd.eikon` 真窗口：G 标题、列表/引用块、长段落折行、表格；每种按 §5 矩阵走一遍。
- `check-caret-point` 仍绿（caret 行 == buffer point 行）。

行为矩阵（固定断言表）：

| 位置 \ 动作 | ← | → | ↑/↓ | 点击 | Backspace | Delete | 复制 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 文字内 | 前一字符 | 后一字符 | 邻行同列 | 落字符 | 删前一字符 | 删后一字符 | 文本 |
| 对象左/右 | 前/后一缝隙 | 后一缝隙/下一原子 | 邻行 | 选中对象 | 删对象 | 删对象 | 整对象 |
| 行首（有前缀） | 前缀末位 | 文字首 | 邻行 | 前缀位 | 结构命令/无操作 | 删行首字符 | 文本 |
| 空行 | 上一行末 | 下一行首 | 邻行 | 空行缝隙 | 删换行 | 删换行 | 换行 |
| 空块 | 块外前一处 | 块尾缝隙 | 邻行 | 块首缝隙 | 无操作 | 无操作 | 空 |

## 6. 风险与未决

风险：

- `line-box` 加槽、caret 换类型都是结构改动，必须重启；T2/T3 之间不承诺旧行为。
- 引擎里「包装行」和「内容行」的判定要覆盖代码块/表格/引用/嵌套列表；用几何快照
  锁住。
- 嵌套 `replace` 的注解映射：run 内偏移与兄弟下标两套规则要保留（现状是按节点
  下标平移），只把「端点可以是节点边界」补上。
- 旧会话快照里的 view-state 可能存块路径/块内偏移的光标：读回时统一走
  `caret-canonical`，不迁移数据。
- 5MB 文本/长页面：行索引与缝隙索引必须 O(log n) 且按 lazy tick 失效，不能每次
  按键全扫。
- 其他窗口正在改同一批文件（工作树有未提交改动）：开窗前先协调，不做 `git add -A`。

未决（默认取括号里的做法，有异议再改）：

1. 搜索是否匹配公式渲染文字（默认：`document-rendered-text` 匹配，命中高亮整个
   对象节点；公式内部搜索后续再做）。
2. 点击节号是否进入前缀停靠位（默认：进入，按前缀字符位；编辑命令仍只读）。
3. 块路径是否允许作为光标位置（默认：不允许，`caret-canonical` 折到第一个叶子
   缝隙；选区/命令仍可用块路径）。
4. T5 的 plain text 行为变化是否接受（默认：接受；公式不再贡献 `"$G$"`，搜索改走
   rendered text）。

## 7. 拥有文件

- `code/document/protocol-position.lisp`、`protocol-document.lisp`、`simple-document.lisp`、
  `simple-document-edit.lisp`、`fragment.lisp`、`annotation.lisp`、`invariants.lisp`、
  `packages.lisp`、`test/protocol.lisp`、`test/properties.lisp`
- `code/typesetting/box.lisp`、`engine*.lisp`、`line-index.lisp`、`query.lisp`、
  `query-paths.lisp`、`packages.lisp`、`test/query.lisp`
- `code/gui/clim-esa/document-surface*.lisp`、`document-editor*.lisp`、
  `document-surface-command-table.lisp`、`surface-packages.lisp`、`main-surface.lisp`
- `code/base/document-session-edit.lisp`、`document-session-positions.lisp`、
  `document-session-tree.lisp`
- `code/buffer/storage/text-document*.lisp`（只限投影/校验委托）
- `documentation/document-model.md`、`documentation/tasks/2026-12-CM3-caret-gap-model.md`、
  `CHANGELOG.md`

## 8. 结果

**完成情况**：T1–T5 全部完成，一次模型贯穿位置/几何/命中/移动/编辑/投影，旧机制
没有留在生产路径。最终验证：`make test-fast`（document 448+、typesetting 372+，
全绿）、`make test` 383/0、`make smoke` 22/0；探针
`check-caret-gaps` 10/0、`check-nested-edit` 8/0、`check-rendered-search` 7/0；
math `check-latex-export` 94/0、`check-markdown-math-resolver` 14/0；
eikon `check-sketch` 30/0、`check-eikon-format` 42/0。

**改了哪些文件（按切片）**：

- T1：`code/document/protocol-position.lisp`、`protocol-document.lisp`、
  `simple-document.lisp`、`simple-document-edit.lisp`、`fragment.lisp`、
  `packages.lisp`、`test/gap.lisp`、`document-model.md` §2.4.1。
- T2：`code/typesetting/box.lisp`、`metrics.lisp`、`engine-document.lisp`、
  `content-lines.lisp`（新）、`query.lisp`、`query-paths.lisp`、
  `line-index.lisp`、`packages.lisp`、`test/content-lines.lisp`、
  `test/query.lisp`、`test/incremental.lisp`、`test/snapshots.lisp`、
  `test/lazy.lisp`、`test/line-break.lisp`。
- T3：`code/gui/clim-esa/document-surface-caret.lisp`、`-location.lisp`、
  `-paint.lisp`、`-repaint.lisp`、`-hit-test.lisp`、`-motion-core.lisp`、
  `-path-motion.lisp`、`-inline-object.lisp`、`-surface.lisp`、
  `surface-packages.lisp`、`document-editor-commands.lisp`。
- T4：`code/document/simple-document-edit.lisp`、`simple-document.lisp`、
  `code/base/document-session-tree.lisp`、`document/test/nested-edit.lisp`、
  `dev/probes/check-nested-edit.lisp`。
- T5：`code/document/objects-resolve.lisp`、`protocol-nodes.lisp`、
  `protocol-document.lisp`、`packages.lisp`、`code/api/editor/packages.lisp`、
  `code/gui/clim-esa/isearch-document.lisp`、`document/test/text-projection.lisp`、
  `dev/probes/check-rendered-search.lisp`；跨仓：math `latex-export.lisp` + 两个
  check、eikon `anchor/navigation/generated/index/export-latex/image`、
  markdown `tree.lisp`、pdf `pdf-image.lisp`。

**删掉的旧机制**：`%POSITION-IN-DOCUMENT-BOUNDS-P`、`CHECK-NODE-BOUNDARY`、
`LAYOUT-CARET`、`LAYOUT-PATH-CARET`、`LAYOUT-POSITION-AT`、`LAYOUT-PATH-AT`（及
只服务它们的 `%TRAILING-CARET-X`、`%BLOCK-LINE-GEOMETRY`、`%PATH-FIRST-LINE`、
`LAYOUT-PATH-LINE-PREFIX`）、`CARET-OBJECT-SIDE`、`%DOCUMENT-SURFACE-MOVE-BLOCK-ROW`、
显示行/表格行路径、扁平移动、`%CARET-CELL-BY-PATH`、path-motion 的祖先链辅助。
旧几何测试改用 `test-caret`/`test-position-at`/`test-path-*` 兼容入口（只存在于
测试包），断言按新命中语义（夹到最近缝隙）更新。

**遗留**：无功能遗留。isearch 的渲染搜索对 >256 KiB 的 tree document 仍走分块
plain 扫描（增量渲染索引不在本任务范围）；块内跨容器的退格是 no-op，块合并留给
结构命令。

## 9. 进展（2026-12-10，未完成）

状态：**完成**。T1–T5 全部落地；T2 尾巴（旧几何删除、测试迁移）也已完成，
生产与测试都只走内容行索引/stop 几何。

- **T1（完成，提交 `feat(document): one gap algebra for positions`）**：
  `DOCUMENT-POSITION-VALID-P` 成为唯一判定，`FROM-PATH`/注解/片段/编辑原语都
  委托它；新增 `CANONICAL`、`GAP-P`、`GAP-PREV/NEXT`、`GAP-ATOMS`、
  `GAP-CONTAINER`；删 `%POSITION-IN-DOCUMENT-BOUNDS-P`、编辑侧重复检查与未用的
  `CHECK-NODE-BOUNDARY`。契约写进 [document-model.md §2.4.1](../document-model.md)。
  纯层 `code/document/test/gap.lisp` 枚举全部缝隙；`make test-fast` 文档套件
  448 项（原 231）、`make test` 383/0。
- **T2 第一半（完成，提交 `feat(typesetting): line positions and gap geometry`）**：
  `line-box` 加 `START-POSITION`/`END-POSITION`（成行时写；包装行 NIL；克隆行
  复制）；新 `content-lines.lisp`：`LAYOUT-CONTENT-LINES`（含嵌套行、绝对 x/y）、
  `LAYOUT-LINE-INDEX`（缝隙 + affinity）、`LAYOUT-STOP-GEOMETRY`、
  `LAYOUT-GAP-AT-PIXEL`、`LAYOUT-LINE-PREFIX-STOPS`；旧纵向索引改名
  `LAYOUT-PAGE-LINE-INDEX` 让出名字。测试 `typesetting/test/content-lines.lisp`
  对每个缝隙与旧 `LAYOUT-PATH-CARET` 等价（旧答不出的缝隙也要求有限几何）、
  像素往返、软换行 affinity、前缀停靠位；`make test-fast` 排版套件 372 项、
  `make test` 383/0。
- **T4（完成，提交 `feat(document): nested replace/edit inside one container`）**：
  `document-replace/insert/delete` 接受同容器任意深度；重建容器 + 祖先链 +
  `document-swap-node`（一条顶层 `:replace` 撤销）；注解按同容器先删后插映射；
  跨容器 boundary error；`text-document` 嵌套报错。tree backend 的整节点同容器
  区间直接走新实现 → 块内行内对象可删。测试 `document/test/nested-edit.lisp` 与
  `dev/probes/check-nested-edit.lisp`；`make test` 383/0。
- **T2 第二半 + T3（生产路径完成，提交 `refactor(caret): drive the surface from gap stops`）**：
  绘制/命中/拖动/左右/上下/退格/Delete 全部走 `LAYOUT-STOP-GEOMETRY` /
  `LAYOUT-GAP-AT-PIXEL` / `LAYOUT-CONTENT-LINES`；`CARET-OBJECT-SIDE`、
  `%DOCUMENT-SURFACE-MOVE-BLOCK-ROW`、显示行路径、扁平移动、`%CARET-CELL-BY-PATH`
  与 path-motion 的祖先链辅助都删除（约 −1480 行）。对象右侧成为真实缝隙。
  `dev/probes/check-caret-gaps.lisp` 10/0；`make test` 383/0、`make smoke` 22/0。
  遗留：`LAYOUT-CARET`/`LAYOUT-PATH-CARET`/`LAYOUT-POSITION-AT`/`LAYOUT-PATH-AT`
  已无生产调用方，纯层测试还引用，待迁移后删除。
- **T5（完成，提交 `feat(document): split content and rendered text`）**：
  `DOCUMENT-OBJECT-DISPLAY-TEXT` / `NODE-RENDERED-TEXT` / `DOCUMENT-RENDERED-TEXT`；
  公式与图片的 content 为空、display 为 `$…$`/alt；TOC/锚点/导出标题、Markdown 指纹
  改用 rendered；isearch 在 ≤256 KiB 的 tree document 上搜渲染串并映射回对象范围。
  测试 `document/test/text-projection.lisp`、探针 `check-rendered-search.lisp`；
  `make test` 383/0、`make smoke` 22/0；math 94/0 + 14/0；eikon 30/0 + 42/0。
- **T2 尾巴（完成）**：`LAYOUT-CARET`/`LAYOUT-PATH-CARET`/`LAYOUT-POSITION-AT`/
  `LAYOUT-PATH-AT` 及私有辅助从生产代码删除；`LAYOUT-LINE-EDGE-AT` /
  `-NEXT-ROW-START`（含 path 版）改用内容行索引；纯层测试通过测试包内的
  `test-caret`/`test-position-at`/`test-path-*` 兼容入口跑同一套 stop 几何。
  `make test-fast` 全绿、`make test` 383/0、`make smoke` 22/0。

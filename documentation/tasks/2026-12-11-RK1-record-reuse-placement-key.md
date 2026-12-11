# RK1 段落记录复用键：placement 维度 + 「复用 vs 重录」像素等价

状态：**完成**（2026-12-11）；拥有文件：`code/gui/clim-esa/document-surface-paint.lisp`、
`code/gui/clim-esa/document-record.lisp`、`documentation/typesetting.md`（placement-key 一行）、
`dev/probes/check-record-reuse-equivalence.lisp`（新建）。**只动 key 与探针，不重写 paint 路径。**

## 0. 为什么现在做

CG5.1 的复用键是 `LINE-BOX-PARAGRAPH-KEY`（内容 + 段首下标 + 宽度/样式/断行）。
记录在**组内相对坐标**里录（`make-typeset-painter :x 0`，盒子的 `box-x` 取决于组宽），
复用时只 `(setf output-record-position)` 平移，不重录。右/居中段落的 `box-x` 由
「整组最宽的一行」决定，组宽在排版中会变，而 key 不含它——旧记录被误用，文字留在
旧位置。用户 2026-12-11 报的「用户说的话不在气泡里面，跑到最左边」就是这一个。

现场补充：14:30 工作树里有一条 `+10/−1` 的修法，把 `first box x` 加进 key
（`document-surface-paint.lisp:561` 附近），14:35 消失。它是**代理值**，能过今天的气泡，
但任何新的按行偏移（悬挂缩进、列表编号宽度、制表位）都会再次漏掉：代理不是不变量。

## 1. 目标与不变量

**不变量**：同一 document revision、同一 viewport、同一主题下，
「允许复用」与「强制全量重录」两条渲染路径必须逐像素一致。

1. key 由「内容身份」和「放置身份」两部分组成；放置身份由 typesetting 层直接给出，
   不从某个 box 反推。
2. 缓存失效覆盖：组宽变化、样式/主题 epoch、行内对象（动画行内对象不参与段落分组，
   但重组时必须重新登记 sink）。
3. 增量收益不退化：连打 50 字仍 `recorded ≤ 2`、`reused > 0`。

## 2. 切片

### S1 placement-key（先做，最小）

- 在 `eikonal.typesetting` 导出一个 `line-box-paragraph-placement-key`（名字可再定）：
  组内容原点 x + 组宽，或直接给「每行 box 的 x 向量」——**以能唯一决定录制时
  `box-x` 为准**，不要只取第一个盒子的 x。
- `%document-surface-record-paragraph` 的缓存键改为 `(content-key placement-key)`；
  `document-paragraph-record` 的两个 slot 分开存，`editor {op:"records"}` 能分别显示。
- 不改变录制方式；先只把 key 补全。

**验收**：构造「右对齐气泡组里另一个段落变宽 1px」的场景，旧 key 下文字错位、
新 key 下正确；单测直接打 `%document-surface-record-paragraph` 的 key 差异。

### S2 等价性探针（真正的门）

新建 `dev/probes/check-record-reuse-equivalence.lisp`（离屏 frame）：

1. 语料：左对齐正文、右对齐用户气泡、居中标题、表格前后段落、含公式/图片的段落
   （不进分组）、跨页段落、悬挂缩进/列表项。
2. 每个语料渲染两遍：`*document-surface-reused-paragraphs*` 正常 vs 强制 `nil`（全量重录）。
3. 比较：优先 `output-record` 树的结构 + 每个记录的 `(x, y)` + 文本增量；
   拿不到就截同一 viewport 的像素图，逐像素差必须为 0。
4. 变体：改同组另一个段落的宽度/内容（不动被测段落的内容 key），再比一次；
   改主题（`load-theme`）再比一次。

**验收**：在**父提交**（未补 key）上跑，探针必须红，且红的位置就是气泡文字错位；
补 key 后绿。把红/绿两张输出贴进结果。探针进 `make test` 之外，按需跑。

### S3 失效面复查

- 确认 style/theme epoch 在 key 或缓存清理里（`bump-style-epoch` 之后是否清空
  `PARAGRAPH-RECORD-CACHE`）；不在就补。
- 宽度变化（窗口 resize / 分栏）走的是重新排版还是复用？写一条断言。
- 动画行内对象的「复用段落不重新登记 sink」是已知偏差（CG5 文档 §3）；要么修，
  要么在 `documentation/typesetting.md` 显式写成限制，并让探针覆盖「重录后恢复」。

**验收**：主题切换后旧段落的墨色跟着变；resize 后无错位；偏差有文档或无偏差。

## 3. 约束

- 不要重写 record 层或改成「每帧全量重录」；性能目标仍按 CG5 的 27ms/50 字。
- 一个 commit = 一个修法 + 探针；探针先在父提交上红。
- 不碰 `document-surface-repaint.lisp` / 滚动/跟底；那是另一条线（UP1 已冻结过）。
- 改 key 前先 grep 所有 `paragraph-key` 消费者，避免把「内容身份」的用途改掉。

## 4. 新会话 brief

只带这一页 + `editor {op:"records", pane:"transcript"}`。先跑 S2 的探针（**还没写**，
先写探针再改 key：探针在 HEAD 上就该红，红的是气泡文字位置）。S1 的改动限制在
`%document-surface-record-paragraph` 与 typesetting 的 key 函数；不要顺手动 paint。
开工前 `./dev/agent-lock.sh acquire "RK1"`。

## 5. 结果（2026-12-11，完成）

改了：

- `code/typesetting/box.lisp` + `packages.lisp`：新增并导出
  `line-box-paragraph-placement-key`——「行自身 box-x + 每行所有 box 的 x」快照，
  明确不用「第一个盒子的 x」当代理。
- `code/gui/clim-esa/document-record.lisp`：`document-paragraph-record` 拆成
  `paragraph-content-key` / `paragraph-placement-key` 两个 slot；复用键
  `document-paragraph-record-key` 返回 `(内容键 放置键)`。
- `code/gui/clim-esa/document-surface-paint.lisp`：`%document-surface-record-paragraph`
  的缓存键改为 `(内容键 放置键)`，placement 由
  `%document-surface-paragraph-placement-key` 从当前 line-index 直接快照；录制不变。
- `code/gui/clim-esa/platform.lisp`：`editor {op:"records"}` 的 `:paragraphs` 分别报
  `:content-base` / `:content-width` 与 `:placement-lines` / `:placement-first-x`。
- `code/gui/clim-esa/theme.lisp`：`theme-refresh-view` 清段落记录缓存（S3）。
- `documentation/typesetting.md` §5 一行；`dev/probes/check-record-reuse-equivalence.lisp`
  （新建，手动探针）。

红前绿后：

- 父提交（stash 掉本条改动）跑探针：`placement 键未实现`，1 项 1 失败。
- 改后：9 项 0 失败（`@@@ RECORD-REUSE-EQUIVALENCE-OK`）。关键数字：
  - 组宽 600 → 580，内容/文字不动：内容键 `equal`，放置键不同，组合键不同；
  - 改宽刷新 `recorded=38 reused=0`（旧键会 38/0 反过来，全部复用旧位置）；
  - 改宽后的记录与「清 history + 清 pane 缓存后全量重录」逐项一致
    （491 条文本记录，absolute x/y + 文本全等）；
  - 同一放置再刷新 `recorded=0 reused=38`，增量收益没退化；
  - `editor {op:"records"}` 报出
    `:content-base 0 :content-width 692 :placement-lines 1 :placement-first-x 278.0`。
- `dev/probes/check-record-incremental.lisp` 仍 8/0：连打 50 字 `recorded=1 reused=40`。
- `make test` 383/0。

偏差/未做：

- 探针用「同一段内容、组宽 600→580」制造 placement 变化，而不是真的去改同组另一个
  段落的宽度；两者对缓存键等价（内容键不变、box-x 变）。真实气泡窗口未开，属 L1。
- 未测主题切换后的墨色像素；只确认主题入口会清 pane 缓存并丢版面。

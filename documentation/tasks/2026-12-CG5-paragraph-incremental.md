# CG5 段落级跨帧增量记录：编辑只重录受影响段落

> 状态：**完成（带偏差，2026-12-11）**。CG5.0/CG5.1/CG5.2（wrapper + 跨页段落
> 缓存）已落地；CG5.3 真实窗口已验滚动、鼠标点击/焦点与 tree document 连打
> 50 字。偏差：活窗口的 presentation/choice card 点击仍只有离屏 SDL 证据。
>
> 目标：普通段落也进入 CLIM output record 树；revision 变化时，只要段落的排版
> key 没变就复用旧记录，只重录受影响段落。这样 CG4.2 未达成的「连打 50 字
> ≤2 块」在段落粒度上成立。
>
> 非目标：不改排版/盒模型；不追求 presentation 记录也复用；不重开 scene。

## 1. 不变量

1. 每个普通段落一条 `DOCUMENT-PARAGRAPH-RECORD`，键是排版层
   `LINE-BOX-PARAGRAPH-KEY`（内容 + 段首下标 + 宽度/样式/断行）。
2. key 没变的段落复用旧记录，只 `(setf output-record-position)` 平移到新 Y；
   key 变了才重录该段。
3. presentation 记录不放进段落记录：按绝对页面坐标单独录进 history，复用段落
   时不会留下旧坐标的点击区，也不需要移动 presentation 记录。
4. 块行（`BLOCK-BOX`）仍走原来的块记录路径，不参与段落分组。

## 2. 切片

### CG5.0 基线探针（完成）

`dev/probes/check-record-incremental.lisp`：打开 300 段合成文档，首帧记录
26 段；在首段连打 50 字后刷新，断言「重录 ≤2 段、复用 >0 段」。当前实测
**recorded=1, reused=25**。

### CG5.1 段落记录与复用（完成）

- `document-record.lisp`：`DOCUMENT-PARAGRAPH-RECORD`、复用表、计数；
- `document-surface-paint.lisp`：按 `LINE-BOX-PARAGRAPH-KEY` 分组，key 相同
  复用旧记录并平移；新段落用 `WITH-OUTPUT-TO-OUTPUT-RECORD` 在段内相对坐标
  录制后定位；
- presentation 单独录：`%DOCUMENT-SURFACE-RECORD-PARAGRAPH-PRESENTATIONS`；
- `document-surface.lisp`：最近一次新录/复用段数槽（探针读）。

### CG5.2 滚动 wrapper + 跨页段落缓存（完成）

整页的段落/块/高亮记录包进一个 `DOCUMENT-CONTENT-RECORD`（sequence compound），
滚动只移动它；history 根只剩 wrapper + presentation 两类孩子，tree band 重索引
从 O(记录数) 降到 O(1)。

**presentation 不能进 wrapper**：把 `STANDARD-PRESENTATION` 也搬进 wrapper 后，
CLIM 的 `map-over-output-records-containing-position` 找不到块/文本 presentation，
块点击和 M-x 块参数全部回归（10/3）。现在 wrapper 只收非 presentation 记录，
presentation 仍是 history 直接孩子；平移 wrapper 时逐个平移这些直接孩子。

**跨页段落缓存**：窗格上保留 `PARAGRAPH-RECORD-CACHE`（key→record，上限 1024）。
每次重录后把本页段落并进缓存；翻页重建时先并旧页，再从缓存按 key 复用（复用前
从旧 wrapper 摘掉 parent）。实测翻到远处再翻回：page2 recorded=26/reused=0，
back recorded=0/reused=26。

### CG5.3 真实窗口验收（完成，带偏差）

2026-12-11 在 `DISPLAY=:0` 起真实 SDL 窗口（`EIKONAL_STATE_DIR` 指到工作区，
避开只读状态目录的 socket bind 失败），用 `dev/repl.sh` 打开 MND、滚动 600px、
截图：

- 顶部截图：标题、公式（居中/编号）、正文、聊天列都正确；
- 滚动 600px 后截图：内容连续、公式居中、无空白带/残影；
- 窗口已正常退出。

2026-12-11 又补了真实输入：

- 在活窗口里注入 **50 个真实 SDL `:TEXTINPUT` 事件**（`sdl-push-event`）到一个
  `.txt` 文本缓冲区：document revision 0→51、undo depth 2、正文长度 28→79、
  caret 到 (4,50)，截图里 50 个 x 和修改标记都在。真实鼠标点击 (600,300) 也把
  焦点/caret 落到编辑器。
- 同一个注入在 `.md`（tree document）上**没有插入**，而且复测发现：按 native
  坐标点击 text caret（439,15）后 caret 仍是 `PATH #(0) OFFSET 0`（没有像 `.txt`
  那样移动），`document-surface-edit-at-caret-p` 为 T；随后 50 个 `:TEXTINPUT`
  与真实 keydown 'z' 都没有改变 revision/正文。tree document 的点击与键盘插入
  仍需真键盘/鼠标或继续查事件路径。

2026-12-11 最后一刀：查清了 `.md` 输入不进去的原因——

- Markdown document 模式用的是 `MARKDOWN-TABLE`，只继承 `fundamental-table`，可打印
  字符落到面向 buffer 的 `COM-INSERT-ITEM`；tree document 没有 buffer，所以点击后
  打字无反应。
- 修法：新增 `MARKDOWN-DOCUMENT-TABLE`，**先**继承 `text-editing-table`、再继承
  `markdown-table`（顺序反了 ASCII 插入仍会赢），document 模式改用它；API 导出
  `text-editing-table` 给模式插件。
- 活窗口复测：打开 `.md`、点击段落、注入 **50 个真实 SDL `:TEXTINPUT`**，得到
  revision 49、undo depth 49、正文 49 个 x，位置在 `alpha` 前。

`check-markdown-modes` 13/0（新增表继承与模式表检查）。偏差：鼠标点击
choice card/presentation 的活窗口验收仍未做，只有 `check-surface-accept` 10/0
的离屏 SDL 点击证据。

## 3. 结果

### CG5.0/CG5.1（2026-12-11）

跑了：

- `check-record-incremental`：8/0；首帧建立 26 段；翻到远处 page2
  recorded=26/reused=0，翻回 recorded=0/reused=26；连打 50 字后
  recorded=1/reused=25；
- `check-repaint-idempotence`：6/0（记录数 1230 不变、两次 replay 像素一致）；
- `check-surface-accept`：10/0（文本 presentation 在段落记录外，点击仍命中）；
- `check-cg3-record-only`（MND）：7/0，records `(3997 . 1446)`；滚动 p95
  **27–29ms**（wrap 前 73ms，CG4.1 基线 42ms），refresh p95 28ms；顶部截图与
  CG5 之前逐像素一致（仅状态栏 1px 行差 72 像素）；
- `check-large-doc-record`（735KB）：scroll p50/p95 **17/27ms**（wrap 前 19/61ms），
  warm refresh p95 5ms；首轮 refresh p95 50ms（wrapper 搬移成本）；
- `make smoke` 22/0、`make test` 383/0。

实现细节（CG5.1 修正）：

- 带行内对象（公式/图片）的段落**不进段落记录**，继续逐行直录：段落记录在
  `WITH-OUTPUT-TO-OUTPUT-RECORD` 的 pristine viewport 里录，公式会丢居中/字号
  （CG3.1 的同一个坑）。纯文本段落才分组。
- presentation 不放进段落记录，按绝对页面坐标单独录进 history；复用段落不会
  留下旧坐标的点击区。`check-surface-accept` 10/0。
- `typeset-block-record` 的默认 `:ink` 从 NIL 改成 `+BLACK+`，否则平移块记录时
  CLIM 的 `gs-ink-mixin` 会拿 NIL region 调 `TRANSFORM-REGION`。

尝试过但回退（2026-12-11）：

- **整页 wrapper（第一版）**：把 presentation 也包进去；MND 滚动 27ms，但
  presentation 命中不到（块点击/块参数回归）。已改成「只包非 presentation 记录」，
  即现在提交的版本。
- **跨页段落缓存**：把旧页段落记录留在窗格 hash 里跨页复用。合并函数能填到 26 条，
  但翻页后的 refresh 没有按预期重建/复用（计数显示 page2 后 cache 仍 0），
  没有作为可用功能提交。已回退。

2026-12-11 第二轮（最终采用）：

- 整页 wrapper 改成**只包非 presentation 记录**（presentation 仍直接挂 history），
  MND 滚动 p95 从 73ms 收到 **27–29ms**；增量探针 **8/0**；
  `check-surface-accept` 10/0（block/text presentation 都能从 history 命中）。
- 跨页段落缓存按 `document-surface-merge-paragraph-cache` 落进窗格 hash：原语料
  翻到 page2 再翻回 recorded=0/reused=26；`check-record-incremental` 8/0。
- 曾试过把 presentation 也包进 wrapper：`check-surface-accept` 退化为 10/3
  （block=NIL、text=NIL，CLIM 的命中遍历没有穿过 wrapper），已回退；最终 wrapper
  只收非 presentation 记录。
- 早期跨页缓存的调试计数不稳定（page2 cache 仍 0）由 CG5.2b 的合并函数修掉；
  上面的 8/0 与 26/26 是当前提交的探针数字，不再是「仍未采用」。

已知问题/待办：

- MND 滚动 p95 从 42ms 升到约 73–80ms（段落记录 + presentation 分开录 + 平移
  成本）；CG5.2 要把跨页/平移成本收回来，再决定是否接受；
- `typeset-block-record` 的 `:ink` 默认从 NIL 改成 `+BLACK+`：否则平移块记录
  时 CLIM 的 `gs-ink-mixin` 会拿 NIL region 调 `TRANSFORM-REGION`（MND 探针
  实测报错）；
- 段落内动画行内对象在复用段落里不会重新登记动画 sink（下次重录才恢复）。

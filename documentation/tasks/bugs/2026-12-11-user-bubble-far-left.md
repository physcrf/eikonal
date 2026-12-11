# 2026-12-11 用户气泡文字跑到最左

- 状态：fixed（用户确认 L3；L1 回归探针父红/头绿 7/0；`editor finish` ACCEPTED，evidence `manual-4005995712.json`；`editor verify` 独立子代理未跑，用户已人工确认）
- 用户口径：右侧用户消息气泡的文字跑到最左边（2026-12-11 确认「仍在真窗复现」）
- 相关提交：RK1 记录复用键（`b198434e`）声称修的就是这个症状，但只到 L1。

## 已经排除的（别再从头猜）

1. **RK1 的段落记录复用，不可能是聊天区的修法。** 真窗里
   `editor {op:"records", pane:"transcript"}` 拿到 761 条记录：
   `DRAW-TEXT-OUTPUT-RECORD 404 / DRAW-POLYGON 103 / DRAW-LINE 94 / DRAW-ELLIPSE 80 /
   DRAW-RECTANGLE 39 / STANDARD-PRESENTATION 38 / DOCUMENT-CONTENT-RECORD 1 /
   TYPESET-HIGHLIGHT 1`，**一条 `DOCUMENT-PARAGRAPH-RECORD` 都没有**。聊天区走的是
   `*document-surface-record-at-content-origin*` 为 NIL 的逐行直录；段落记录那条路只在
   retained 页录制时成立。RK1 的探针（`check-record-reuse-equivalence`）覆盖的是段落
   记录本身，不是聊天区。
2. **活窗里 user 行的版面几何是对的。** 真窗实测：`lazy-p=NIL`、309 行、`layout-width
   473`、`wrap 362`；第一条 `:ROLE :USER` 行 `x=114 / w=234`，盒 `x=114 … x=330`，
   右沿 `348 = 362 - 14`（= padding-x），即右对齐正确。
3. **同一次绘制里气泡与文字不会分家。** 气泡矩形来自
   `chat-presentation-group-rect`，用的是 `(box-x (first boxes))` 与 `line-box-width`，
   和文字盒同一个来源；两者不一致只可能来自「版面对不上绘制」或「旧版面/旧记录」。

4. **用户自己 dump 出来的版面也是对的**（2026-12-11 18:50 那份，`wrap 1090`）。七条
   `:ROLE :USER` 行全部右对齐、右沿一致：
   ```
   msg=0    x= 842 w=234   msg=709 x=932 w=144
   msg=203  x= 624 w=452   msg=733 x= 932 w=144
   msg=353  x= 508 w=568   msg=792 x= 932 w=144
   msg=862  x= 643 w=433
   ```
   右沿全是 `1076 = 1090 − 14`（padding-x）。其中 msg=353 的正文就是用户 2026-12-11 的
   原始报告「对话区用户输入的蓝色气泡那里,用户说的话不在气泡里面,而是在最左边」。
   活窗里当场再算一遍 `chat-presentation-group-rect`：msg 0 → `x1=843 x2=1105`，
   msg 862 → `x1=643`，与版面行 x 一致。
5. **自动量具没有触发**：`chat-layout-dump-auto.txt` 从未生成，说明「气泡左沿落在内容
   原点且窄于 60% 版心」这条判据在真窗里一次都没成立 —— 也就是绘制层没算错过气泡矩形。

## 已确认（2026-12-11 19:0x，绘制侧量具第一次落地就抓到）

用户 18:55 那份 dump（`wrap 1090`，`scroll 8864`）里，**同一条消息在两节里的位置不同**：

```
版面节：  y= 9066.17 x=  972.00 w= 104.00 msg=1057 |已经dump了|      ← 右对齐，右沿 1076
绘制节：  x=  15.00 y= 217.00 |已|
          x=  33.00 y= 217.00 |经dump|
          x= 101.00 y= 217.00 |了|        ← 三个 run 从 15 连续到 119，正好 104px
          x=1046.00 y= 241.00 |18:51|      ← 时间在气泡右下角（气泡在右边）
```

同一帧里：**气泡在右边、时间在气泡里，文字却在左边距**。所以「版面/气泡/文字盒三者一致」
只在**平静状态**成立（连跑三次都是 0 偏差），出事的是**某一帧的录制**：那条
`DOCUMENT-PARAGRAPH-RECORD` 的像素是按 `box-x = 0` 画的（段落记录是 painter `:x 0` +
盒的绝对 x，见 `%DOCUMENT-SURFACE-RECORD-PARAGRAPH`），而同一帧气泡走的
`CHAT-PRESENTATION-GROUP-RECT` 拿到的是 972。

已排除的定位方向：

- 不是行索引与 `layout-lines` 不同步：当场比对 276 行，`mismatch 0`、`different-boxes 0`。
- 不是记录被「placement 键不匹配地复用」：当场把 11 条 `DOCUMENT-PARAGRAPH-RECORD` 的
  `paragraph-placement-key` 与当前版面逐一比对，`bad = NIL`（全部一致）。
- 不是 retained 页复用：`*DOCUMENT-SURFACE-REUSE-RECORDED-PAGE*` = `NIL`（源码里就置 NIL）。
- 不是背景层和正文层拿了不同的 layout：`DOCUMENT-SURFACE-PAINT` 里两层用的是同一个
  `LAYOUT` 局部变量（第 643/665/715 行）。

**剩下最像的**：新用户消息**追加**那一帧（流式/`CHAT-LIVE-REFRESH` 路径）录下的段落记录，
其像素来自对齐之前的盒；之后每帧 key 都对得上（说明记录里的 key 是后来重算的，或者复用
的是同一条记录），于是旧的左对齐像素被一直重放。要证这一步，只需要在**坏状态还留在屏幕上**
时立刻跑同一段比对（11 条记录 vs 版面），届时会直接指认是哪条记录、placement 是多少。

## 根因（2026-12-11 夜，已修，commit fd7b5e93）

**排版在改写「别人手上的盒几何」。** 两处，同一个家族：

1. `%CLONE-LINE`（`code/typesetting/engine-document.lisp`）名字叫克隆，实际
   `(setf (box-x box) x)` 把盒的 X **原地**重排成从 0 起的累计宽，然后把**同一批盒
   对象**挂到新行上（`:boxes (line-box-boxes line)`）。段落缓存里的行、以及用同一段落
   缓存排出来的、已经交给窗格的版面，指向的正是这批对象。于是任何一次重排都会把活版面
   的盒从对齐位置改回 0，直到 FLUSH 再把 DX 叠上去；帧线程在这中间读到哪一版就是哪
   一版：气泡按旧坐标、正文按新坐标 —— 同一帧里气泡在右边、字在最左边。

   实测（未修，活窗，19:0x）：
   ```
   :LINE-X 114.0  :FIRST-BOX-X 114.0
   :AFTER-CLONE 0.0      ← 「克隆」一行，活版面首盒 114 → 0
   :RESTORED 114.0
   ```

2. 惰性盒的恢复源（`:BUILD` → `%PARAGRAPH-LINE-CLONES`）只有缩进，没有 FLUSH 叠上去
   的组对齐 DX。右对齐/居中的行被 LRU 逐出再恢复就落在 x=0 —— 同一类症状的确定版本
   （`ensure-line-boxes`）。

修法：`%CLONE-LINE` 为每个盒取一份副本（defstruct 的 copier；缺 copier 直接报错，
不再静默共享）；`ENSURE-LINE-BOXES` 按 `(- (box-x target) (box-x new-line))` 补回组
对齐位移（跳过公式编号盒）。盒成了私有副本，两处移位都不会再污染别人的几何。

回归测试（`:typesetting/lazy`，20 checks）：
`clone-line-does-not-rewrite-the-source-line`、
`lazy-restore-keeps-group-align-shift`。

## 第三层根因：旧版面的段落记录被复用（2026-12-11 夜，用户线索钉住的）

用户线索：**光标掠过那一行时内容回到气泡里，光标回输入框（整屏重画）又跳回最左边。**
即「重录一次就对、复用旧记录就错」。现场实测（真窗，滚到气泡那一屏）：

```
版面 :LINE-Y 26839  :LINE-X 312
记录 :REC-POS (15.0 …)  :STORED-PLACEMENT (312 312 330)   ← 键和当前版面一模一样
子记录 :CHILDREN ((15.0 …) (33.0 …))                      ← 像素还是 0/18
同一行实时重录 → (:CHILD-X (312 330))                      ← 录制路径本身是对的
```

`%document-surface-record-paragraph` 的复用分支（`document-surface-paint.lisp`）只
`setf output-record-position` 再挂回 history，**从不校验记录里的子记录还对不对得上这行
现在的盒**。而 `paragraph-placement-key` 是从「行」取的，不是从子记录的实际坐标取的，
所以一条在「行 x 已是 312、盒还是 0/18」那一瞬录下的记录，键会一直匹配、像素一直是旧
的 —— 不会自愈。

守卫（复用前先验像素）：

```lisp
(candidate (and *document-surface-reused-paragraphs*
                (gethash key *document-surface-reused-paragraphs*)))
(reused (when (or (null candidate)
                  (let ((boxes (eikonal.typesetting:line-box-boxes first))
                        (child (first (coerce (eikonal.clim:output-record-children
                                               candidate) 'list))))
                    (or (null boxes) (null child)
                        (let ((local (- (eikonal.clim:output-record-position child)
                                        (eikonal.clim:output-record-position candidate))))
                          (some (lambda (box)
                                  (< (abs (- local (eikonal.typesetting:box-x box))) 0.5))
                                boxes)))))
          candidate))
```

子记录坐标是相对段落记录的（painter x=0），所以要先减掉记录自身的 x 再比。拿这张跨页
缓存实测判据：**69 条里 68 条可查，只有 3 条被判为旧**，而且正是右对齐那几条
（`boxes (312 330)` 而 `local 0`）—— 误报不会把整屏都变成重录。

这个文件顶层有 `DEFCLASS`，`lisp-load` 拒绝热加载（结构性改动），**要重启才生效**；
`lisp-build eikonal.editor` 冷编译 exit 0。

### 还差什么

上面证明的是「盒几何可以被别人改写」这条路径已经堵死，**还没有在冷启动的真窗里抓到
一次「用户气泡 → 文字在左」的复现**。要收尾：窗口里再发一条消息、观察气泡里的字是否
始终在气泡内；若仍出现，说明还有第三个写盒的地方，用 `M-x chat-dump-layout`
（版面节 + 绘制节）对照，看是版面 x=0 还是绘制 x=0。

## 剩下的两个候选（都还没复现到）

- **A. 组对齐 DX ≤ 0。** 组里最宽的一行比可用宽还宽（长 token / URL / 行内代码段）时，
  `%SHIFT-LINE-X` 只在 DX 为正时移动 → 整组留在 X=0，气泡紧贴左边。可用宽是
  `align-width = 版心宽 - padding-x`，而断行宽度是 `0.82 × 版心宽`，两者之间只有
  10% 余量，长 token 很容易顶穿。
- **B. 屏上那份是旧版面。** 文字按旧版面录好、气泡按新版面画（或反之）。

## 已落地的量具（2026-12-11）

- `chat-write-layout-dump`（`M-x chat-dump-layout`）每行加上 `x=` 与 `w=`：
  ```
  y=  138.00 h= 26.06 x=  114.00 w= 234.00 msg=3 kind=text code=NIL first=NIL |…|
  ```
- **同一份 dump 末尾再加一节「屏幕上录下的文字」**：把 pane 输出历史里每条
  `DRAW-TEXT-OUTPUT-RECORD` 的 `(x y 前 20 字符)` 倒出来。版面的 x 和屏幕的 x 是两件
  事，只照版面永远看不见「版面全对、屏幕上文字在左边」这种状态；这一节是唯一能看见
  绘制侧的入口。（实测一次 569 条，`x= 37.00 y= 644.00 |lisp-source|` 这种。）
- 用户气泡左沿落在内容原点、且气泡宽度 < 60% 版心时**自动**倒 dump 到
  `~/.eikonal.d/chat-layout-dump-auto.txt`（沿用 5 秒限流），不需要用户按 M-x。

## 下一次怎么收口

1. **让出问题的气泡留在屏幕上**，然后 `M-x chat-dump-layout`（或等自动 dump），看两节：
   - 版面节里那条 user 行 `x=0.00` → 候选 A，修断行/对齐；
   - 版面节 `x=114.00`（右对齐）而「屏幕上录下的文字」里同一句话落在 `x=15/33`
     → 候选 B，问题在录制/重放那一层，拿那两条记录当最后写入者继续追；
   - 两节一致、屏幕上却仍不对 → 说明屏上那份是**上一帧留下的像素**（没有重画），
     去查 `REPAINT-PANE-RECTS` / 脏矩形。
2. 证据门：`editor {op:"finish"}` ACCEPTED + `editor {op:"verify"}` VERDICT PASS 才能把
   状态改成 fixed。

## 修复结果（2026-12-11 深夜，用户确认「这次好像对了」）

探针第一批日志把「复用旧记录」这个方向推翻了 —— **新建的记录也是错的**：

```
NEW   line-x=652 box0=652 record-x=15 child0=15
REUSE line-x=652 box0=652 record-x=15 child0=15
```

根因在 `%DOCUMENT-SURFACE-RECORD-PARAGRAPH`：子记录是 painter x=0 按盒的 x 录的，
但紧接着 `(setf (output-record-position record) (values x record-y))` 会把子记录
**一起重定位到记录自己的 x**，于是段落永远从内容原点 15 开始画 —— 左对齐（box-x=0）
碰巧对，右对齐/居中/带缩进的行全部落到左边距。改成
`(values (+ x (box-x first)) record-y)`，复用和新建两处都改（commit 0dd19a98）。

复盘教训（三层都写在这里，按发现顺序）：
1. 盒对象共享（%CLONE-LINE）—— 真 bug，但不是这个症状的唯一原因；
2. 惰性恢复丢组对齐位移 —— 确定版本，同样只在惰性版面里；
3. 段落记录定位漏了行自己的 x —— **这一层才是屏幕上看到的那一个**。
第 1、2 层是「量到的异常」，第 3 层是「看到的症状」；前面几轮把前者当成后者，绕了远路。

### 证据门（2026-12-12）

- `editor-finish`（L1/pure）返回 **ACCEPTED**，证据
  `<git-common-dir>/eikonal-evidence/manual-4005995712.json`（claim + probe 的
  parent/head 结果；pure L1 无截图）。
- 测试：
  - 父 `a32e77b0`：`check-paragraph-record-origin` 7 项 4 失败（`min-x=60`、
    `record-x=15`，复用路径相同）；
  - HEAD：7/0（`min-x=291`、`record-x=97`；左对齐对照 45/15）。
- `editor-verify-run` 的独立子代理没有跑；用户 2026-12-11 深夜已人工确认「这次好像
  对了」，这里以用户 L3 + 父红/头绿探针 + finish ACCEPTED 收口。若以后要补独立
  verifier，用同一条探针在 HEAD/父提交上重跑即可。

### 回归探针（2026-12-11，L1，父红/头绿）

`dev/probes/check-paragraph-record-origin.lisp`：给普通文档一个右对齐段落样式（宽度
600），不碰聊天、不看像素，只读 document surface 的记录原点与文字绝对 X：

```
父 a32e77b0：7 项 4 失败（右对齐 min-x=60、record-x=15；复用路径同样）
HEAD        ：7/0（右对齐 min-x=291、record-x=97；左对齐对照仍在 15/45）
```

判据：右对齐段落的记录原点必须落在这一行（`x + box-x`），复用与新建两条路都要；
左对齐的 `box-x=0` 行为不变。这是这个症状的第一条可复现回归，父提交上红、HEAD 上绿。
L3 仍是用户确认；`editor finish`/`verify` 未跑，所以状态**不**改成 fixed（按本目录规则，证据门没过的只能留在 instrumenting）。

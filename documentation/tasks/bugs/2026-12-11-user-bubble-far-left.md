# 2026-12-11 用户气泡文字跑到最左

- 状态：instrumenting（未修好，量具已落地）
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
- 用户气泡左沿落在内容原点、且气泡宽度 < 60% 版心时**自动**倒 dump 到
  `~/.eikonal.d/chat-layout-dump-auto.txt`（沿用 5 秒限流），不需要用户按 M-x。

## 下一次怎么收口

1. 复现（长消息/URL、拖动分隔条改聊天宽度、滚动回旧消息），然后看 auto dump 里那条
   `:ROLE :USER` 行：
   - `x=0.00` → 候选 A，修断行/对齐；
   - `x=114.00`（右对齐正确）但屏上文字仍在左 → 候选 B，查绘制与记录。
2. 证据门：`editor {op:"finish"}` ACCEPTED + `editor {op:"verify"}` VERDICT PASS 才能把
   状态改成 fixed。

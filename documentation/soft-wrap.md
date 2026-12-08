# 软换行：断行机会在布局层，不在 document（C1 设计）

> 状态：design（第一/第二切片 + 视觉行命令 `C-a` / `C-e` / `C-k` 已落地；CJK 禁则已落地）。
> 最后核对：2026-12-04（审计状态复核；`*document-surface-line-break*` 是开关，`layout-line-break` 只是缓存指纹）。
> 上位：[document-contract.md §6](document-contract.md)（「一行 = 一个节点」是**永久
> 边界**）、[status.md §3.1](status.md)。
> 任务：[Q1](archive/2026-11-archive-batch3.tar.gz) Q1-C1。

## 0. 一句话

**document 里一个源码行就是一个节点**（不塞 soft-break 节点、不做 per-character node）；
**「这一行在窗口里折成几行」由排版层算，view 只存宽度**。这样软换行怎么改都碰不到
document 的存储、位置与事务，也不会让 `C-a`/`C-e`/`↑`/`↓`/isearch 这些按行工作的命令
改变语义。

## 1. 现状（2026-11-16 复核）

| 层 | 现在怎么做的 | 出处 |
| :--- | :--- | :--- |
| document | 每个源码行投影成一个 `line-break` 节点收尾；长行仍是一个 TEXT-RUN | `code/base/text-document-edit.lisp`、原 `check-document-bypass`（已退役；400 字符一行仍一个节点，2026-12-04 复核） |
| 排版 | `typeset-document` 按节点切段，段内按宽度断行（`:greedy` / `:optimal`），几何落在 `line-box` | `code/typesetting/engine-document.lisp`、`check-typesetting-parity` |
| view | 每窗 `*document-surface-line-break*`（默认 `:greedy`）与滚动/光标；`layout-line-break` 槽只是版面缓存指纹 | `code/gui/clim-esa/document-surface.lisp`、`document-surface-layout.lisp` |
| 命令 | 视觉行映射（上下移动、行首行尾、C-k 杀一折）在 surface 里按 layout 行算 | `code/gui/clim-esa/document-surface-motion.lisp`、`document-surface-hit-test.lisp`、`document-editor-kill.lisp` |

结论：**断行机会已经在布局层**；开关是 `*soft-wrap-p*`（总开关）与
`*document-surface-line-break*`（`:greedy` / `:optimal`），断行规则单点在
`%breakpoint-at`，C-a/C-e/C-k 已按视觉行工作（§2.5）。原 `check-soft-wrap`（46 项）
已随 2026-11-23 门禁收缩退役，软换行/断行行为现由
`asdf:test-system "eikonal.typesetting"` 覆盖。

## 2. 设计

### 2.1 断点（break opportunity）由排版层产出

`typeset` 在把一段节点排成视觉行时，产出两种东西：

- `line-box`（跟现在一样：每个视觉行一个）；
- 视觉行 ↔ 源码位置的**软断点表**：每个视觉行记 `(起始节点下标, run 内偏移)`，以及
  这一行是从哪个断点开始的（`gap` / `space` / `cjk` / `hyphen`）。

断点规则集中在一个谓词 `%breakpoint-at`（`%break-opportunities` 是它的批量版，供最优断行用），按优先级：

1. 显式 `line-break` 节点（硬换行，必断，且不产生软断点记录）；
2. 空格/制表符之后（西文；空格留在前一行行尾，除非两端对齐把它拉宽）；
3. CJK 字符之间，按禁则：`，。、！？；：）」』】` 等收尾标点不起行，`（「『【` 等
   起始标点不收行；禁则在 `%breakpoint-at` 里**无条件生效**（2026-11-16 审查 §3.6）。
   不实现 UAX \#14 全表，也不做行首标点的宽度压缩；
4. 连字符后（`-` 后允许断，默认 NIL，先不做，留接口）。

**不做**：词内断行（hyphenation）、UAX \#14 全表、双向文本重排。

### 2.2 view 只存宽度

view 的职责收窄成：

- 存 `width`（窗格像素宽）、滚动、光标（document position）；
- 需要「视觉行」时问 layout：`layout-row-of-position` / `layout-position-of-row`。
- **不存**断点表：断点表是 layout 的产物，layout 缓存按 \`(revision, edit-epoch,
  width, metrics, style, line-break, justify, cjk)\` 失效（已经是这个 key）。

### 2.3 开关与回退

| 开关 | 默认 | 语义 |
| :--- | :--- | :--- |
| `eikonal.typesetting:*soft-wrap-p*` | `T` | NIL = 每个源码行只排一个视觉行（超宽就裁切，等价于「不软换行」） |
| `*document-surface-line-break*` | `:greedy` | `:greedy` / `:optimal` 选断行算法；surface 的 `layout-line-break` 槽只是缓存指纹，不是开关 |
| `C-x C-v`（line view） | 可用 | 直接回退到按 buffer 行的视图，与 surface 无关 |

**回退顺序**：`*soft-wrap-p* nil` → line view。两者都在，出问题不用改 document。

### 2.4 迁移步骤（每一步都能停）

1. **审计先行**（历史）：`dev/audits/check-soft-wrap.lisp`（≥ 20 项）曾锁住现状：一行一个节点、
   断在空格/CJK、`:none` 时视觉行数 = 源码行数、光标跨软断点往返、关掉之后与 line
   view 的行数逐行一致。
2. ~~集中规则~~（已落地，2026-11-05）：断行判断收进 `%breakpoint-at`（纯谓词）与
   `%break-opportunities`（它的批量版，最优断行用）；贪心改成**只在断点上换行**——
   溢出且当前盒不是断点时，退到本行最后一个断点把尾巴挪到下一行；整行没有断点才
   宽出去。注解切开的词（"al"|"pha"）不再从中间断开。
   实现上贪心**不预计算断点表**：800 条 × 1200 字的长会话里预计算会把首次排版从
   \~0.9s 拖到 \~2.1s，改为溢出时按需问 O(1) 的 `%breakpoint-at`。
   原 `check-soft-wrap` 30 → 37 项，变异种子 `greedy-wraps-ignoring-breakpoints`；
   2026-11-16 CJK 禁则 +3，到 46 项后随 2026-11-23 门禁收缩退役。
3. **视觉行命令**（已落地，2026-11-05；2026-12-06 改路径版）：`C-a` / `C-e` / `C-k`
   都问 layout 的 `LAYOUT-LINE-EDGE-PATH-AT` / `LAYOUT-LINE-NEXT-ROW-START-PATH`
   （见 §2.5），没有另建软断点表 —— 断点表是「按需查询」而不是缓存，宽度一变换行就
   重算，不会和 layout 缓存打架。
4. **性能回归**：`check-layout-perf` 里加一条「`*soft-wrap-p*` NIL 与 T 的排版耗时差
   ≤ 10%」（关掉软换行不该更慢）。

第一切片 = 第 1 步（本文件 + 审计 + 开关文档），**不动存储、不动引擎行为**。

### 2.5 视觉行命令（C-a / C-e / C-k）

- `LAYOUT-LINE-EDGE-PATH-AT`（`code/typesetting/query-paths.lisp`）回答「这个 document
  位置所在的视觉行，行首/行尾各是哪个 **path+offset** 位置」：行首取这一折第一个盒的
  起点，行尾取最后一个文字盒的 end（行尾被裁掉的空白不算）。块内光标也按这一折回答，
  不会把块当成一行、折成块首。老接口 `LAYOUT-LINE-EDGE-AT` 返回块内局部 node-index，
  只保留给扁平调用点。
- `C-a` / `C-e` 在 surface 上先问它；没有版面（或版面里找不到光标）才退回按源码行算。
  行首还会把 `DOCUMENT-SURFACE-CARET-AFFINITY` 记成 `:NEXT`：CJK 断行两侧共用一个
  document 位置时，光标画在这一折的行首而不是上一行行尾。
- `C-k` 从光标杀到这一折行尾；光标已经在行尾时：中间隔着软换行空白就删掉它（把下一折
  接上来），CJK 断行两侧共用一个位置、没有空白可删就**什么都不做**，最后一折才回到
  源码行语义（连换行一起杀）。命令从 `document-editor.lisp` 拆到
  `document-editor-kill.lisp`（LF1 ratchet）。
- **位置语义不变**：这些命令只是「把视觉行映射成两个 document 位置」，document 仍是一行
  一个节点，撤销/注解/选区拿到的还是原来的位置。
- **块内段落同样折行**：引用/列表/卡片里的长段落也是同一个源码行折成多折。路径版
  `LAYOUT-PATH-CARET` 与扁平 `LAYOUT-CARET` 一样报 `BOUNDARY-P`、接受
  `:PREFER-NEXT-LINE`；块内上下移动、点击/拖动定侧都走这一套（2026-12-08 复查前
  路径索引是倒序、块内点击把侧清成 NIL）。
- **光标在 `line-break` 节点上时仍走源码行语义**：这种位置就是「上一行行尾」，C-a/C-e/C-k
  的旧基准（`check-document-editor-window` 的 C-k 用例）按它定，视觉行映射只处理文本里的
  光标，不覆盖这个边角。

## 3. 为什么不是「把软换行放进 document」

document-contract.md §6 已经把「document position 级软换行」写成永久非目标，理由复述：

- 位置语义会分裂：同一个 `(节点下标, 偏移)` 在 document 与视觉行里指两处；
- 事务/撤销/注解的范围会依赖窗口宽度 —— 窗口一变，历史就不可复用；
- 聊天折叠/选择用 `(消息下标 . 偏移)`；块内位置已收成 document 路径
  （[UD1](archive/2026-11-UD1-unified-document.md)，块级结构，不是软换行）。无论哪种，软断点进
  document 都会让坐标与窗口宽度绑定。

断行是**显示**问题，不是**内容**问题；把它放进 layout 才符合 document-first 的分层。

## 4. 验收

- `asdf:test-system "eikonal.typesetting"` 覆盖断点/软换行（原 `check-soft-wrap` 46 项已退役）；
- `:none` 与 `*soft-wrap-p* nil` 两条回退路径都有断言；
- 关掉软换行后，surface 的视觉行数与 line view 逐行一致（同一份文本、同一宽度）；
- 性能回归 ≤ 10%（`check-layout-perf` 记录）；
- 不改 `document-*` 协议、不改位置语义、不动 `code/document/`。

## 5. 不做什么

- 不做 per-character node、不做 CRDT、不动存储层；
- 不做完整 UAX \#14、不做双向文本、不做词内断词（hyphenation）；
- 不把软断点写进撤销历史或注解范围。

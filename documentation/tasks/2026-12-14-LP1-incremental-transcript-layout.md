# LP1 转录区增量版面：只重量改动过的消息尾部

> 状态：design；登记 2026-12-14。未开工，本文只登记目标、口径与验收方式，不当成已实现。

## 1. 为什么

用户 2026-12-14 报「刚启动 eikonal 的时候输入框会很卡顿，打字都卡，等一会就好了」。
在 frame 线程上实测（冷启动 `boot-4006206531`，对话区 2181 条记录）：

| 干什么 | 耗时 |
| --- | --- |
| `refresh-chat-transcript :full t`（重建 document + 整段重排 + 重放） | 282 / 225 / 229 ms |
| `chat-transcript-surface-refresh`（内容没变，走缓存 document） | 222 / 196 ms |
| `chat-transcript-surface-document`（投影） | 89 ms |
| `document-surface-repaint-rect`（整块只落笔） | 38 / 55 ms |
| `document-surface-layout`（版面缓存命中） | 3 ms |
| `update-chat-transcript-buffer` | 0 ms |

结论：**一次整段刷新 ≈ 200ms，其中投影 ≈89ms、重放 ≈100ms，真正的版面缓存是命中的**。
输入框回显与对话区刷新同在 frame 线程上排队，所以启动那几趟刷新把按键堵在后面。

已做的两步（提交 `bb24d69c`、`ebcb6ad4`）只处理**重复**：内容指纹没变就直接返回
（父提交 304ms → HEAD <15ms），`enable-chat-transcript-surface` 里多出来的那次
`redisplay-frame-pane :force-p t` 删掉。**内容真变时仍然是全量**：追加一条消息，投影和
重放都按整篇走一次。

## 2. 目标

内容变一次（追加一条消息、折叠一条）时，代价随「改动的尾部」走，而不是随「整篇消息数」
走。判据（对话区 2000 条消息）：

- 追加一条消息后的一次刷新 **< 50 ms**（现状 ≈190 ms）。
- 折叠/展开一条消息 **< 50 ms**。
- 切会话、回合收尾重新分块（`FULL`）允许保持现状的全量。

## 3. 切片（建议顺序，未开工）

| # | 切片 | 目标 | 落点 |
| - | --- | --- | --- |
| LP1.1 | 投影增量化 | `chat-session-document` 只重投影「变了的那条及其后」，前面的节点原样复用；需要会话侧提供一个便宜的「从第几条开始变了」的水位 | `code/chat/`（投影）、`code/gui/clim-esa/chat/chat-transcript-follow.lisp` |
| LP1.2 | 重放增量化 | `document-surface-refresh` 已知「前 N 行没变」时，只擦/重放变动行以下的带（band）；上面的像素直接保留 | `code/gui/clim-esa/document-surface-paint.lisp` |
| LP1.3 | 启动首帧 | 冷启动首次恢复只在窗口可交互后画一次；恢复期间不排刷新 | `code/gui/clim-esa/chat/chat-transcript-follow.lisp` |

> 依赖：LP1.2 要改 `document-surface-paint.lisp`，与正在打的 `20261214-100923-5726`
> （残影）同一个文件。按 [README §1.1](README.md) 的共享文件规则，先做 LP1.1/LP1.3，
> LP1.2 等那张票收口后再开。

## 4. 口径与风险

- **不要第二份内容真相**：水位由会话侧给（追加/编辑时累加），界面侧不自己扫消息列表。
- **折叠是界面状态**：折叠变化必须能被水位表达（消息对象的 fold key 变了 → 水位后退到
  那一条），否则 Tab 之后不重画。现状靠 `chat-transcript-content-key` 里的展开条数兜底，
  LP1.1 之后这条兜底要改成显式的「折叠脏」标记。
- **重放增量化会碰残影面**：滚动/擦除的老坑（`document-surface-display` 按 draw-y 直画）
  在这里会被放大 —— 任何「只画一段」的改动都必须同时说清楚被保留的那部分像素为什么还
  是对的。记录级的 band（按输出记录只重放改动段）优先于裸像素保留。
- **不要回退到每滚动一格全量重画**：`3c6719cb` 已经证明过那会让滚轮卡顿（后来被
  `7a03ed10` 回退）。

## 5. 验证

- 探针：扩 `dev/probes/check-transcript-refresh-skips-unchanged.lisp`，加两条判据：
  2000 条消息的会话里**追加一条后的一次刷新 < 50ms**、**折叠一条后的一次刷新 < 50ms**；
  父提交上必须是红的（现状 ≈190ms）。
- 回归：`make test`、`make test-fast`；活窗口里 L3 复核「冷启动后头几秒单键延迟 p95
  < 50ms」（同票 20261214-110957-7063 的验收口径）。
- 图像类判据（残影、错位）必须配 live 截图 + 真实按键/滚轮，offscreen 探针只算 L1。

## 6. 结果

未开工。

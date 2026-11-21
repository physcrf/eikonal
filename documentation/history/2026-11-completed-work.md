# 2026-11 已收口工作记录（DS1 / WB1 / UD1）

> 状态：archive；2026-11-10 从 [status.md](../status.md) §3.1 拆出，保留原文。
> 记录 document 单一存储（DS1）、词边界（WB1）、统一 document 模型（UD1）的
> 收口过程、基准与判据；当前状态与残余缺口见 [status.md](../status.md) §3.1。
> 任务/判据正文在 [DS1](../archive/2026-11-archive-batch2.tar.gz)、
> [UD1](../archive/2026-11-UD1-unified-document.md)、
> [WB1](../archive/2026-11-archive-batch2.tar.gz)。

- **单一存储（DS1，已完成 2026-11-10）**：目标 D 已由 G0 决策立项
  （[document-contract.md](../document-contract.md) §6.1）：去掉 cluffer，document
  节点树做唯一存储；P0–P4 全部落地，cluffer / standard-buffer / document-adapter /
  document-edits / stealth-mixin 均已删，门禁 127/127。下面是收口过程记录。
  P0 已完成：cluffer 基线、调用点盘点、决策修订（见
  [DS1](../archive/2026-11-archive-batch2.tar.gz) §5/§6.1）。P1 已完成：`text-document`
  backend（行级存储 + 行索引 + interior 文本编辑）与 413 项 conformance 全绿，
  G1 通过；100k 行基准（打开 24ms、插入 10.6ms、RSS 500MB、启动 2.9s）优于
  cluffer 基线。P2 第一片（2026-11-09）：后端中立访问器
  （`cursor-line-number` / `cursor-column` / `buffer-line-count` /
  `buffer-line-string` / `buffer-error-p` / `cursor-buffer` /
  `buffer-line-width` / `buffer-line-items` / `cursor-before-p` 等）落地，
  base completion 系列、全部 GUI 文件与 rich-text 改走访问器；文件元数据也收进
  `buffer-filepath` 等。应用层直接 `cluffer:` / `buf:` = 0，整体 239 → 100
  （只剩 text-editing 引擎 34 与 base 后端 66）；下一步是 P2 主体 document cursor
  （`edit:point` 仍是 cluffer cursor）。P2 第四片：document cursor 垂直切片落地
  （`document-cursor` + `document-cursor-edit`，131 项与 cluffer 对拍含 1000 次
  随机编辑）；P2 出口判据达成（应用层 cluffer/buf = 0，completion/isearch/
  kill-ring/word-motion/file-io/platform-* 全绿）。text-editing 引擎仍有 493 处
  `c:` 昵称与 word/单位/`perform` 的 document 方法，和 standard-buffer 切换一起
  在 P3 处理。

- **P3 第一片（DS1，2026-11-09）**：`text-buffer`（正文存 text-document 的 buffer）
  落地，`buffer-text`/`write-buffer-to-stream` 改成 document 可实现的 generic；
  session-edit/undo/redo、只读、改动标记、document 形式、100k 行写回都通过 44 项
  审计；text-buffer 还带懒建 site（`edit:point`/mark/insert-items/move-cursor-to-line
  可用）。消费者里「buffer backend」的 `standard-buffer` 判断改成 `base:buffer`
  （with-current-cursor / platform / document-surface / main-surface / editor-tools /
  caret），并新增 `document-position-line-column` generic。文件 I/O 也已跑通：
  `fill-buffer-from-stream` 有 document-cursor 方法，`read-path-into-buffer` /
  `write-buffer-to-path` 在 text-buffer 上做完整往返（check-file-io 新增一段）。
  decorations/annotations 也统一了（decorations 当 truth、document-annotations
  投影；编辑后同一组 line/column 映射）。**所有 `:TEXT` 文件**（含未知后缀/无模式）、
  scratch、初始窗格、autosave 恢复、聊天输入/help/transcript、包菜单都已切到
  text-buffer；Markdown/.eik 由 tree document 路径打开。text.editing 的 item 移动/
  注释原语已对 document cursor 实现，打开文件/恢复快照/帮助渲染会挂起命令的跨文档事务。
  P3 基准：100k 行 text-buffer 打开 27ms、排版 1,417ms、启动 3,288ms（cluffer
  7,171ms）、全 GC RSS 500MB，均在 §5 门槛内。GUI isearch 是 buffer-text
  扫描（54ms，三个后端相同），旧 `EDIT.SEARCH` 引擎已在 P4 删除。
  P4 已完成：默认空缓冲区走 text-buffer（`make-empty-standard-buffer` 是兼容别名）；
  `standard-buffer` / `document-adapter` / `document-edits` 删除；`cluffer/` 与
  `eikonal.cluffer*` 系统删除；text-editing 的 `c:` 引用归零；`stealth-mixin/`
  删除，文件元数据成为 `base:buffer` 的槽；expression/case 死命令与旧 search
  引擎已删。全部审计（127）迁到 text-buffer 或删除纯对照项；对象节点可进
  text-document（混合行编辑、对象 fragment、.eik 文件缓冲区），legacy
  `:DOCUMENT` 读入 text-buffer。

- **词边界（WB1，已完成 core，2026-11-05）**：`next-word-boundary` 统一 C-左/右、
  C-S-左/右、`M-@`、`M-d`/`M-BS`；默认 Unicode provider（中文按字、中文标点是边界，
  组合字符/emoji 不拆簇），document/buffer 两个适配器。Stage 3 的 `:code` / `:path` /
  `:cell` provider 与 Markdown 围栏切 `:code` 已落地；Stage 4 的 mode provider 与
  `:subword` 已落地，具体语言分词器包按文档口径留在独立包。**剩余**：20k 行单次
  C-右的性能预算未做（见 [WB1](../archive/2026-11-archive-batch2.tar.gz) §10.4）。

- **统一 document 模型（UD1，已完成，2026-11-05）**：Stage 0–5 全部落地。
  - 位置：`document-position` = 路径 + 偏移（扁平构造只作兼容），layout 盒、caret、
    hit-test、选区、注解、undo 都走路径（`check-document-paths` 44 项）。
  - Markdown：`:MARKDOWN-TREE` 默认，`markdown-document` 只剩渲染投影；块/单元格
    带 raw span，未编辑文档逐字节往返（CRLF/BOM 原样），编辑只重写被碰块
    （`check-document-unification` 37/37）。
  - 渲染：`block-box` / cell box 带路径，`paint-block-frame` 统一代码卡/引用/表格；
    聊天代码与表格是 block 节点，不再摊平后按属性反推。
  - 编辑：`.md` 默认树文档，代码块/表格单元格可直接编辑；任务框、表格结构、Tab 换格、
    复制代码块、插入块、另存都走 session 事务；`check-block-edit-fuzz` 109 项覆盖随机
    编辑、逐字节撤销与重做。
  - 清理：旧摊平表格、聊天属性反推、`EIKONAL_MARKDOWN_TREE` 开关、markdown 旧 span
    结构命令（`structure.lisp`）已删；`base-index` 复核为 typesetting 参数保留。
  - 残余：树文档 IME 与搜索（块内命中）已有单测（W2，2026-11-06：
    `check-document-surface` 108→125 项）。`visual-baseline` 的 12 张 heading/emphasis 已按行内
    chip 改动重建（2026-11-06，见 §1）。细节与判据见
    [UD1](../archive/2026-11-UD1-unified-document.md) §10。



# O · 大文档中段编辑延迟（P0）

> 状态：**completed**（2026-12-04；O0/O1 落地并复测，O2 条件项未做，O3/O4 未做，
> 边界在 §8 写清）。来源：2026-12-04 对 40MB 中文大文档“可编辑”的复核。L 线按
> “打开/保存/不 OOM”判据 completed；本线补“中段键入”这条判据。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件（开窗时补）：
> `eikonal/code/document/simple-document-edit.lisp`（run 内编辑的原地合并）、
> `eikonal/code/base/document-session-tree.lisp`（顶层纯文本编辑路径）、
> `eikonal/code/gui/clim-esa/document-surface-layout.lisp`（revision 全量重排入口）、
> `eikonal/code/typesetting/engine-document.lisp`（段落缓存/key/克隆）、
> `eikonal/dev/bench/`、`eikonal/dev/checks/check-document-model.lisp`、
> `eikonal/documentation/{tasks/O-large-edit-latency,eikon-mode,typesetting,status}.md`。
> **不要**碰 `eikonal.math`、page codec 等并发改动；开窗前先隔离。

## 1. 一句话

**40MB 页的“打开/保存/看”已承重；“中段键入”不是。** 同一份 40MB flat 页，
在开头/中段键入一个字符后重排要 **5.0s / 2.5s**；只有末尾键入是 82ms。

## 2. 现状与证据（2026-12-04，当前 HEAD）

测试形状：`.eikon` 单页、1,400 段 × 10,000 中文字（约 42MB），扁平顶层字符串 +
`:line`；SBCL 2.6、1GB 堆、固定度量 `make-fixed-metrics`、宽 800。

| 操作 | 结果 |
| :--- | ---: |
| 首排（1 次） | **5.05–5.18s**，280,001 行 |
| 第 0 段键入 1 字 + 重排 | **5.04s** |
| 第 700 段键入 1 字 + 重排 | **2.54s** |
| 最后段键入 1 字 + 重排 | **82ms** |
| 顶层中段插入 1 个 text-run + 重排 | **3.81s** |
| 末尾追加 1 个 text-run + 重排 | **50ms** |
| 合成 block 页（1,400 block × 10k 字）段内编辑 + 重排 | **18ms**（仅作对照，不能代表证据页） |
| 惰性盒 ensure | p95 23–31ms，max 0.22–0.28s |
| 保存 / 重开 / autosave | 69–70ms / 403–425ms / 42MB 62–76ms |

session 键入前节点数 2800；第 0 段键入后 **2802**（前缀 + 插入 + 后缀三个顶层
text-run），第 700 段再键入后 **2804**——顶层节点数随每次普通键入 +2。

证据页的真实形状与测试一致：`eikonal.wiki/convert.lisp` 把 OCR Markdown 写成
heading + 顶层字符串 + `:line`，不是 block 包裹的段落（见
[convert.lisp](../../../eikonal.knowledge/eikonal.wiki/convert.lisp)）。

## 3. 根因

1. **顶层纯文本编辑拆节点**：`document-session-tree` 的段内编辑对顶层 text-run
   没有“合并成一个 run”的路径，拆成 prefix/insert/suffix 三个顶层节点。
2. **段落缓存 key 含绝对 base**：`%paragraph-key` 含段首在 document 的绝对下标；
   插入点以下所有段 base 平移，全部 cache miss（D8 为 line-box 的
   `NODE-INDEX`/`PATH` 正确性保留绝对 base 的已知代价）。
3. **每次 revision 全量 typeset**：`document-surface-layout` 在 revision 变化时调
   完整 `typeset-document`；即使命中段也要逐行克隆 280k 行（末尾编辑 82ms 就是
   这个底噪）。
4. **first layout 仍是段级造盒**：lazy 只是“造完再剥”，没有视口级退路（L5 已接受
   5.3s，不在本线强改）。

## 4. 目标与非目标

### 目标

- 40MB flat 页在中段/开头键入 1 个普通字符后，重排 p95 **≤150ms**（1GB 堆）；
  末尾不慢于当前 82ms。
- 普通纯文本键入不再增加顶层节点数（无 attrs/对象的 run 合并）。
- 20MB/4MB 现有路径不回退（不慢 >20%）。
- 有可复现的 `large-edit-latency` 基准（O0 落地后加目标）；数字进 L/O 结果与 status。

### 非目标

- 不做 40MB **单段**可编辑（仍只读，L4 决定）。
- 不做 183k 页/2GB 承诺。
- 不做视口级首排（L5，条件阶段）；不重写排版引擎。
- 不为了速度放宽段落/元素守卫。

## 5. 任务拆解

### O0 · 基准与基线（P0）

- [ ] 新增 `dev/bench/eikon-large-edit-latency.lisp` + `large-edit-latency` 目标：
      构造 40MB flat 页，测首排、第 0/700/末段键入 1 字后的重排、顶层中段插入、
      末尾追加；打印 `@@@ EIKON-LARGE-EDIT ...`。
- [ ] 记录当前数字到本文件 §8（5.04/2.54/0.082/3.81s；2800→2802）。
- [ ] 同时记录节点数、行数、RSS，防止“变快但结构变了”。

### O1 · 顶层纯文本原地合并（P0）

- [ ] `document-session-tree` 对**顶层** plain text-run 的段内插入/删除，在无
      attrs/对象时合并成 prefix+insert+suffix 一个 run（块内
      `%tree-block-edit-run` 已有同逻辑，顶层缺）。
- [ ] 有 attrs/行内对象时仍拆 run（保留对象/属性语义）。
- [ ] 测试：第 0/中/末段键入后顶层节点数不变；文本/undo/光标路径正确；
      `eikonal.document/tests` 与 `eikonal.eikon` 套件绿。
- [ ] 重排数字：开头/中段应从秒级降到“一段 miss + 克隆全部行”的 ~50–100ms。

### O2 · 段落缓存稳定身份（P1，条件）

- [ ] 先量 O1 后的 head/mid 数字；若仍 >150ms，再做：段 key 用稳定段身份
      （首节点对象/段序号）而不是绝对 base；复用时把 line-box 的
      `NODE-INDEX`/`PATH` 按 delta remap。
- [ ] 测试：在段前/段中插入后，未变段的盒复用且 caret/命中/公式编号仍对；
      不新增第二套 layout 类型。

### O3 · 真实页与真实窗口（P1）

- [ ] 用真实 10–15MB 中文书页（或本地 OCR 转换页）复测载入/首排/滚动/中段键入；
      没有真实样本就明确记录“仍只有合成数据”。
- [ ] 至少一次离屏 frame（CLIM 度量）量首排与键入；固定度量数字不能当 GUI 证明。
- [ ] 记录 40MB ASCII 多段/单段的实际行为（autosave 24M 字符上限）。

### O4 · 内存/惰性盒余量（P2）

- [ ] 200 段 ensure 后 RSS 783–809MB（1GB 堆）；量最多能恢复多少段、LRU 128 是否
      需要按盒内存调小；给窗口绘制留余量。
- [ ] 只报告，不在本线改 lazy 策略；若改容量，补滚动 p95 不回退。

### O5 · 文档与结果（P0 随 O1）

- [ ] L 任务结果补一行“中段键入 2.5–5s，另开 O 线”，不把 L 的 completed 读成
      “中段可编辑”。
- [ ] `eikon-mode.md` §7、`typesetting.md` §5、`status.md` 补大文档编辑延迟的
      已知边界；数字用实测，不抄目标。
- [ ] 本文件 §8 写实际改动/命令/数字/未做。

## 6. 完成判据

- `large-edit-latency` 基准在 40MB flat 页上：第 0/中段键入后重排 p95 ≤150ms，
  末尾 ≤100ms；节点数不因普通键入增长。
- 20MB/4MB 路径不回退 >20%；`make test` / `make smoke` 绿（探针，不是门禁）。
- O1 的结构测试覆盖 attrs/对象 run 仍拆分的边界。
- 真实页/GUI 的缺口如实写“未做”或给数字，不拿固定度量冒充窗口。
- L/O 文档与 status 同步；不把 5.3s 首排说成“秒开”。

## 7. 风险与待定

- **合并 run 会改变节点结构**：undo、caret、注解 offset 都依赖 run 边界；必须用
  现有事务/undo 测试兜住，不能只测文本。
- **块内路径已有合并逻辑**：顶层复制时不要破坏块内 attrs/对象语义。
- **绝对 base 的根治**：remap line-box 的 `NODE-INDEX`/`PATH` 风险高；O2 只有在
  O1 不够时才做，先量。
- **真实样本缺失**：当前只有合成 flat 页；真实书页可能有 heading/块/公式，数字会变。
- **内存**：809MB/1GB 已接近上限；变快不能以增加缓存为代价。
- **并发**：`eikonal.math`/page codec 可能同时在改；开窗前先隔离。

## 8. 结果（2026-12-04）

**改动**：

- `code/document/simple-document-edit.lisp`：`%simple-insert-in-run` 增加普通纯文字
  的**原地合并**分支——run 无属性、插入节点全是无属性 text-run 时，prefix + 插入 +
  suffix 合成同一个 run，节点数不变；注解按合并规则平移（起点在插入点后移、终点
  不动，语义与拆 run 时一致）。带属性/行内对象仍拆 prefix + NODES + suffix。
  拆/合两条路径都记成对原 run 的一次 `:replace`，undo 仍一步还原。
- `dev/checks/check-document-model.lisp`：改「run 内插入」断言为合并（节点数 1，
  caret `(0,2)`；注解终点 `(0,6)`），新增「带属性仍拆」「行内对象仍拆」两条检查。
- `dev/bench/eikon-large-edit-latency.lisp` + `make large-edit-latency`：O0 基准，
  构造 40MB flat 页，测首排、第 0/700/末段中段键入 10 次并重排、顶层中段节点插入、
  末尾追加；打印 `@@@ EIKON-LARGE-EDIT` 与逐次 `...-STROKE`。
- `Makefile`：`large-edit-latency` 目标（`.PHONY` 已登记）。
- 文档：本文件、`eikon-mode.md` §7、`typesetting.md` §5、`status.md` §3.1/§4 的
  大文档编辑边界按实测改写；L 线 §14 的 5.04/2.54s 补上“O1 已修”指向。

**实测**（SBCL 2.6 / 1GB 堆 / 固定度量 / 宽 800；42MB、1,400 段 × 10k 中文字、
2,800 个顶层节点，惰性盒；`make large-edit-latency`）：

| 场景 | O 线开工前 | O1 后（10 次键入） |
| :--- | ---: | ---: |
| 首排 | 5.05–5.18s | 5.34s（未动，L5 接受的边界） |
| 第 0 段中段键入 + 重排 | 5.04s | p50 **99ms**，p95 175ms |
| 第 700 段中段键入 + 重排 | 2.54s | p50 **114ms**，p95 242ms |
| 最后段中段键入 + 重排 | 82ms | p50 **109ms**，p95 185ms |
| 顶层中段插入 1 个 text-run | 3.81s | 2.95s（仍是结构插入，绝对 base 平移） |
| 末尾追加 1 个 text-run | 50ms | 78ms |
| 键入后顶层节点数 | 2800 → 2802（每键 +2） | **2800 → 2800**（不增） |

- 中段键入 p50 从秒级降到 ~0.1s（24–50 倍）；p95 的 175–242ms 是**整页 28 万行盒
  克隆 + GC 尖峰**（每键仍分配一份 layout；末尾追加 78ms 是同一底噪），不是缓存
  miss——`nodes-stable-p=T`，段落 base 不再平移。p95 ≤150ms 的目标只在典型击键
  （p50）达到，尖峰未达，如实记在这里。
- **O2（条件）未做**：O1 合并后键入路径的 base 已稳定，稳定段身份 + line-box
  delta remap 只对“结构性插入”（上表 2.95s）有用；需要 caret/hit-test 的
  `NODE-INDEX`/`PATH` remap，风险高，本线不顺手做。结构性插入仍是秒级是已知边界。
- **O3（真实页/GUI）未做**：仍只有合成 flat 页数字；没有 10–15MB 真实书页与离屏
  frame 的键入测量，固定度量数字不能当 GUI 证明。
- **O4（内存余量）只取到粗数**：首排 RSS 283MB，键入 10 次后 373/456/565MB，顶层
  插入后回到 312MB（GC 回收旧 layout）；200 段 ensure 的 783–809MB 边界沿用 L7，
  未重测，也未改 lazy 容量。
- 验证：`make test` 382/0（含新断言）；`eikonal.document/tests`、`eikonal.eikon`
  全套 17/17 PASS；`make typing-latency` 200k 行 20 次键入 6.35ms/次（≤50ms 断言，
  buffer 合并路径不回退）。
- **未做**：O2、O3、O4；没有真实 20MB/4MB 页的 before/after 对比数字（只跑了
  200k 行 buffer 探针）。


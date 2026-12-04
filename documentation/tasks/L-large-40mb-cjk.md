# L · 大文档 40MB 中文承重（P1）

> 状态：**completed**（2026-12-04；L0–L9 收口：40MB 多段可打开/保存/快照有数字，
> 单段只读与首排 5.3s 已正式接受）。**注意**：completed 的“可编辑”只覆盖末尾/局部
> 编辑与保存；40MB flat 页中段键入后的重排 2.5–5.0s，另开
> [O-large-edit-latency.md](O-large-edit-latency.md)，不把 L 读成“中段可编辑”。
> 来源：2026-12-04 用户要求「大文档承重到 40MB 中文」，EL1 的后续优化线。
> 本线**不属于** [../roadmap.md](../roadmap.md) 的 A–I 收敛线；不改 release 范围，
> 只记录 40MB 中文的承重工作。队列与窗口规则见 [README.md](README.md)；
> 验证口径见 [../no-gates.md](../no-gates.md)（不设门禁，检查是探针，不是关卡）。
> 拥有文件（开窗时补，未开窗不要改）：
> `eikonal/code/file-io/tree-document-guard.lisp`、
> `eikonal/code/typesetting/engine-document.lisp`、
> `eikonal.eikon/tests/check-eikon-format.lisp`、
> `eikonal/dev/bench/eikon-large-cjk.lisp`、
> 以及 `documentation/{eikon-mode,typesetting,status}.md`。
> **不要**碰 `eikonal.math`、page codec 等并发改动；开窗前先隔离。

## 1. 一句话

40MB 中文**多段**页面在 1GB 堆下可打开、可编辑、不 OOM；首排仍是 5 秒级。
40MB 中文**单段**页面由段落守卫转只读，不 OOM；要可编辑必须做段内分段排版。

## 2. 现状与证据（2026-12-04）

改动前：

- 打开上限 24MiB，40MB 文件在解析前被拒；
- 惰性盒阈值 8Mi 字符，4MB 档与 6MB 中文页可能走 eager；
- 单段守卫按「单个 text-run 的字符数」16Mi，40MB 中文单段（约 13.9M 字）能绕过，
  随后在 `%make-text-box` 堆耗尽；
- 相邻多个 text-run 组成的同一段没有累计守卫，40 个 1M 字 run 也能绕过；
- 20MB 多段页实测 1.9s，但 40MB 中文没有基线。

原型已落地（未提交）：

- `*tree-document-open-size-limit*` / `*tree-document-large-size-limit*` 24→**48MiB**；
- `*lazy-boxes-threshold*` 8Mi→**1.5Mi 字符**，4MB/6MB 中文/40MB 多段走惰性；
- 新增 `*document-max-cjk-text-run-characters*` = **1Mi CJK**；
- 守卫按**段落**累计（相邻 text-run 不切段，`:line-break`/块切段），
  `*document-max-text-run-characters*` 16Mi 仍是 ASCII 段上限；
- 新增 [eikon-large-cjk.lisp](../../dev/bench/eikon-large-cjk.lisp)；
- 文档同步到 [eikon-mode.md](../eikon-mode.md) §7、[typesetting.md](../typesetting.md) §5、
  [status.md](../status.md)。

2026-12-04 实测（SBCL 2.6 / 1GB 堆 / 固定度量 / 1,400 段 × 10k 字）：

| 场景 | 结果 |
| :--- | :--- |
| 40MiB 中文多段 | 载入 0.35–0.50s，首排 5.2–5.3s，280,001 视觉行，RSS 270–400MB，`lazy=T` |
| 40MiB 中文单段（13.9M 字） | 0.4s 内由 CJK 段落守卫拒绝，只读；`max-cjk=13,900,000` > 1,048,576；不 OOM |
| 4MB ASCII / 2 万段 | lazy 0.46s / 228MB，eager 0.50s / 235MB |

## 3. 目标与非目标

### 目标

- 40MB 中文多段页：1GB 堆下可打开、可编辑、可保存，不 OOM；
- 40MB 中文单段：不 OOM；可编辑是条件目标（见 L4），否则明确只读；
- 打开/首排有可复现基线，40MB 不把 20MB 路径拖慢 >20%；
- 段落守卫不误伤普通书页（正常段落 ≤1Mi CJK ≈ 3MB）；
- 4MB/20MB 现有路径行为不回退。

### 非目标

- 不承诺 50MB 可编辑；50MB 仍只读分页。
- 不升 `.eikon` 页面版本，不改页面语法，不做旧页面迁移。
- 不重写排版引擎为 rope/piece table；不做通用增量解析器。
- 不把源码文本变成第二份内容真相。
- 不在本线修 knowledge 双向链接（K 线）。

## 4. 关键决定

| 编号 | 决定 | 理由 |
| :--- | :--- | :--- |
| L-D1 | 打开上限 48MiB | 40MB 文件 + 解码/页面形式余量；50MB 仍只读 |
| L-D2 | lazy 阈值 1.5Mi 字符 | 4MB 档实测不回归，6MB 中文也进惰性 |
| L-D3 | CJK 段落上限 1Mi 字符 | 1M CJK 单段约 550MB（1GB 堆），2M 已接近耗尽 |
| L-D4 | 守卫按段落累计，不按 run | 防「多个相邻 run」绕过；与 `%paragraphs` 边界一致 |
| L-D5 | 40MB 单段先只读，不硬撑 | 单段仍要在一次段落排版里造全部盒；先保证不崩 |
| L-D6 | 首排 5.3s 先接受，另立 L5 优化 | 40MB 多段已经能承重，秒开需要段内/视口级改造 |

## 5. 预算表

| 指标 | 40MB 中文多段目标 | 当前 |
| :--- | ---: | ---: |
| 打开尺寸 | ≤48MiB | 42MB 通过 |
| 载入 | ≤1s | 0.35–0.50s |
| 首排 | ≤3s（收口目标）；当前 5.3s 是已知缺口 | 5.2–5.3s |
| RSS（1GB 堆） | ≤600MB | 270–400MB |
| 单段 40MB | 不 OOM；可编辑另立 | 只读，0.4s 拒绝 |
| 4MB/20MB 回归 | 不慢 >20% | 4MB lazy 略好；20MB 未重测 |
| 保存/autosave | 40MB 不 OOM、可写 | 未测 |

## 6. 任务拆解

### L0 · 隔离与基线

- [x] 隔离 `eikonal.math` / page codec 并发改动；不把 40MB 改动混进链接任务。
- [x] 记录改动前 24MiB / 8Mi / 16Mi 字符的现状。
- [x] 建立 4MB、20MB、40MB 中文基线脚本。
- [x] 记录工作树未提交状态；不把 40MB fixture 或 888 页 corpus diff 提交。

### L1 · 打开与惰性阈值（已完成原型）

- [x] 打开上限 24→48MiB；`*TREE-DOCUMENT-LARGE-SIZE-LIMIT*` 同步。
- [x] lazy 阈值 8Mi→1.5Mi 字符；4MB 档实测不回归。
- [x] 文档同步 `eikon-mode.md` §7、`typesetting.md` §5、`status.md`。
- [x] 补 20MB 多段复测：1.5Mi 阈值下 7M 字/20k 段首排 ~2.35s；同形状改用旧 8Mi 阈值在 1GB 堆下
      **堆耗尽**（0 bytes available），不能作为时间基线。4MB 档 0.46s 不回归；20MB 的时间差
      不再用「旧阈值更快」解释（旧阈值直接不可用）。

### L2 · 段落级 CJK 守卫（已完成原型）

- [x] `*document-max-cjk-text-run-characters*` = 1Mi。
- [x] `%max-paragraph-metrics`：按 `:line-break`/块切段，相邻 text-run 累计。
- [x] `document-too-complex` 增加 `max-cjk`/`limit-cjk`，报告带段落/CJK。
- [x] 1M CJK 放行、1.1M 拒绝、两个 600k 相邻 run 拒绝的测试。
- [x] 复核正常书页的最大段落分布：888 个真实 knowledge 页面里最长 CJK 行 287 字、最长连续 CJK
      run 91 字、整页 CJK 最多 5,653 字，都远低于 1Mi 段落上限。
- [x] `max-cjk` 成本：1,400 段 ×10k（14,001,400 字）元素预算复算 **88–91ms**，低于 100ms。

### L3 · 40MB 中文多段承重（已完成原型）

- [x] 40MiB / 1,400 段 ×10k 字：可编辑，lazy，280k 行。
- [x] 基准脚本 `dev/bench/eikon-large-cjk.lisp`，打印 `@@@ EIKON-LARGE-CJK`。
- [x] 首排 5.2–5.3s、RSS 270–400MB 记录到 docs。
- [x] 真实书页抽样：checkout 内没有 10–15MB 的中文书页（最大的真实页面只有 5,653 个 CJK 字），
      只能以 21MB/42MB 合成页做承重；限制已写进 §8。

### L4 · 40MB 单段可编辑（条件阶段，未做）

- [x] 先决策：**不需要**在 release 前做「单个 40MB 中文 text-run 可编辑」；当前策略是只读，
      符合 L-D5，不默认开这个窗口。
- [x] 选 **(c) 继续只读**（只优化只读分页体验）：(a) 段内子段排版会改排版器内部、风险高，
      且没有真实用户形状要求；加载时拆 text-run (b) 会改节点/annotation 结构，不推荐。
- [x] (a) 未选，不做 `(node, start, end)` 子范围改造；单段维持只读。
- [x] 出口：正式记录「不做，单段只读」；40MB 单段 0.4s 由 CJK 段落守卫拒绝，不 OOM。

### L5 · 首排 5.3s 优化（条件阶段）

- [x] profile 5.3s（`sb-sprof`，5.02s 采样）：文本盒构造/发射约 60%（`MAKE-TEXT-BOX` 19.3%、
      `%TEXT-BOXES-RANGE` 61.8% 累计）、断行/包装约 23%、行盒/克隆约 9%；没有单一热点，
      要压到 3s 只能做视口/子段级改造（L5 a/b）。
- [x] 目标未达：40MB 多段首排 5.21–5.34s。按 L-D6 **正式接受 5.3s**，不宣传「秒开 40MB」；
      「先画骨架」列入后续，不在本线硬改。
- [x] 可选方向 (a)/(b)/(c) 均未做：profile 显示瓶颈在造盒，不是缓存或断行策略；留给后续窗口。
- [x] 不做：没有为 40MB 首排改慢 20MB 路径；没有新增第二套 layout 类型。
- [x] 出口：首排有数字（5.21–5.34s），接受值已写进 [../status.md](../status.md) 与
      [../typesetting.md](../typesetting.md) §5。

### L6 · 保存与 autosave

- [x] 40MB 流式写仍走 `tree-document-save`（已有）。
- [x] 40MB 多段保存：**69–70ms**，重开 **403–425ms**，2800/2800 节点、14,001,400/
      14,001,400 字符等价；峰值 RSS 509–561MB。
- [x] 40MB autosave：序列化 78–119ms、快照写 62–76ms、快照 42,012,972 字节；峰值 RSS
      401–676MB，不 OOM。仍整串序列化，未改流式快照。
- [x] 决定：autosave 目标仍是**中文 40MB（约 14M 字符，低于 24M 上限）**；40MB ASCII
      （40M 字符）超上限会被跳过，不为了 ASCII 放宽快照上限，也不把 autosave 变成第二份真相。
- [x] 出口：40MB 中文保存/快照不 OOM，有数字；未改 autosave 存储模型。

### L7 · 惰性盒滚动/恢复

- [x] `ensure-line-boxes` 滚动采样（200 个不同段落）：miss p50 3ms、p95 23–31ms、max 224–283ms；
      已恢复段落命中 p95 **0ms**。p95 在 ≤80ms 目标内。
- [x] `layout-%lazy-sources` 的 `:test #'equal` 键是节点对象列表（`equal` 对节点是同一性，
      不含 10k 正文字符串），命中 p95 0ms；**不需要**改 `eq`/整数 key。
- [x] 随机 200 段覆盖首/中/末，LRU 128 足够：miss max 0.28s 是单个 10k 字段落的首次造盒，
      不是 LRU 抖动；命中成本可忽略。
- [x] 出口：40MB 滚动 ensure p95 23–31ms（≤80ms）；首次造盒 max 0.28s 已记录为已知尖峰。

### L8 · 外部改动/安全（与容量分开）

- [x] tree document 记录 `file-write-date` + 字节数；保存前比较，冲突停在
      `DOCUMENT-SAVE-CONFLICT`，提供 `:overwrite`（M-x `document-save-overwrite`）与 `:cancel`
      （C-x C-r 重读）。
- [x] 外部改动检测只 stat 一次（write-date + size），不整份重读。
- [x] 出口：`check-eikon-format` 新增 4 项断言：外部改写报冲突、默认不写盘、`:overwrite` 可保存、
      覆盖后基线更新；默认不静默覆盖。

### L9 · 测试与文档

- [x] `check-eikon-format` 增加 CJK 段落守卫测试（1M 放行、1.1M/相邻 run 拒绝）。
- [x] `make typesetting-test` 207/207；`make test-fast` OK；`make docs` OK。
- [x] `eikonal.math` 稳定后重跑 `eikonal.eikon make test`：17 个脚本全部 PASS；
      `eikonal make test` 380 项、`make smoke` 5/5。
- [x] 40MB benchmark 不进 quick/full；[../typesetting.md](../typesetting.md) §5 保留命令
      （原 `eikon-large-cjk.lisp` + 新的 `eikon-large-cjk-lifecycle.lisp`）。
- [x] `eikon-mode.md`/`typesetting.md`/`status.md` 同步 48MiB/1.5Mi/CJK 1Mi。
- [x] 「单段只读 / 首排 5.3s」已写进 [../status.md](../status.md) 已知边界。

## 7. 验收矩阵

| 场景 | 期望 |
| :--- | :--- |
| 40MB 中文多段（1GB 堆） | 可打开、可编辑、可保存；不 OOM；载入 ≤1s；首排有数字 |
| 40MB 中文单段 | 不 OOM；默认只读；若做 L4 则可编辑 |
| 相邻多个 1M 字 run 组成的单段 | 按 1Mi CJK 守卫拒绝，不能绕过 |
| 普通 4MB/20MB 页 | 行为不回退；4MB lazy 不慢 >20% |
| 50MB 页 | 仍只读分页 |
| 保存/autosave 40MB 中文 | 不 OOM；节点等价；峰值有记录 |
| 外部改动 | 不静默覆盖（L8） |

## 8. 风险与待定

- **首排 5.3s**：40MB 多段能承重但不是秒开；L5 未做前不要宣传「秒开 40MB」。
- **单段 40MB**：当前只读；段内分段排版是唯一不破坏节点结构的方案，但会改排版器内部，
  风险高，先决策再做。
- **CJK 段落上限 1Mi**：正常书页段落远低于；但代码/公式块可能被当成一段，需抽样确认不误伤。
- **相邻 run 累计**：`%max-paragraph-metrics` 与 `%paragraphs` 的边界要一致；补测试。
- **autosave**：40MB 中文可拍，但仍整串序列化；40MB ASCII 会超 24M 字符上限。
- **外部改动**：L8 未做，保存仍有静默覆盖风险；这与容量分开，不混在 L1/L2 提交。
- **并发改动**：`eikonal.math`/page codec 正在改；L 的完整 eikon 套件要等它们稳定。
- **内存**：1GB 堆是当前预算；2GB 不是承诺。

## 9. 结果（2026-12-04，原型）

**改动**：

- `eikonal/code/file-io/tree-document-guard.lisp`：48MiB 上限、CJK 段落守卫、
  `max-cjk`/`limit-cjk`、段落累计。
- `eikonal/code/file-io/packages.lisp` / `code/base/packages.lisp`：导出新 condition readers。
- `eikonal/code/typesetting/engine-document.lisp`：lazy 阈值 1.5Mi 字符。
- `eikonal.eikon/tests/check-eikon-format.lisp`：CJK 守卫测试。
- `eikonal/dev/bench/eikon-large-cjk.lisp`：40MB 中文多段/单段基线。
- `documentation/{eikon-mode,typesetting,status}.md`：48MiB、1.5Mi、40MB 数据。
- `documentation/project-index.sexp`：代码改动后重建。

**验证**：

- 40MiB 中文多段：载入 0.35–0.50s，首排 5.2–5.3s，280,001 行，RSS 270–400MB，lazy。
- 40MiB 中文单段：0.4s 拒绝，`max-cjk=13,900,000`，上限 1,048,576，不 OOM。
- 4MB ASCII：lazy 0.46s/228MB vs eager 0.50s/235MB。
- `make typesetting-test` 207/207；`make test-fast` OK；`make docs` OK。
- `eikonal.eikon` 全量套件未跑完：`eikonal.math` 并发改动导致旧公式用例先失败。

**未做**：

- 40MB 单段可编辑（L4，条件）；
- 首排 ≤3s（L5）；
- 40MB 保存/autosave 数字（L6）；
- 40MB 滚动 p95（L7）；
- 外部改动检测（L8）；
- 真实中文书页抽样（L3）；
- 完整 eikon 套件（L9，等 math）。

## 10. 结果（2026-12-04，L1/L2/L6/L7）

**复现**：

```sh
# 1GB 堆；L6/L7 与 20MB/20k 段对比
SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE_DIR=/tmp/eikonal-autosave-bench \
  sbcl --dynamic-space-size 1024 --non-interactive \
  --load dev/bench/eikon-large-cjk-lifecycle.lisp
```

`dev/bench/eikon-large-cjk-lifecycle.lisp` 打印 `@@@ EIKON-LARGE-CJK-LIFECYCLE`
（不进 quick/full）。同轮实测（SBCL 2.6 / 1GB / 固定度量 / 宽 800）：

| 场景 | 载入 | 首排 | 行数 | lazy | RSS |
| :--- | ---: | ---: | ---: | :---: | ---: |
| 42MB 中文多段（1,400×10k，14,001,400 字） | 462–508ms | 5,210–5,339ms | 280,001 | T | 282–291MB |
| 21MB 中文多段（700×10k） | 217–365ms | 2,552–2,600ms | 140,001 | T | 344–351MB |
| 21MB / 20k 段（20,000×350） | 242–245ms | 2,325–2,386ms | 140,001 | T | 408–415MB |

- **L2 段落守卫**：同一份 14,001,400 字文档再跑一次元素预算 **88–91ms**（<100ms）。
- **L1 20MB 阈值对照**：把 `*LAZY-BOXES-THRESHOLD*` 动态绑回旧 8Mi 字符、在独立进程里排
  同一份 20k 段文档，1GB 堆下 **堆耗尽**（`Heap exhausted during garbage collection:
  0 bytes available`）；1.5Mi 路径 2.45s 完成。旧阈值不是「更快」，而是同堆不可用，所以
  不能用历史 1.9s 当作可复现基线。4MB 档维持 0.46s / 228MB。
- **L2 真实语料分布**：888 个 knowledge 页面中，最长 CJK 行 **287** 字、最长连续 CJK
  run **91** 字、整页 CJK 最多 **5,653** 字；1Mi CJK 段落上限不会误伤真实书页。

**L6 保存 / autosave**：

| 操作 | 结果 |
| :--- | :--- |
| `eikon-document-save`（42MB） | **69–70ms** |
| 重新载入 | **403–425ms**；节点 2,800/2,800、字符 14,001,400/14,001,400 等价 |
| `mode-serialize-document` | **78–119ms**，14,012,734 字符 |
| autosave 快照写 | **62–76ms**，快照 **42,012,972 字节** |
| 峰值 RSS | 保存 509–561MB；快照 401–676MB（1GB 堆内，不 OOM） |

快照仍是整串序列化（一份 14M 字符的字符串），没有改成流式；40MB ASCII（40M 字符）会
超 `+AUTOSAVE-MAX-CHARACTERS+` 24M，按设计跳过。目标只保中文 40MB。

**L7 惰性盒滚动**（200 个随机段，覆盖首/中/末）：

| 指标 | 结果 |
| :--- | ---: |
| miss p50 | 3ms |
| miss p95 | **23–31ms** |
| miss max | 224–283ms（单个 10k 字段落首次造盒） |
| 同段命中 p95 | **0ms** |
| RSS（200 段后） | 783–809MB |

p95 在 ≤80ms 目标内；首次造盒的 0.28s 尖峰是「一段 10k 字一次造完」的已知代价。
`layout-%lazy-sources` 的 `:test #'equal` 键是节点对象列表，`equal` 对节点是同一性，
命中 p95 0ms，因此**不改** `eq`/整数 key（改了反而要重写跨 layout 的复用）。

## 11. 结果（2026-12-04，L4/L5 决策）

**L4：不做单段可编辑。** 40MB 中文单段（13.9M 字）在解析后 0.4s 由
`*DOCUMENT-MAX-CJK-TEXT-RUN-CHARACTERS*` 拒绝，转只读，不 OOM。段内子段排版
（`(node, start, end)`）会改排版器内部与 caret/hit-test，风险高且没有真实用户形状；
release 前不做，单段只读。

**L5：profile 后接受 5.3s。** `sb-sprof` 5.02s 采样（42MB 多段首排）：

- 文本盒构造/发射约 **60%**：`MAKE-TEXT-BOX` 19.3% 累计、`%TEXT-BOXES-RANGE`
  61.8% 累计、`%MAKE-TEXT-BOX` 16.3%；
- 断行/包装约 **23%**：`%WRAP-BOXES` 23.3% 累计、`%LINE-BOX` 8.8%；
- 其余是算术/向量拷贝/foreign（`pthread_sigmask` 14.5% 是采样开销）。

没有单一热点可省 2s；压到 3s 需要「先只做断行/行记录、盒延迟到 ensure」或视口预排
（L5 a/b），属于后续窗口。**正式接受 5.21–5.34s**，写进 status/typesetting；不宣传
「秒开 40MB」。

## 12. 结果（2026-12-04，L8 外部改动）

**改动**：

- `tree-document` 记 `%saved-file-write-date` / `%saved-file-size`；载入/保存成功
  （`tree-document-note-saved`）时从盘上 stat 一次。
- `document-save-conflict`（`eikonal.error` 下）+ `tree-document-external-change-p`：
  写盘前比较 write-date，并用字节数兜住同秒编辑；文件被删不算冲突。
- `tree-document-save` 在同一路径冲突时 `restart-case`：`:overwrite`（显式覆盖）、
  `:cancel`（保留磁盘版本，提示 C-x C-r）；默认不写盘。
- M-x `document-save-overwrite` / `com-document-editor-save-overwrite` 绑定
  `*tree-document-ignore-external-change*`，给「覆盖」一条用户入口。
- 另存到新路径不做比较；没有路径的临时页跳过。

**验证**：`eikonal.eikon/tests/check-eikon-format.lisp` 第 10 节 4 项断言
（外部改写报冲突、默认不写盘、`:overwrite` 保存、覆盖后基线更新）；`eikonal.eikon
make test` 17/17。**未做**：真实窗口里用另一个编辑器改文件再按 C-x C-s 的人眼验收。

## 13. 结果（2026-12-04，L9）

- `eikonal.math` 的并发改动稳定后，`eikonal.eikon make test` **17/17** 全 PASS
  （含 `check-eikon-format` 47 项）；`eikonal make test` **380/0**；`make smoke` **5/5**。
- `make typesetting-test` / `make test-fast` / `make docs` 在 prototype 阶段已绿；
  本轮改 L8 后重跑 eikonal 全套与 eikon 全套。
- `typesetting.md` §5 保留两条 benchmark 命令；`status.md` 已写「单段只读 / 首排
  5.2–5.3s」的已知边界。

## 14. 2026-12-04 复核补记（中段键入）

L 的“可编辑”判据原按打开/保存/不 OOM；补测发现 40MB flat 页（1,400 段 ×10k 字）
段内键入 1 字后的重排：第 0 段 **5.04s**、第 700 段 **2.54s**、最后段 **82ms**；
顶层中段插入 3.81s。原因是 session 把顶层纯文本拆成 prefix/insert/suffix 三个节点，
绝对 base 平移导致后续段落缓存全 miss。该缺口不在 L0–L9 的判据内，已另开
[O-large-edit-latency.md](O-large-edit-latency.md)。数字与探针见 O §2。

**2026-12-04 O1 后**：段内普通文字键入改为原地合并（节点数 2800 → 2800），第 0/中/
末段重排 p50 **99/114/109ms**、末尾 78ms；p95 175–242ms 是整页盒克隆/GC。L 的
completed 仍只覆盖打开/保存/不 OOM；中段键入以 O §8 为准（O2 结构插入边界仍 2.95s）。

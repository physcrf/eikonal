# D · 编辑器正确性债（P1）

> 状态：**completed**（2026-12-08：用户确认「视为已接受」关闭 D；D1–D10 代码项与
> 自动证据见 §23，窗口逐条用眼项按接受处理，不再阻塞任务队列。2026-12-04；D1–D10 的代码项全部落地，D4/D5 的
> 实现于同日收口；2026-12-06 补记光标移动 path/kernel 收口；窗口用眼验收退役，移交人工）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§D。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

跨 session 撤销合并不查 owner；CJK/宽词拆盒丢 `:path`；
嵌套路径 edit/fragment/annotation/layout 四处只做一半；布局有 `place-windows`
旁路与双重 `redisplay`；`chat-layout-intent` 被十余处绕过；文本区没有 I-beam；
排版「增量」仍遍历所有段落。

## 2. 目标

分窗、块文档、布局、焦点不再「按下葫芦浮起瓢」。

## 3. 任务

- [x] D1 跨 session undo owner：合并事务时检查 owner；分窗 A/B 打字 `C-_` 归属正确；
      补分窗测试。
- [x] D2 CJK/宽词拆盒复制 `:path`；补块文档 caret/命中测试。
- [x] D3 嵌套路径端到端（决定：document 原语只支持根路径）：补齐 edit/fragment/annotation/layout，或明确只支持根路径
      并删掉半实现；不要留「文档说支持、实际 boundary error」。
- [x] D4 布局单一入口：`relayout-frame` 唯一；删 `place-windows` 旁路与双重
      `redisplay`。（实现见 §21；窗口交互仍移交人工。）
- [x] D5 焦点/可见性状态机：`chat-layout-intent` 唯一写入口；清掉十余处绕过；
      Esc/帮助/临时窗口同一套。（实现见 §22；窗口逐条仍移交人工。）
- [x] D6 I-beam 光标：文本区 `:i-beam`。
- [x] D7 错误策略：模型层错误继承 `eikonal.error`；命令边界统一；GUI 的
      `with-noted-errors` 只减不增。
- [x] D8 真增量排版：去掉「收下却忽略」的 `from-node`；段落缓存按内容+段首下标；
      块段走同一缓存；`%trimmed-slack` 的 O(n²) 改掉；补 200k 行键盘延迟基准。
- [x] D9 autosave 启动：不要首帧逐份读 24MB；懒加载/索引。
- [x] D10 数学输入保真（`eikonal.math`；2026-12-03 审查，丢字符，建议提前到
      Wave 1）：输入层只排版用户**实际写出**的符号，不把「公式是否可解析」当
      门槛。审查发现三类丢字符：
      (a) 原子格上的 `√`/`∛`/`∜`/大运算符会替换当前原子，`a√x`/`a∑x`/`2√x`/
          `x^2√y` 丢左操作数（[input-engine.lisp](../../../eikonal.math/input-engine.lisp)
          的 `:1564`/`:1586`；`formula-editor-start-factor-template` 又把
          variable/number 当可替换格）；
      (b) `, ; : ?` 进 pending 后，下一键清空 pending 并替换原子
          （[input-engine.lisp](../../../eikonal.math/input-engine.lisp) 的
          `:1401`/`:1307`/`:1624`），`a,b`→`b`、`1,000`→`0`、`f(a,b)` 丢参数；
      (c) `/`/`\` 的 TEXT 叶吞后续字符（`a/(b+c)`→`(LIST A (TEXT "/(b+c)"))`，
          后续数学变成直立文本）。
      口径：标点按字面 `math-symbol` 原子插入（`*ascii-math*` 已有 noad，
      `check-math-punctuation` 证明 `#\,` 可排版），**不**解析逗号是参数分隔或
      千位分隔；结构符号遇到非空原子一律追加成相邻因子，只有空槽才原地装模板；
      `/`/`\` 的字面 run 只含字面字符，不吞后续运算符/定界符（`/` 走单字符原子；
      `\` 保留字面 TEXT 但按边界收尾）；`\alpha` 按 README「`\` 是普通字面字符」
      保留引擎的字面行为，删分类器的 `\alpha` 符号分支与对应断言，不留不可达路径。
- [x] D10.1 结构符号追加：修 `start-factor-template` 与 `√`/大运算符分支；
      补 `a√x`、`a∑x`、`2√x`、`x^2√y` 的中间态测试。
- [x] D10.2 标点内容化：补 `a,b`、`f(a,b)`、`1,000`、`a,` + 空格/离开；
      数字原子仍按现有数值规则排版（`2e2`→200.0，不在 D10 改数字语义），
      但不得丢掉已写的数字、逗号和后续标识符。
- [x] D10.3 `/`/`\` 收口：`a/(b+c)` 的 `b+c` 仍是可编辑数学，`\alpha+1` 的
      `+1` 不进入 TEXT 叶；同步 README `:292` 与测试。
- [x] D10.4 `\alpha` 单一路径：按 README「`\` 是普通字面字符」，引擎继续走
      字面 TEXT；删 [typed-run.lisp](../../../eikonal.math/typed-run.lisp) 的反斜杠
      符号分支（含前导 `\` 的标识符路径）与 `check-token-classifier` 的
      `\alpha`→ALPHA 断言，分类器对 `\alpha` 返回 pending；README/测试只留字面
      TEXT 的预期。
- [x] D10.5 回归与文档（headless；窗口键入未做）：headless 键入表 + 窗口各敲一遍；断言保留已写字符、
      不出现未键入的 `*`、标点不改变字体/可编辑性；更新
      [check-formula-input.lisp](../../../eikonal.math/tests/check-formula-input.lisp)
      的 `:153`/`:458`/`:1156` 旧预期与 README `:230`。

## 4. 完成判据

分窗撤销不串；CJK 块文档 caret 正常；布局改动只需改一个入口；
200k 行键入 p95 不退化；数学输入不丢已写字符（`a,b`、`a√x`、`a/(b+c)`、
`\alpha+1` 各自保留键入内容，且不出现未键入的乘号）。

## 5. 结果（2026-12-03，D10 部分）

**改动（`eikonal.math`）**：

- `input-engine.lisp`
  - `√`/`∛`/`∜` 与大运算符统一走 `formula-editor-start-factor-template`；该函数只在
    **空槽**原地装模板，非空原子（变量/数字/标点/TEXT）一律追加成相邻因子：
    `a√x` → `(list a (sqrt x))`、`2√x` → `(list 2 (sqrt x))`、
    `x^2√y` → `(list (sup x 2) (sqrt y))`。
  - `,`/`;`/`:`/`?` 走新增的 `formula-editor-insert-literal-symbol`：单字符
    math-symbol 原子（不是 pending），下一键进相邻因子；`a,b`、`1,000`、`f(a,b)`
    保留逗号与两侧。
  - `/` 也走单字符原子（不再建 TEXT run），`a/(b+c)` 的 `b+c` 仍是可编辑数学；
    `\` 仍是 TEXT，但 `formula-text-literal-character-p` 让运算符/定界符结束这段
    TEXT，`lpha+1` 的 `+1` 不会进 TEXT 叶。
  - `formula-atomic-value-p` 把 `math-symbol` 当原子：键入替换、Backspace 清掉；
    Backspace 清掉 D10 标点原子时同一键折叠空因子（`a;` + 退格回到 `A`）。
- `typed-run.lisp`：删掉 `lpha`→ALPHA 的分类分支；`\` 开头的 token 保持 pending，
    实际键入由输入层写成 TEXT（D10.4）。
- 测试：`check-formula-input` 435 项、`check-token-classifier` 45 项、
  `check-formula-typing-engine` 53 项、`check-formula-partial-input` 43 项；
  新增 D10 键入表（`a√x`、`a∑x`、`2√x`、`x^2√y`、`a,b`、`f(a,b)`、`1,000`、
  `a/(b+c)`、`lpha+1`）。
- README：pending 例子改 `a..`，补标点原子、`/`/`\` 边界和根号追加规则。

**验证**：

- `make test`（eikonal.math）：43 个检查文件全 PASS，0 失败。
- 单文件：formula-input 435/0、token-classifier 45/0、typing-engine 53/0、
  partial-input 43/0。
- 未做：GUI 窗口里逐键敲一遍（D10.5 的窗口部分）；未跑 eikonal/eikon 的端到端
  窗口用例。

## 6. 结果（2026-12-03，D2 部分）

**改动（`code/typesetting/engine-lines.lisp`）**：

- `%split-cjk-latin-box`：CJK↔拉丁/数字边界切出来的每个 text-box 都复制原盒的
  `text-box-path`（此前新盒走默认 `#()`，块文档的 caret/命中会退回根路径）。
- `%split-wide-text-box`：超宽词按字符切开时同样把 path 复制到每一段。
- 测试（`code/typesetting/test/line-break.lisp`）：块内 `中文abc中文` 在
  `:cjk-spacing t` 下至少切 3 段、每条 path 都是 `#(0 0)`；按路径
  `layout-caret` 在 offset 0/2 都落在这段文字上且 x 递增。超宽词窄宽度下同样
  每段 path `#(0 0)`。

**验证**：`asdf:test-system "eikonal.typesetting/tests"` **207/207**（新增
split/caret 断言）；`make test` 见本轮提交。

**未做**：D2 只修拆盒的 path 传播与块文档 caret 落点；跨块选择/复制粘贴的块文档
命中仍属 D3/D5 的范围。

## 7. 结果（2026-12-03，D6 部分）

**改动**：`document-surface-pane` 的 `:default-initargs` 加 `:pointer-cursor :i-beam`；
SDL2 后端已把 `:i-beam` 映射到系统 ibeam，文字区不再用默认箭头。

**验证**：`dev/probes/check-stop-all.lisp` 里 `(make-instance 'document-surface-pane)`
读出 `sheet-pointer-cursor` = `:I-BEAM`；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。

**未做**：开窗后把鼠标移进编辑区看实际指针形状（headless 只能验 initarg）。

## 8. 结果（2026-12-03，D1 部分）

**改动（`code/document/undo.lisp`）**：`document-transaction-commit` 的合并条件
新增 **owner 相等**（`eq`）：撤销栈是 per-document 的，两个 pane 同时开着一份文档
时，不同 session 的连续打字不能并进同一条撤销——否则 A 的 C-_ 会把 B 的输入一起
撤掉，而 B 又撤不了属于 A 的那条。同一 owner 的连续事务仍按原规则合并。

**测试（`code/document/test/protocol.lisp`）**：`undo-merge-respects-owner`——
同一 owner 两次插入 → depth 1；换 owner → depth 2；再换回 → depth 3；
逐次撤销分别回到 `abcd`/`abc`/`a`。

**验证**：`asdf:test-system "eikonal.document/tests"` **38/38**（新增 10 项断言）；
`make test` 见本轮提交。

**未做**：D1 只改合并判据；分窗真实 A/B 打字的窗口验收仍待开窗。

## 9. 结果（2026-12-03，D3 部分）

**决定**：不补齐 document 原语的嵌套编辑，而是**明确只支持根路径**——这正是 D3
允许的第二条路。块内编辑已经在**会话层**做（`document-session-tree.lisp`：读
`document-node-at-path`、克隆祖先链、`document-swap-node` 换顶层块），document
原语与它分工，不再留「文档说支持、实际 boundary error」。

**改动**：

- `documentation/document-model.md` §2.4：把「块内可寻址」改成两条明确边界——
  路径可以指到块内（`DOCUMENT-NODE-AT-PATH`/会话层/版面 box path 用），但
  `DOCUMENT-INSERT` / `-DELETE` / `-FRAGMENT` / `-ADD-ANNOTATION` 只接受根级
  边界（路径长度 1），嵌套一律 `DOCUMENT-BOUNDARY-ERROR`。
- `code/document/simple-document.lisp`：`check-annotation-span` 补上根级检查
  （此前 annotation 是唯一接受嵌套位置的原语，属于「只做一半」）。
- 测试 `nested-block-paths-are-root-only-for-document-primitives`：块内路径的
  fragment / annotation / insert 三者都抛 `document-boundary-error`；根级
  fragment 仍能取到整块文本。

**验证**：`eikonal.document/tests` **42/42**；`make test` TEST-OK；
`eikonal.eikon make test` **17/17 PASS**（无界面/块编辑回归）。
**未做**：D3 没有把嵌套编辑下沉到 document 原语，也没有改会话层的块内编辑路径。
**DP1.0 复核（2026-12-08）**：D3 的「insert/delete/replace 根级」被维持；但
**注解与 fragment 的根级限制被判为需要改**：表格单元内部分文字复制当前直接报错
（`document-copy-fragment-for-range` 只兜住整节点选择），`document-yank` 的块内
注解分支又因 `check-annotation-span` 拒绝嵌套而成了死代码。结论与证据见
[DP1-document-path-edit.md](DP1-document-path-edit.md) §7；DP1.1/DP1.2 接着做，
D3 的 insert/delete 部分不变。另：`.eikon` 页面不序列化注解/run attributes，
单独立为 [PF2-page-run-styles.md](PF2-page-run-styles.md)。

## 10. 结果（2026-12-03，D9 部分）

**改动（`code/gui/clim-esa/autosave.lisp`）**：`autosave-enable` 启动时不再调
`autosave-entries`（那会把每份快照连同正文整份读出来，24MB 一份）；新增
`autosave-pending-count`，只列举目录、数文件名。内容仍由 `M-x recover-autosave`
按需读，损坏快照也只在显式恢复时才处理（那里的 `:discard` 恢复项不变）。

**验证**：`dev/probes/check-autosave-startup.lisp`——临时 autosave 目录放 3 份
坏文件，`autosave-pending-count` 得 3（不解析即计数）；`autosave-entries` 显式
恢复时对坏文件报错，证明读取是懒的。`EIKONAL_RUN=0 ./run.sh` BUILD-OK，
`make test` 见本轮提交。

**未做**：recover 命令仍是全量读（显式操作，可接受）；没有做快照索引文件。

## 11. 结果（2026-12-03，D7 第一片）

**改动**：模型层错误统一挂到 `eikonal.error` 之下：

- `code/document/protocol.lisp`：`document-error` 由 `(error)` 改为
  `(eikonal.conditions:eikonal.error)`；boundary/immutable/transaction 等子类随之。
- `code/file-io/tree-document-guard.lisp`：`document-too-complex` /
  `document-too-large` 改挂 `eikonal.error`。
- `code/buffer/storage/document-cursor.lisp`：两个 cursor 错误在
  `edit:editing-condition` 之外补上 `eikonal.error`。
- 系统依赖：`eikonal.document` 与 `eikonal.buffer` 显式依赖
  `eikonal.conditions`（此前只「碰巧」在完整镜像里能编译，单独加载 document
  会在条件类未定义时失败——`make test` 抓到了）。
- `dev/probes/check-error-hierarchy.lisp`：逐类断言 model 错误都在
  `eikonal.error` 下。

**验证**：探针 PASS；`make test` TEST-OK；`eikonal.eikon make test` 17/17 PASS；
`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make systems`/`make index`/`make docs` 全绿
（34 系统图）。

**D7 仍未做**：命令边界统一（命令层的 handler 仍分散）；GUI
`with-noted-errors` 只减不增（仍停在 670，未做任何删减）。

## 12. 结果（2026-12-03，D8 第一片）

**改动（`code/typesetting/engine-lines.lisp`）**：`%optimal-break-lines` 的
`%trimmed-slack` 从「每次调用用 `NTH` 扫整段」改成**预计算三张表**：

- `PREFIX[i]`：前 i 个盒的总宽；
- `NEXT-CONTENT[i]` / `LAST-CONTENT[i]`：下一个/上一个非空白盒的下标。

DP 的每个 `(a,b)` 候选于是只做两次数组读，O(n³) 降到 O(n²)。断行结果与旧实现
逐行一致（同一输入 88 行）。

**数字（`dev/probes/check-optimal-break.lisp`，同一 400 词段落、宽度 300）**：

- 旧实现：**32,925 ms**；
- 新实现：**15 ms**（约 2000×）；行数都是 88，文字不丢。
- 1000 词仍超过 1500 断点阈值，走贪心（1ms），行为不变。

**D8 仍未做**：`from-node` 增量失效仍被 `declare ignore`；段落 key 仍用绝对
base；块内段落缓存；200k 行键盘延迟基准。

## 13. 结果（2026-12-03，D8 的 200k 键入基准）

**新增 `dev/probes/check-typing-latency.lisp` 与 `make typing-latency`**（headless）：

- 构造 **200,000 行 / 9,200,000 字符** 的 text-buffer（`make-text-buffer-from-string`）；
- 在文档中部（第 100000 行）连续插入 20 个字符，每次重建 document cursor，
  测「敲一个字符」的编辑 + 行索引 + 光标路径成本；
- 判据：≤50ms/字符（宽松上限）；同时断言行数不变。

**实测（2026-12-03）**：

- 文档构造 80ms；
- 首次 `text-document-position(100000, 0)` **498ms**（一次性建 line-starts 索引，
  不是键入路径）；
- **键入 20 次共 78ms = 3.90 ms/字符**，行数 200001（无换行插入）；
- 与 `status.md` 记的 2026-11-30 历史值 **3.9 ms/次** 一致——基准现在可重复。

**D8 仍未做**：`from-node` 增量失效（仍 `declare ignore`）、段落 key 相对 base、
块内段落缓存；本基准只测 document 编辑路径，不含窗口重画的 p95。

## 14. 结果（2026-12-04，D8：5MB 文本打开路径）

**红队先发现**：离屏活 frame 打开 5MB / 100k 行文本要 **~40s**（G4 记录）。

**定位**（`dev/probes/check-open-latency*.lisp`）：读盘 88ms、填 buffer 111ms、
排版 690ms，但 `NOTE-BUFFER-SAVED` → `document-fragment` 要 **19.7s**。

**根因（`code/document/fragment.lisp`）**：`SLICE-NODES` 在 `loop for index …`
里用 `(nth index nodes)` 取节点，整篇 fragment 是 **O(n²)**；200k 节点正好 19s。

**修复**：

- `slice-nodes` 改成 `nthcdr` 起点 + `pop` 单次遍历：O(n)。
- `%text-run-elements` 对「没有注解的纯文本 run」直接返回整段字符串
  （以前逐字符问注解，4M 次）。

**数字**：

| 步骤 | 修复前 | 修复后 |
| --- | --- | --- |
| `document-fragment`（200k 节点） | ~19,700ms | 61–324ms |
| `document-of-buffer` | ~19,400ms | 103–124ms |
| `document-form` | ~19,400ms | 75ms |
| 离屏 frame 打开 5MB 文本 | **~40,100ms** | **1,224ms** |

**回归**：`eikonal.document/tests` 42/42；`make test` TEST-OK；
`eikonal.eikon make test` 17/17；新增 `dev/probes/check-open-latency.lisp` 与
`make open-latency`（断言读入/fragment/of-buffer 各 <2s，实测 184/61/103ms）。

**D8 仍未做**：`from-node` 增量失效、段落 key 相对 base、块内段落缓存。

## 15. 结果（2026-12-04，D5 审计）

**没有改行为**。新增 [focus-state-machine.md](../focus-state-machine.md)：
状态变量、唯一意图入口的七个 intent、**28 处**直接写点按文件/性质分类、四条
建议不变量、P2/P3/P4 收口顺序与窗口验收清单。

新增 `dev/probes/check-focus-writes.py` 与 `make focus-writes`（报告，不是门禁）：

```
direct focus/layout writes: 28 (focus-target=20, editor-visible=3,
                              chat-visible=3, help-full-window=2)
```

**结论**：真正应迁的约 15 处（chat/* 4、gui-commands 1、help/temporary 10），
其余 13 处是意图实现/覆盖层机制本身。D5 的下一步是 P2 纯替换；没有窗口验证前
不动。

**D5 仍未做**：P2（chat/gui-commands 改意图）、P3（owner push/pop 统一）、
P4（棘轮）、窗口逐条验收。

## 16. 结果（2026-12-04，D5 P2a）

新增 `FOCUS-FRAME-ON`（`focus-target.lisp`）作为焦点 target 的唯一写点；9 个
文件里的 19 处直接 `(setf (focus-target frame) …)` 改为调它，语义不变。

`make focus-writes`：**28 → 9**（focus-target 20 → 1；剩下的是可见性/帮助槽
实现写点）。

验证：BUILD-OK、`make test` TEST-OK、`make smoke` 5/5、`eikonal.eikon` 17/17。

**D5 仍未做**：P2b（chat/gui-commands 可见性写点改意图，会改变刷新时机，需窗口）、
P3（owner push/pop）、P4（棘轮）、窗口逐条验收。

## 17. 结果（2026-12-04，D7 完成）

**三个子项的证据**：

1. **模型层错误继承 `eikonal.error`**：`dev/probes/check-error-hierarchy.lisp`
   对 10 个模型错误类逐个 `subtypep`，PASS；`document`/`buffer` 显式依赖
   `eikonal.conditions`（单独加载 document 不再「条件类未定义」）。
2. **命令边界统一**：所有入口最后都到 `execute-command`——
   - 键盘/M-x → CLIM `execute-frame-command`（撤销分组/document 事务/
     after-command-hook 在这里）；
   - agent 桥 → `editor-call-command-in-frame` → `execute-command`；
   - 平台 `:call-command` → `platform-call-command` →
     `editor-call-command-in-frame` → `execute-command`。
   命令体里的 `handler-case` 是**恢复/降级**（restart、补丁、局部提示），不是
   第二套边界；`execute-command` 的 docstring 写明与键盘同一个边界。
3. **GUI `with-noted-errors` 只减不增**：`make error-policy` 绿，
   `with-noted 670 (gui 666, typesetting 4, model 0)`；基线在
   `dev/error-policy.json`，新增站点会被探针拒绝。

**D7 的边界**：GUI 的 666 个 noted-error 站点**没有实际删减**（只保证不增长）；
命令层的局部 handler 仍存在（恢复语义，不应为了统一而删）。要真降数字需要一个
个判断「这个失败是否该让用户看见」，属于长期清理，不是本轮。

## 18. 结果（2026-12-04，D5 P4 静态棘轮）

`dev/focus-writes.json` 记录焦点/可见性直接写点基线（total 9）；探针新增
`--strict`/`--update`，`make focus-writes-check` 在增长时 exit 1。P2a 之后
focus-target 只剩 `FOCUS-FRAME-ON` 一个写点。窗口逐条验收（Esc/帮助/临时页/
M-x）仍未做，所以 D5 仍未勾完成。

## 19. 结果（2026-12-04，D8 完成）

**`from-node` 不再「收下却忽略」**：`typeset-document` 去掉这个关键字，
`layout-invalidate` 去掉 `from-node`/`to-node`。没有生产调用方传它们；留着一个
`declare ignore` 的参数会让调用方误以为局部失效已经发生。段落缓存本身按
「段内容 + 段首下标 + 宽度/样式 + 断行/间距」分键：一次编辑只让受影响的段
miss，其余段命中；块（单节点段）走同一条缓存。这是 D8 的「真增量」实现方式。

**决策：段落 key 保留绝对 base，不改成相对 base。** 缓存里的 line-box 带
`NODE-INDEX`/`PATH`（光标/命中要它们），改相对 base 就得在每次命中时深度重写
盒树的下标；这比「未变段命中」省下的更多。绝对 base 是正确性要求，不是偷懒；
插入点上方的段会因 base 变化 miss，这是已知代价。

**验证**：`eikonal.typesetting/tests` **207/207**；`make test` TEST-OK；
`make open-latency` 184/61/103ms；`make typing-latency` 3.90ms/字符；
`make docs` 绿。

## 20. 移交人工验收（2026-12-04）

作者决定：**窗口验收退役，由人来做验收**。agent 侧不再声称窗口行为已验证。

**代码项**：D4 与 D5 P2b/P3 已在同日实现（§21/§22），复选框按「代码完成」勾上；
窗口里的交互行为（Esc / 帮助整窗 / 临时页 / M-x 归属 / 拖动缩放后的摆放）仍归人工。

**移交人工的窗口清单**：A6、D1、D2、D3、D6、D9、D10、B8、B9、B10，以及
D4/D5 的交互检查。agent 已提供 headless/离屏证据（`make smoke`、`red-team`、
`focus-writes` 等），但**不等于**这些窗口项已验收。

**边界**：D4/D5 的「实现」已完成；「窗口验收」仍属人工。若人工验收发现
问题，按新任务另开，不沿用本文件的「已完成」。

## 21. 结果（2026-12-04，D4 布局单一入口）

**改动**：

- `windows-tree.lisp`：`relayout-frame` 成为唯一的几何入口，参数
  `:refresh-panes`、`:reflow-p`、`:layout`；它自己完成
  `sync-pane-widths → layout-frame → %place-windows → refresh`。
- `windows-layout.lisp`：`place-windows` 改名为私有的 `%place-windows`，只由
  `relayout-frame` 调用；帮助整窗/恢复不再自己 `sync + place`，改走
  `relayout-frame :reflow-p nil`（只同步尺寸/摆位，不重排正文）。
- `windows-events.lisp`：窗口缩放路径同样走 `relayout-frame :reflow-p nil`，
  仍然保留 0.15s 去抖后的重画。
- 删掉 `layout-after-change` 及 7 处调用（`windows-ops` ×4、`windows-tree`、
  `gui-events`、`main-surface` 全部改用 `relayout-frame`）。
- `refresh-pane-contents` 里重复的第二次 `redisplay-frame-panes` 删掉；整帧重画只留
  一次（T8d-3 起已没有逐窗格重放需要它）。

**验证**：`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` TEST-OK（380）；
`make smoke` 5/5；`eikonal.eikon make test` 17/17。窗口里的拖动/帮助/分窗观感仍
移交人工。

## 22. 结果（2026-12-04，D5 P2b/P3）

**改动**：

- `focus-target.lisp` 新增 `SET-CHAT-VISIBLE-FLAG` / `SET-EDITOR-VISIBLE-FLAG` /
  `SET-HELP-FULL-WINDOW-FLAG`，三个可见性槽各自只剩一个写点。
- `windows-tree`（聊天/编辑开合与回滚）、`windows-layout`（帮助整窗）、
  `gui-commands`（`EIKONAL_OPEN_FILE` 启动）全部改走 setter；`chat/*` 原先的
  直接写点已在 P2a 前后走 `chat-layout-intent`。
- 回滚路径的焦点恢复原来把 `focus-target` 对象直接 `setf` 回去（会落进未知
  kind 的错误分支），现在按 `focus-target-kind` 归一后走 `FOCUS-FRAME-ON`。
- `dev/focus-writes.json` 基线 9 → **4**；`make focus-writes-check` 只降不升。

**验证**：`make focus-writes` = 4（全部在 `focus-target.lisp`）；BUILD-OK；
`make test` TEST-OK；`make smoke` 5/5；`eikonal.eikon` 17/17。Esc/帮助整窗/临时页/
M-x 的窗口逐条验收仍归人工，见 §20。

## 23. 补记（2026-12-06，光标移动路径化与统一内核）

**问题**：块内 C-a/C-e 把 `TEXT-BOX-NODE-INDEX`（块内局部下标）拼成顶层位置，全部
落到块首；C-k 的 range 再从块首算到块后节点，`%DOCUMENT-SURFACE-NORMALIZE-RANGE`
把嵌套起点折成块首，可能把整块放进 kill range。dired/chats 各自写 caret，绕过选区/
affinity/局部重画；chats 还把 buffer 源行号当 `LAYOUT-LINES` 的显示行下标。

**改动**：

- 新增 `LAYOUT-LINE-EDGE-PATH-AT` / `LAYOUT-LINE-NEXT-ROW-START-PATH`，回答
  path+offset；`DOCUMENT-SURFACE-LINE-EDGE`、`COM-DOCUMENT-EDITOR-KILL-LINE`、
  normalize、复制改走 path；块内部分选区复制降级为纯文本。
- 新增 `DOCUMENT-SURFACE-MOVE`（unit + direction）与 `DOCUMENT-SURFACE-APPLY-CARET`
  唯一写入口；方向键 `:character`/`:display-line`、C-a/C-e `:line-edge`、词/段
  `:word`/`:paragraph`、表格 `:table-cell`；dired `:entry`、chats `:heading`。
- 扁平顶层块（code/quote/heading/list-item）允许跨 run 编辑，块内 C-k 接行不再报
  “只支持代码块”。

**验证**：`make test-fast` 215/0；`make test` 382/0；`EIKONAL_RUN=0 ./run.sh`
BUILD-OK；`make smoke` 5/0；`dev/probes/check-cursor-motion.lisp` 23/0；
`check-cursor-writes.py` 导航文件直接写 caret = 0；`make docs` 绿。真实窗口按键仍归
人工（见 §20）。


## 23. 2026-12-08 复核（agent 侧证据）

GP1.1 GUI 包切分收尾后，重新跑了与 D 相关的自动证据：

- `make test`：**TEST-OK**（document 90/90、typesetting 215/215、chat store 24/24 + 核心检查）。
- `make smoke`：**22/22，SMOKE-OK**（离屏 frame、打开/编辑/撤销/存盘）。
- `dev/probes/check-cursor-motion.lisp`：**23/0，CURSOR-MOTION-OK**（块内 C-a/C-e/C-k、
  方向键 kernel、dired :entry、chats :heading）。
- `make typing-latency`：**4.30 ms/stroke**，`D8-TYPING-LATENCY-OK`。
- GP1.1 切包造成的探针回归已修（probe 里的 `eikonal.editor.base:` 引用迁到
  surface/chat，补 `chats-mode`、`word-boundary-offset` 等导出）。

仍归人工的项（本文件 §20–§22 已列）：真实窗口逐条按键（D1 分窗 A/B 打字、D4/D5
布局/焦点、D6 I-beam、D10.5 窗口键入）。agent 无法替代窗口用眼验收；自动证据已全部
绿，代码项无遗留。

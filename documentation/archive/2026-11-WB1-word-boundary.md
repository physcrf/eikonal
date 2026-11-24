# WB1 — 词边界统一（C-左/右、M-d/M-BS）

> 状态：**completed（core；2026-11-05）**——MVP + Stage 0–3、Stage 4 的 core 机制与
> `:subword` 都已落地；具体语言的分词器包（中/日/泰词典）**按文档口径留在独立包**，
> 不在本仓承诺范围。
> 已落地：Stage 0–2 + 5（默认 Unicode provider、document/buffer 两个适配器、
> C-左/右、C-S-左/右、`M-@`、`M-d`/`M-BS` 统一走 `next-word-boundary`）；
> Stage 3（`:code` / `:path` / `:cell` provider + Markdown 围栏内切 `:code`）；
> Stage 4 的 core 机制（`mode-word-boundary-provider`：mode 注册分词器，失败/NIL/
> 越界回落默认，代码/路径 kind 不经过分词器；可选 `:subword`，mode 选项默认关）。
> 分词器本身（中文词典/日文/泰文）按文档口径留在独立包，core 不依赖。
> 结果见 §10。
> 触发：中文文本里 C-左/右 一次跳一整句；surface 与 line view 的“词”还不一样。
> 上位：[architecture.md](../architecture.md) §1.3、[document-model.md](../document-model.md)、
> [mode-system.md](../mode-system.md)、[status.md](../status.md) §3。
> 与 [UD1](2026-11-UD1-unified-document.md) 的关系：**独立**。UD1 管 document 模型（块/路径/源保真），
> WB1 管“文本里的词边界”；两者都碰 `document-position` 转换，但不共享实现。
> 结论先行：\*\*需要统一，但统一的是“边界策略 + 命令入口”，不是把 buffer 和 document
> 的位置算术硬合成一个函数，也不是引入完整语言分析模块。\*\*

## 0. 一句话

把“什么是一个词”收成一个 `next-word-boundary` 协议：\*\*一个策略、两个位置适配器
（buffer / document）、一套命令\*\*；C-左/右、Shift 扩选、M-d/M-BS/M-@ 全部走它。
默认用 Unicode/脚本规则；中文/日文/泰文分词作为可选 provider，不塞进 core。

## 1. 为什么当时不对（2026-11-05 的设计依据）

### 1.1 两套策略，多个调用点

| 路径 | 判定 | 消费者 |
| :--- | :--- | :--- |
| document surface | `document-surface-word-offset`：`alphanumericp` 或 `_` 算词（[document-surface-motion.lisp](../../code/gui/clim-esa/document-surface-motion.lisp#L43)、[L57](../../code/gui/clim-esa/document-surface-motion.lisp#L57)） | `com-document-surface-forward/backward-word`（[L327](../../code/gui/clim-esa/document-surface-motion.lisp#L327)）、`M-d`/`M-BS` 的 range（[text-editing-commands.lisp](../../code/gui/clim-esa/text-editing-commands.lisp#L8)） |
| line view / text-editing | `word-constituent-p`：只把空白和 ASCII 标点当分隔（[predicates.lisp](../../text-editing/code/predicates.lisp#L32)） | `edit:word`：`com-forward-word` / `com-backward-word`（[motion-table.lisp](../../code/gui/clim-esa/base/motion-table.lisp#L63)）、`com-delete-word` / `com-erase-word`（[delete-table.lisp](../../code/gui/clim-esa/base/delete-table.lisp#L190)）、`com-mark-word`（[motion-table.lisp](../../code/gui/clim-esa/base/motion-table.lisp#L158)） |

SBCL 实测：`(alphanumericp #\中)` → `T`，`(alphanumericp #\，)` → `NIL`。
所以 surface 把“今天天气很好”当成一个词、到中文逗号才停；line view 连中文逗号
都不算分隔，直接跨到句号。**同一个 C-左/右，在两种视图里不是同一种位移。**

### 1.2 为什么不能继续各修各的

- 同一份文本、同一个键，line view 和 surface 跳法不同，用户无法形成肌肉记忆。
- `M-d` / `M-BS` 与 C-左/右 可能各按一套边界；移动和删词对不上。
- 以后加代码标识符、路径、camelCase、中文分词，每套规则都要写两遍、测两遍。
- “词边界”是内容语义，不是视图细节；放在 view 文件里本身就放错了层。

> 2026-11-05 核对（T8d 之后）：主编辑区的 line view 已经是**同一块 document surface**
> 上的只读 session，`text-pane` 类已删除；所以表中「line view / text-editing」这一行
> 只剩纯文本缓冲区的兜底路径，用户可见的编辑区/输入框/聊天面板/帮助/包列表全部走
> document surface。MVP 的做法是给缓冲区也留一个适配器，但不把它当第二套用户路径。

### 1.3 用户看到的问题

- 中文里 C-右 从“今”一次跳到逗号前，C-左 一次跳回句首。
- 想让 C-左/右 停到“今天/天气/很好”这种位置，目前完全做不到。
- line view 与 surface 下 `M-d` 删掉的词范围可能不同。

## 2. 目标与判据

### 2.1 不变量

- **I1 一个策略**：给定同一段文本、同一个 mode/kind，line view 与 document surface 得到
  同一条边界。
- **I2 一个命令入口**：C-左/右、Shift 扩选、`M-d`、`M-BS`、`M-@` 共用同一个 boundary/range；
  不出现“移动一套、删词另一套”。
- **I3 C-左/右 只做词位移**：不因为场景变成“上一单元格/上一条消息/上一段”；结构位移用
  `Tab`、`C-上/下`、翻页键。
- **I4 默认无外部依赖**：不装任何语言包也能工作；中文至少不会整句跳，英文/代码不回退。
- **I5 可选分词**：装了中文/日文/泰文 provider 才按词；没有就回落到脚本规则，不报错。
- **I6 位置安全**：软换行、只读 surface、聊天输入框、帮助、表格单元格都只移动当前焦点
  的光标，不误移别的窗格。

### 2.2 验收判据

| 判据 | 内容 | 证明 |
| :--- | :--- | :--- |
| **G1 一致性** | 同一文本在 line view / surface / 聊天输入框 / 帮助里 C-左/右 停在同一组偏移 | `check-word-motion` 的参数化矩阵 |
| **G2 中文不整句** | `今天天气很好，我们出去走走。` 默认至少按字停；中文标点是边界 | 直接断言偏移序列 |
| **G3 英文/代码不回归** | `hello world`、`foo-bar`、`fooBar`、`(a b)` 的边界符合所选 provider | 表驱动用例 |
| **G4 删词一致** | `M-d` / `M-BS` 的范围与 C-左/右 边界一致 | `check-word-motion` + `check-main-surface` |
| **G5 可选分词** | 注册 provider 后按词；卸载后回落；不改变未注册时的行为 | provider 注册/撤销用例 |
| **G6 性能** | 20k 行文档单次按键不产生可测卡顿（与现有 O(n) 扫描同级） | 微基准或复用 `check-layout-perf` 的预算 |

判据按阶段达成：G1/G2/G4 在 Stage 2 末，G3 在 Stage 3，G5 的 core 部分在 Stage 4
（分词器包外置），G6 未做。

### 2.3 非目标

- 不做完整语言分析：不解析句法、词性、语义；只求“词边界”。
- 不把中文词典/统计模型放进 core；分词器是可选包。
- 不重写 `text-editing` 的 `word unit` 内部（见 §3.7）。
- 不让 C-左/右 承担结构导航（表格换格、消息切换、段落跳转）。
- 不做双击选词的新交互（如果以后做，必须复用同一 provider）。
- 不改变现有键位；只改 C-左/右、M-d、M-BS、M-@ 的实现。

## 3. 目标设计

### 3.1 Motion context

```lisp
(defstruct motion-context
  text        ; 当前文本（string）
  offset      ; 字符偏移
  mode        ; 主模式对象（可为 NIL）
  kind        ; :prose / :code / :path / :cell
  language    ; 可选，:zh / :ja / :th …；NIL 表示按脚本判断
  document    ; 有 document 时给，用于位置转换
  pane)       ; 有 surface 时给，用于 apply/refresh
```

- **surface**：`document-surface-motion-context` 已有 `(document text flat-offset)`
  （[document-surface-motion.lisp:116](../../code/gui/clim-esa/document-surface-motion.lisp#L116)），
  扩成 context 即可。
- **line view**：buffer 文本 + `point`，mode 来自 buffer。
- **只读**：同样有 context；只移动 caret，不写 document。
- `kind` 由 mode/节点决定：prose 默认；代码模式 `:code`；表格单元格 `:cell`；路径/URL 可
  由 mode 或命令显式指定。

### 3.2 Boundary 协议

```lisp
(defgeneric next-word-boundary (context direction)
  (:documentation "返回 DIRECTION（:forward/:backward）方向的下一个词边字符偏移。"))
```

- 返回**偏移**，不是谓词；这样“汉字每字一个单元”“分词器给出的词”“代码标识符”都能表达。
- 边界函数必须是纯函数：同 context + direction 得到同一个偏移；不移动光标、不改 document。
- 到文本头/尾返回 `0` / `length`；调用方把“没有位移”当 no-op。

### 3.3 默认 provider（无外部依赖）

默认按 Unicode/脚本规则，不引入词典：

1. **grapheme cluster** 优先：组合字符、emoji ZWJ、变体选择符不能拆成半个字符。
2. 字符类：
   - 空白：分隔；
   - Unicode 标点/符号：分隔；
   - 拉丁/数字/下划线：连续 run 是一个词；
   - 汉字：**每个字一个单元**（Han ideograph 单独断）；
   - 假名/谚文/其他字母：连续字母 run 是一个词（日文假名不逐字，避免更碎）；
   - 其他（emoji 等）：按 grapheme cluster 一个单元。
3. 前向算法：若在词内，走到词尾；若在分隔符，先跳过，再走一个词；到尾部返回长度。
   后向对称。
4. 中文标点 `，。！？；：、“”‘’（）【】《》…` 全部是边界；不再出现“逗号算词内”。

> 这一步就能把“整句跳”消掉；中文默认是“按字”，不是“按词”。要按词见 §3.6。

### 3.4 两个适配器

```text
buffer 适配器：buffer text + point  -> next-word-boundary -> point
document 适配器：document text + flat offset -> next-word-boundary
                -> document-position -> caret
```

- **策略共享，位置算术分开**：buffer 用 `point`，document 用 `(node, offset)`；
  两边都只调用同一个 `next-word-boundary`。
- 转换沿用现有 `document-surface-flat-position` / `document-surface-position-from-flat`
  （[document-surface-motion.lisp:14](../../code/gui/clim-esa/document-surface-motion.lisp#L14)、[L27](../../code/gui/clim-esa/document-surface-motion.lisp#L27)）。
- 软换行仍按逻辑文本算；算完用 `document-surface-apply-motion` 保证光标可见，
  caret affinity 的处理不变。

### 3.5 命令与键位

新增一对命令（名字待定，建议 `com-motion-word-forward/backward`）：

- 在 `motion-table` 与 `document-surface-table` 绑到**同一个命令符号**；
  `text-editing-table` 继承 `document-surface-table`，聊天输入框/帮助自动跟上。
- 移除旧绑定：`motion-table` 的 `com-forward-word`/`com-backward-word` 不再指向
  `edit:word`；`document-surface-table` 的 `com-document-surface-*` 改为同一命令或删除。
- `Shift+C-左/右`：同一 boundary，只扩选区；不要另写一套“扩选词”边界。
- `M-d` / `M-BS`：`%document-editor-word-range` 改为调用同一 boundary；line view 的
  `com-delete-word` / `com-erase-word` 同样改走新命令或新 range。
- `M-@`（mark-word）：同一 range。
- 表格单元格：C-左/右 只在当前 cell 文本内移动；到 cell 边界是 no-op；`Tab`/`S-Tab`
  仍是换格键。不要把 C-左/右 变成“上一格”。
- 聊天转录/帮助：只读 surface，用同一命令；没有编辑能力也允许移动 caret。

### 3.6 Mode/kind provider

默认 provider 是 `:prose`。按 mode 或内容类型注册覆盖：

| kind | 规则 | 默认 |
| :--- | :--- | :--- |
| `:prose` | §3.3 | 默认 |
| `:code` | 整个标识符为一个词；`-`/`_`/`$` 等按语言决定；可选 subword（camelCase） | 先“整标识符”，subword 作为选项 |
| `:path` | `/`、`\`、`.`、`:` 作边界；`-`/`_` 是否算词内按配置 | 路径段 |
| `:cell` | 只在 cell 文本内按 prose；不跨 cell | 同 prose |
| Markdown 围栏内 | 切到 `:code`；正文仍 prose | Stage 3 |

- 注册方式优先用 mode 的泛型/能力（例如 `mode-word-boundary-provider`），不要让 core
  认具体语言包。
- 没有 provider 的 mode 一律回落到默认。

### 3.7 `edit:word` 怎么处理

`text-editing` 是收编的通用库，`word unit` 的算法基于“词字符谓词 + 二元切分”，
表达不了“汉字每字一个单元/分词 token”。**不重写它的内部**，而是：

1. eikonal 的用户命令（C-左/右、M-d、M-BS、M-@）不再走 `edit:word`；
2. `edit:word` 保留给通用/内部路径，或确认没有其他消费者后删除相关绑定；
3. 如果其他包仍用 `edit:word`，给它一个动态 boundary hook，而不是 fork 一份 `word unit`。

### 3.8 可选分词（Stage 4）

- 接口仍是一个 `next-word-boundary` provider；中文/日文/泰文包在加载时注册。
  ✅ core 侧机制已落地：`mode-word-boundary-provider` 泛型；`next-word-boundary` 先问
  mode 的 provider（只对 `:prose`/`:cell`），NIL/抛错/越界/没挪动都回落默认规则；
  `check-word-motion` 88 → 94 项（假分词器按词走、没注册逐字、NIL 回落、抛错回落、
  代码 kind 不经分词器）。
- 中文建议词典最大匹配（CC-CEDICT 类）或统计分词；日文 TinySegmenter 类；泰文词典。
- 分词失败/数据缺失必须回落默认，不阻断编辑。
- 许可证、数据大小、启动/内存成本在独立包里评估；core 不依赖。
- 没有分词器时，C-左/右 是“按字”，不是“整句”；这已经是可接受的默认。

## 4. 工作分解

### 4.0 工作量口径与档位

**1 窗口 = 一次集中改动 + 相关审计**（不是日历时间；估算误差 ±50%）。
最大成本不在 boundary 算法，而在**命令统一、位置适配和一致性审计**。

| 档位 | 范围 | 窗口 | 交付 |
| :--- | :--- | :--- | :--- |
| **止血补丁** | 只改 CJK 判定，不动命令架构 | 1–2 | 不再整句跳；但两套策略仍在，`M-d` 仍可能不一致，不推荐停在 |
| **MVP（推荐先做）** | Stage 0–2 + 5 的清理 | **4–6** | C-左/右 + `M-d`/`M-BS`/`M-@` 统一；默认 Unicode；无 code/path/cell provider、无分词 |
| **完整（不含分词）** | Stage 0–3 + 5 | **6–9** | 加 code/path/cell/Markdown provider；“token”按 mode 落地 |
| **含中文分词** | 完整 + Stage 4 | **+3–5** | 中文词级；词典/统计、许可证/体积评估 |

| Stage | 内容 | 窗口 | 出口 |
| :--- | :--- | :--- | :--- |
| **0** | 契约、失败审计、行为矩阵 | 1 | `check-word-motion` 在当前实现上变红 |
| **1** | 默认 provider + document 适配器 | 1–2 | surface 中文不再整句跳；英文不回归 |
| **2** | buffer 适配器 + 命令统一 | 1.5–2 | G1/G2/G4：line view/surface/聊天/帮助一致 |
| **3** | mode/kind provider | 1–2 | G3：代码/路径/表格/Markdown |
| **4** | 可选分词接口 + 一个示例包 | 3–5 | G5；不装包时行为不变 |
| **5** | 清理、文档、收口 | 1 | 删 `document-surface-word-offset` 旧路；全门禁绿 |

按切片：\*\*MVP = Stage 0–2 + 5 ≈ 4–6 窗口；完整 = +Stage 3 ≈ 6–9；含分词 = +Stage 4
≈ 9–14\*\*。Stage 4 可独立推迟，不影响 Stage 0–3 交付。

> 2026-11-05 落地情况：**Stage 0–3 与 5 已完成**；Stage 4 的 core 机制
> （`mode-word-boundary-provider` + `:subword`）已完成，具体语言分词器包外置。
> Stage 0 的审计 `dev/audits/check-word-motion.lisp` 已接进 `check-all.sh --full`。

### 4.1 Stage 0 — 契约与失败审计（1 窗口）

- 写 `dev/audits/check-word-motion.lisp`：当前实现下断言
  `今天天气很好，…` 在 surface/line view 的边界**不一致**，必须红；
  先手动跑，不接 `run_audit`，Stage 2 绿了再接线。
- 定行为矩阵：prose/code/path/cell × 中文/英文/混合/标点/emoji/组合字符。
- 记录现有两套实现的调用点（本文件 §1.1）。

### 4.2 Stage 1 — 默认 provider + document 适配器（1–2 窗口）

- `next-word-boundary` + 默认 Unicode provider，放 `code/base/word-boundary.lisp`（内部）。
- `document-surface-word-offset` 先改成 provider 的薄包装；行为只改 CJK/标点，英文不动。
- 单测：字符类、grapheme、中文标点、边界 0/len。
- 审计：surface 下 C-左/右 不再整句；旧英文用例全过。

### 4.3 Stage 2 — buffer 适配器 + 命令统一（2 窗口）

- line view 的 C-左/右 改用 provider；`M-d`/`M-BS`/`M-@` 共用 range。
- 新命令绑到 `motion-table` / `document-surface-table`；删旧绑定。
- `check-word-motion` 接线；更新 `check-keybindings`、`check-main-surface`、
  `check-chat-input`、`check-help` 的交互断言。
- 出口：G1/G2/G4；line view 与 surface 的边界逐项相同。

### 4.4 Stage 3 — mode/kind provider（1–2 窗口）

- 代码 provider ✅：整标识符（字母/数字 + `- _ $ ! ? * % + = &`）；`foo-bar` 算一个词。
- 路径 provider ✅：`/ \ . :` 是分隔，其余（含 `-`）算段内。
- 表格 cell provider ✅：`:cell` 用散文规则；**跨格 no-op 要等 layout 路径（Stage 3/4）**。
- Markdown 围栏内切 code ✅：mode 实现 `mode-word-boundary-kind`，按行扫描围栏，
  内容行给 `:code`，开/闭行仍按散文。
- 可选 `:subword`（camelCase）✅：`mode-word-boundary-subword-p` 泛型，mode 说要才开；
  `:CODE` run 里按「小写/数字→大写」「大写缩写→大写+小写」拆（`fooBar`、`HTTPServer`），
  下划线不拆；只影响 `:CODE`，默认关、散文/路径/单元格不变。命令（M-d/M-BS/M-@）与
  C-左/右 共用同一个意见。
- 出口：G3 达成（prose 行为不回退：同一文本在 `:prose` 下与原口径一致）；
  `check-word-motion` 88 项（+13 kind 用例），markdown 包 97 项含围栏 kind。

### 4.5 Stage 4 — 可选分词（2–3 窗口，可推迟）

- **core 机制已落地**：`mode-word-boundary-provider`（mode 注册分词器；失败/NIL/越界
  回落默认，代码/路径 kind 不经过分词器）与 `mode-word-boundary-subword-p`（`:subword`，
  默认关）。
- **外置**：示例中文分词包（词典或统计，按许可证/体积评估）不在本仓；没有包时行为
  不变，包加载失败不阻断编辑。运行时注册/撤销 API 留给分词器包立项时定。
- 出口：G5 的 core 部分已达成；示例包单独发版。

### 4.6 Stage 5 — 清理（1 窗口）

- 删 `document-surface-word-offset` 及重复逻辑；确认没有调用点。
- 更新 `documentation/` 的按键/模式文档；`status.md` 缺口收口。
- 全量门禁；归档本任务。

## 5. 审计矩阵

| 场景 | 断言 |
| :--- | :--- |
| surface：中文 | `今天天气很好，我们…` 不整句跳；逗号是边界 |
| surface：英文 | `hello world` 与旧行为一致 |
| surface：混合 | `用 eikonal 编辑中文` 在拉丁词/汉字边界都正确 |
| line view | 与 surface 同文本同 offset 序列 |
| 聊天输入框 | C-左/右 只动输入框；不误移编辑区 |
| 聊天转录/帮助 | 只读也能移动 caret；不写 document |
| 表格 | cell 内按词；到边界 no-op；`Tab` 仍换格 |
| 代码 | `foo-bar`/`fooBar` 按 provider；不把整行当一个词 |
| 标点 | 中文/英文/Unicode 标点都是边界 |
| 组合字符/emoji | 不拆半个 grapheme |
| `M-d`/`M-BS`/`M-@` | 与 C-左/右 同一 range |
| 性能 | 20k 行不产生可测卡顿；无每次按键整篇重排 |

红种子（用于 Q1-A2 式变异自检）：

- 把默认 provider 改回 `alphanumericp`：中文用例必须红。
- 把中文逗号加进 word 字符：边界用例必须红。
- 只改 surface、不改 line view：一致性用例必须红。
- 把 C-左 在 cell 边界改成“上一格”：表格用例必须红。

## 6. 迁移与回退

- **无磁盘格式变化**；只改命令/按键行为。
- **分步**：Stage 1 先只改 surface（用户感知最直接）；Stage 2 再统一 line view；
  每步保持旧英文行为。
- **回退**：Stage 1/2 保留旧函数包装，出问题切回 `document-surface-word-offset`；
  Stage 5 删除后只能 revert。
- **`text-editing`**：不改内部；如果最终确认没有消费者，删 eikonal 的绑定即可。
- **API**：如果 provider 注册要暴露给包，再走 `eikonal.api` 升版；MVP 先内部。

## 7. 风险

| 风险 | 影响 | 缓解 |
| :--- | :--- | :--- |
| buffer/document 位置转换边角（软换行、末尾） | 中 | 复用现有 flat/position 转换；参数化矩阵覆盖 |
| 焦点错 pane | 高 | 只走 `focus-target` / `document-surface-current-pane`；聊天输入框专项用例 |
| 默认按字被嫌太碎 | 中 | mode 可切 `:segmented`；分词 provider 可选 |
| 代码/路径 provider 过度设计 | 中 | Stage 3 才做；默认 prose 先交付 |
| 分词数据/许可证/体积 | 中 | 独立包；core 不依赖；先不实现 |
| perf：每次按键 O(n) | 低 | 与现状同级；必要时按 revision 缓存 |
| 与 UD1 的位置改动冲突 | 中 | 两边都只通过 document 位置 API；UD1 Stage 1 先落路径时 WB1 只改 adapter |

## 8. 开放问题（Stage 0 前定）

1. **中文默认按字还是按词？**
   建议默认按字（无依赖、可预测）；`:segmented` 由 provider 开启。
2. **日文假名按字还是按 run？**
   建议假名连续 run 当一个词，避免逐字过碎；汉字仍按字。
3. **代码默认整标识符还是 subword？**
   建议整标识符；`:subword` 作为 code provider 选项。
4. **表格 cell 边界 C-左/右 是否跨格？**
   建议 no-op；跨格用 `Tab`/`S-Tab`。
5. **provider 放 core 还是 mode 包？**
   默认 provider 放 core/base；语言/代码 provider 由 mode/包注册。
6. **`edit:word` 是否保留？**
   保留给通用路径，但 eikonal 用户命令不再走；确认无消费者后可删绑定。
7. **分词器选型/许可证？**
   Stage 4 单独评估；不在本任务承诺具体词典。
8. **C-左/右 在只读面板是否应该动 caret？**
   是（聊天转录/帮助已有 caret）；只读不写 document。

## 9. 依赖与并行

- 无强前置；与 UD1 可并行。UD1 的路径位置落地后，WB1 的 document 适配器改一处即可。
- 触碰文件：`code/base/word-boundary.lisp`（新）、`document-surface-motion.lisp`、
  `text-editing-commands.lisp`、`motion-table.lisp`、`delete-table.lisp`、
  `chat-commands.lisp`（键位/命令表）、`dev/audits/check-word-motion.lisp`（新）。
- 不建议和 UD1 的 Stage 1（位置表示）同一窗口改同一批 `document-position` 代码；
  排队或先合并 UD1 Stage 1。

## 10. 结果

> 2026-11-05。MVP（Stage 0–2 + 5）、Stage 3 与 Stage 4 的 core 机制已落地；
> 具体语言分词器包外置。

### 10.1 改了哪些文件

- 新增 `code/gui/clim-esa/base/word-boundary.lisp`：`motion-context` + `next-word-boundary`
  协议 + 默认 provider（只依赖 SBCL 的 `SB-UNICODE`，无外部依赖）。中文按字、中文标点
  是边界；拉丁/数字/下划线、假名、谚文按 run；组合记号/变体选择符/ZWJ 序列按 grapheme
  簇；`alphanumericp` 的旧口径只在非 SBCL 回落。
- 新增 `code/gui/clim-esa/word-motion.lisp`：两个位置适配器 ——
  `document-word-range`（document）与 `%buffer-word-target`（纯文本缓冲区）——以及
  统一命令 `com-motion-word-forward` / `com-motion-word-backward`（C-左/右）、
  `com-motion-word-extend`（C-S-左/右）、`com-motion-mark-word`（M-@）。
  同一命令同时绑在 `document-surface-table` 与 `motion-table`。
- `document-surface-motion.lisp`：`document-surface-word-offset` 改成 provider 的薄包装；
  删 `%document-surface-word-char-p`、`com-document-surface-forward/backward-word`
  与 C-左/右 的旧绑定。
- `base/motion-table.lisp`：C-左/右 不再指向 `com-forward-word`/`com-backward-word`
  （`edit:word` 那条路保留给 M-x 与库内部，见 §3.7）。
- `text-editing-commands.lisp`：`%document-editor-word-range` 改调 `document-word-range`，
  M-d / M-BS 与 C-左/右 同源。
- `chat/chat-commands.lisp`：命令抑制表改用新命令名。
- `dev/audits/check-word-motion.lisp`（新，75 项）：默认 provider 的边界矩阵、协议纯函数、
  document/buffer 适配器、各 surface 命令表的同一命令解析。
- `dev/audits/check-document-editor-window.lisp`：+5 项真实窗口断言（16 → 21）。
- `dev/audits/check-keybindings.lisp`：C-左/右 的期待值改为新命令。
- Stage 3/4：`mode-word-boundary-kind` / `mode-word-boundary-provider` /
  `mode-word-boundary-subword-p` 泛型（mode 声明 kind 与分词器），Markdown 围栏内切
  `:code`；`check-word-motion` 75 → 101 项。
- 文档：本文件、`tasks/README.md`、`status.md`、`documentation/README.md`、`CHANGELOG.md`。

### 10.2 边界矩阵（默认 provider，实际断言值）

| 文本 | C-右 边界序列 | C-左 边界序列 |
| :--- | :--- | :--- |
| `今天天气很好，我们出去走走。` | `1 2 3 4 5 6 8 9 10 11 12 13 14` | `12 11 10 9 8 7 5 4 3 2 1 0` |
| `hello world` | `5 11`（与旧行为一致） | `6 0` |
| `用 eikonal 编辑中文` | `1 9 11 12 13 14` | `13 12 11 10 2 0` |
| `hello, world!` | `5 12 13` | `7 0` |
| `foo-bar` / `fooBar` | `3 7` / `6` | `4 0` / `0` |

组合字符（`e` + U+0301）、单体 emoji、ZWJ 家庭 emoji 都整簇走，中间没有边界。

### 10.3 跑过的命令

```sh
sbcl --non-interactive --load dev/audits/check-word-motion.lisp
#   → 检查数 = 75，失败数 = 0；@@@ ===== 词边界检查数 = 75，失败 = 0 =====

SDL_VIDEODRIVER=offscreen sbcl --non-interactive   --load dev/audits/check-document-editor-window.lisp
#   → 检查数 = 21，失败数 = 0（新增 5 项走真实 document-editor frame）

./dev/check-all.sh --only 'word-motion,keybindings,document-editor,\
document-editor-window,main-surface,chat-input,help,chat-surface,kill-ring,\
command-layer,document-surface,soft-wrap,isearch,chat-markdown,audit-contract,\
undo,session-undo'
#   → 17 个审计全绿，最后一行 === CHECK-ALL-OK ===
```

### 10.4 判据与遗留

| 判据 | 状态 |
| :--- | :--- |
| G1 一致性 | ✅ 所有 surface 命令表（编辑区/输入框/聊天/帮助/包列表/主 surface）解析到同一命令 |
| G2 中文不整句 | ✅ 中文按字，中文标点是边界 |
| G3 英文/代码不回归 | ✅ `hello world`、`foo-bar`、`fooBar` 与旧口径一致；代码/路径/单元格 provider 已落地（Stage 3） |
| G4 删词一致 | ✅ M-d / M-BS / M-@ 与 C-左/右 用同一个 `document-word-range`；窗口审计端到端 |
| G5 可选分词 | 🟡 core 机制完成：`mode-word-boundary-provider` + `:subword`；具体语言分词器包外置，不在本仓判据 |
| G6 性能 | 未做 20k 行微基准；provider 与原实现同为「从光标扫到下一个边界」，命令边界不整篇重排 |

遗留/下一步：

- ~~Stage 3~~：2026-11-05 已完成（code/path/cell provider + Markdown 围栏；
  `mode-word-boundary-kind` 是 mode 给意见的入口）。
- Stage 4：core 机制已做（`mode-word-boundary-provider` + `:subword`）；示例中文分词包
  与运行时注册/撤销 API 外置，不装包时行为不变。
- G6：把 `check-layout-perf` 的预算复用到 20k 行文档的单次 C-右，防止 provider 的
  字符类查表把按键拖慢。

### 10.5 门禁

\`./dev/check-all.sh --only 'word-motion,keybindings,document-editor,
document-editor-window,main-surface,chat-input,help,chat-surface,kill-ring,
command-layer,document-surface,soft-wrap,isearch,chat-markdown,audit-contract,
undo,session-undo'` → **`=== CHECK-ALL-OK ===\`\*\*（17/17，2026-11-05 18:13）。

随后 `--full` 跑出三个与 WB1 无关的失败，已逐个定位（详见 §10.6）：`typeset-surface`
是 f079f4f 的软换行列夹取回归（已修，31/31）；`visual-baseline` 与 `api-surface`
是当时工作区里未提交的行内代码 chip 改动（12 张像素基线 + `render-text` 参数表），
不属于本任务。

修完夹取后重跑相关子集：

```sh
./dev/check-all.sh --only 'typeset-surface,chat-input,document-surface,main-surface,\
chat-surface,document-editor-window,word-motion,keybindings'
#   → === CHECK-ALL-OK ===（8/8，18:24）
#   typeset-surface 31/31、chat-input 57/57、document-surface 108/108、
#   main-surface 93/93、chat-surface 117/117、document-editor-window 21/21、
#   word-motion 75/75、keybindings 失败 0
```

| 审计 | 结果 |
| :--- | :--- |
| `word-motion`（新） | 75/75 |
| `document-editor-window` | 21/21（+5） |
| `document-editor` | 16/16 |
| `document-surface` | 108/108 |
| `main-surface` | 93/93 |
| `chat-input` | 57/57 |
| `chat-surface` | 117/117 |
| `help` | 86/86 |
| `keybindings` | 失败 0 |
| `command-layer` | 46/46 |
| `kill-ring` | 78/78 |
| `soft-wrap` | 43/43 |
| `isearch` | 21/21 |
| `undo` / `session-undo` | 47/47 / 14/14 |
| `chat-markdown` | 56/56 |
| `audit-contract` | 4/4 |

### 10.6 `--full` 的另外三个失败（不是 WB1）

2026-11-05 18:13 的 `--full`（114 个审计）最后一行是
`=== AUDIT-FAILURES: typeset-surface(exit) visual-baseline(exit) api-surface(exit) ===`；
修完夹取后重跑（18:27 起），只剩
`=== AUDIT-FAILURES: visual-baseline(exit) api-surface(exit) ===`（112/114 绿）。
逐个定位：

| 审计 | 原因 | 处理 |
| :--- | :--- | :--- |
| `typeset-surface` 31→28 | f079f4f 把「目标行更短时把 X 夹进最后一个字」改成夹到行右沿；软换行只剩「。」时 ↓ 落到句号之后 | **已修**：X 在行内保留、越过右沿才夹进最后一个字；`typeset-surface` 31/31 与 `chat-input` 57/57 同时绿 |
| `visual-baseline` 12 张 | 工作区里未提交的行内代码 chip 改动（圆角/内缩）改了 heading/emphasis 样例里行内代码的像素 | 归 chip 改动那个窗口：重生成基线并写 CHANGELOG 后再跑 |
| `api-surface` | 同一批未提交改动给 `render-text` 加了 `:background-radius` / `:background-inset`，导出面签名变了（493 不变） | **已处理**：UD1 Stage 1 也改了 `document-position-index` 的定义（访问器→同名函数，签名不变），2026-11-05 一起用 `API_SURFACE_UPDATE=1` 重写了 `api-surface.sexp`（digest `CE3A9D6F4B18CEF6`），CHANGELOG 已记 |

结论：WB1 自身没有回归；`--full` 现在只剩 `visual-baseline` 一条要等 chip 那批未提交
改动收口（重生成 12 张基线即可；在干净 HEAD 上是绿的，已用临时 worktree 对照验证）。

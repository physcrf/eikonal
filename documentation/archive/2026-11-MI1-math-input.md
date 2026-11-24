# MI1 · 数学输入层：从字符串解析器到 TeXmacs 式结构编辑

> 状态：**completed**（2026-11-23；M0–M5 落地，结果见 §7）。开工前先读
> [README.md](README.md) §0 与 §1.1 的规则。
> 
> 依据：2026-11-22 的逐字符 headless 探针与代码审查。**用户校正**：TeXmacs 里
> 输入 `a/` 不是分数；分数入口是 `M-f`（Meta-f）。本文不再把 `a/b` 当 TeXmacs
> 行为；eikonal 当前把 `/` 解析成分数是它自己的扩展，是否保留由 MI1 决定。
> 
> 相关：[eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
> （P4 的前身，结论仍适用）、[formula-nodes.md](../formula-nodes.md)、
> [status.md](../status.md) §3.1「公式直接编辑」。

## 1. 问题（实测，不是印象）

当前公式编辑不是「TeXmacs 式结构编辑」，而是「公式对象 + 完整字符串解析器」：
每次击键都把整个键入串重新 parse；parse 不完整就回落到 `(TEXT "...")`。于是
**中间态不是待补全的结构，而是直立的源码文本**，甚至会被真的写进文档。

逐字符探针（headless，`formula-editor-type-character`）确认：

| 输入 | 当前结果 | 说明 |
| :--- | :--- | :--- |
| `a/` | `(TEXT "a/")` | 分数只在 `a/b` 完整时才出现；TeXmacs 的分数是 `M-f`，不是 `/` |
| `a/b+c` 按到 `+` | 整个分式变 `(TEXT "a/b+")` | 下一个字符才恢复成 `(+ (FRAC A B) C)` |
| `x^2+1` 按到 `+` | 整个上标变 `(TEXT "x^2+")` | 同上；中途退出/保存会把文本写进文档 |
| `(` / `(a+b` | `(TEXT "(")` / `(TEXT "(a+b")` | 只有补上 `)` 才成为 fence；没有自动配对 |
| `theta` | `T` → `(TEXT "th")` → … → `THETA` | 多字母符号名在完成前显示为直立文本 |
| `foo` / `ab` | `(TEXT "foo")` / `(TEXT "ab")` | 连续字母一律直立 text；`a b` 反而是乘积 |
| 选中 `a+b` 按 `^`/`_`/`/`/`+` | 首格变 `(TEXT "^")`，其余清空 | 运算符不是「包选区」，而是「替换成文本」 |
| 公式里按 `Esc` | 打开/收起聊天面板 | `focus-escape` 没有公式分支 |
| 公式里按前向 `Delete` | 实际执行退格 | `api:inline-object-delete` 忽略 `direction` |
| 点击分式后直接打字 | 键被吞掉，公式不变 | compound 格且无键入串时返回 T 但什么都不做 |
| 100 项求和（101 个节点）逐字符输入 | 7.25 ms/字符 | 每次击键重排整条公式，随节点数线性增长 |

代码根因：

- [formula-editor-type-character](../../../eikonal.math/structure.lisp#L1456) 每键重解析整个
  键入串；[formula-typed-value](../../../eikonal.math/structure.lisp#L925) 解析失败就
  回落 `(TEXT ...)`；
- 选区分支 [1467–1468](../../../eikonal.math/structure.lisp#L1467) 把运算符也交给
  `formula-typed-value`，于是 `^` 变成 `(TEXT "^")` 并清空其余格；
- [formula-typed-template](../../../eikonal.math/structure.lisp#L1110) 只认完整模板名，
  没有「部分结构」；[formula-typed-template-deferred-p](../../../eikonal.math/structure.lisp#L1391)
  只对模板做前缀延迟，符号名不做；
- [inline-object-delete](../../../eikonal.math/structure.lisp#L2005) 明确忽略方向；
- [escape-command](../../../eikonal/code/gui/clim-esa/escape-command.lisp#L77) 的 Esc
  落在 `toggle-chat-panel`；
- 每次击键走 `with-formula-edit` → `formula-commit-edit` → `session-edit`
  （[formula-nodes.lisp:314](../../../eikonal.math/formula-nodes.lisp#L314)），并整式重排；
- 测试侧重最终 AST，且明确断言「多字母名字仍是 text」
  （[check-formula-input:115](../../../eikonal.math/tests/check-formula-input.lisp#L115)），
  所以中间态的粗糙不会让门禁变红。

## 2. 目标（出口判据）

1. **部分结构**：任何前缀输入（`a+`、`x^`、`(a+b`、`a/`）在文档里都是带
   `(EMPTY)` 的结构，不是 `(TEXT "...")`；不完整输入不会落盘成文本。
2. **显式结构命令**：TeXmacs 的分数入口 `M-f` 能选中/当前子式包成
   `(FRAC 分子 (EMPTY))` 并把焦点放到分母；空选区时给两个空槽。其它结构键
   （上标、下标、根号、定界符、text、数学开关）先做 §4 M0 的**实测键位表**，
   不凭印象写死。`/` 的语义单独决定（保留为 eikonal 扩展 / 除法 / 字面斜杠），
   并写进文档。
3. **自动配对**：`(`、`[`、`{`、`|`、`⟨` 等开定界符插入配对空结构；补右定界符
   时移出；空配对整体退格删除。
4. **选区 + 运算符**：在结构选区上按结构运算符时执行 wrap，不破坏选区、不产生
   `(TEXT "^")`。
5. **名字与补全**：连续字母是数学标识符（斜体/数学字体）或显式 text，不再一律直立；
   键入前缀时显示内联候选浮层；`theta` 这类名字在完成前不闪烁成直立文本；
   空格/Tab 作为名字终止符。
6. **光标/选区/按键**：公式内所有叶都能按字符定位（不只 text 叶）；Shift+方向键/
   鼠标拖选在公式内可用；`Esc` 在公式焦点下退出公式；前向 `Delete` 向右删；
   compound 格上打字有明确行为（插入最近槽/追加因子），不再吞键。
7. **性能**：击键不重排整条公式（脏路径 + 盒缓存，或合并提交）；给一个可测门槛
   （例如 500 节点以内 p95 < 16ms/键），并进门禁。
8. **测试与文档**：新增交互级审计；`math-editing-roadmap.md`、`status.md` 的
   「仍未做/已落地」与实现对齐。

## 3. 不做

- 不重写 TeX 排版引擎、公式 AST、`inline-object` 协议——这些是资产。
- 不做 TeX 宏展开/catcode/token 流。
- 不在 MI1 里合并 document tree 与 formula tree（两棵树的统一属于更大范围；
  MI1 先用「部分结构 + 编辑器元数据」把输入体验补上）。
- 不在一期做跨 text/公式边界的完整选区（M3 先做公式内；跨边界另立）。

## 4. 分阶段

- **M0 键位/行为对照表（只调查，不改代码）**：在真实 TeXmacs 里逐项确认——
  分数 `M-f`（已确认）、上标、下标、根号、定界符、text、数学开关、光标/选区、
  Backspace/Delete、补全。把「键 → 行为 → 备注」写进本文件 §7；不凭记忆。
- **M1 部分结构 + 显式结构命令**：把 `formula-typed-value` 的文本兜底收成
  「仅显式 text 模板」；为 `/`、`^`、`_`、`(`、`[`、`|` 建部分 AST；实现 `M-f`
  wrap；选区+运算符 wrap；自动配对。
- **M2 名字与补全**：连续字母的 identifier 语义；symbol/template 统一前缀延迟；
  内联候选浮层；空格/Tab 终止；消掉 `theta` 闪烁。
- **M3 光标/选区/按键**：公式内 `(path . offset)` 全叶光标；Shift+方向键/鼠标
  拖选；`Esc` 退出公式；Delete 方向；compound 打字行为。
- **M4 增量排版**：脏路径 + 盒缓存/合并提交；击键延迟门槛进门禁。
- **M5 收口**：交互审计、roadmap/status/README 对齐；full 门禁。

## 5. 验收

```sh
# 现有
make check
make audit-weekly
eikonal.math: make test
eikonal.eikon: make test

# 新增（名字暂定，落地时按审计 manifest 注册）
check-formula-partial-input   # 前缀输入不落 TEXT；a+ / x^ / (a+b / a/
check-formula-structure-keys  # M-f 包分数、选区+运算符 wrap、自动配对
check-formula-identifiers     # 连续字母/符号名/候选浮层/终止符
check-formula-caret-selection # 叶内 offset、Shift/拖选、Esc、Delete 方向
check-formula-typing-perf     # 500 节点以内击键延迟
```

通过条件：现有 249 项 parser 测试 + eikon 82/23 + math 639 不回归；新审计先红后绿；
full `146/146`（审计数会随新增项变化，以 `--list` 为准）。

## 6. 风险

- **`/` 的兼容性**：当前 `a/b` 是 eikonal 的扩展；直接改成「字面斜杠」会破坏现有
  用户肌肉记忆。M1 必须先决定：保留为别名、只保留 `M-f`、还是让 `/` 走除法；
  无论哪种都要在 CHANGELOG/文档写清。
- **两棵树边界**：部分结构和光标/选区都在公式对象内部；跨 text/公式边界需要
  document 层配合，M3 只做公式内，跨边界另立。
- **撤销粒度**：部分 AST 不能把每个中间态都记成 document 事务；一次键入仍应合并成
  一条，提交点要定义清楚。
- **`.eikon` 兼容**：部分结构只存在于编辑期；持久化仍只能写完整表达式/`(EMPTY)`，
  不能让 `(TEXT "...")` 的临时态落盘。
- **键位冲突**：`M-f` 是 global-table 的 Meta 键；`C-m` 已被 eikon 占用；`Tab`
  公式空槽 vs 表格换格；`Esc` 聊天 vs 公式退出。M0 的实测表先列冲突，再定归属。
- **范围蔓延**：不要顺手重写 parser 或排版；M1/M2 只改输入层。

## 7. 结果

### 7.0 M0 键位/行为对照（TeXmacs 2.1.4 源码实测）

没有可运行的 TeXmacs 桌面，但本机可以下载并解包发行版的数据包；下表逐条来自
`texmacs-base 1:2.1.4+ds-3`（`/usr/share/texmacs/progs/…`）的**源码**，不是印象：

| 键 | TeXmacs 2.1.4 行为 | 出处 | eikonal MI1 决定 |
| :--- | :--- | :--- | :--- |
| `M-f` | 把选区/当前子式包成分数；再按 var 依次变 tfrac/dfrac/frac*/cfrac | `math/math-kbd.scm:142-146` | 绑 `M-f` = FRAC 包装 + 焦点分母；不做 tfrac 链 |
| `M-s` | 平方根；`M-s var` 带次数 | `math/math-kbd.scm:147-148` | 绑 `M-s` = SQRT 包装 |
| `M-n` | 一元负号 `make-neg` | `math/math-kbd.scm:149` | 不绑（`-` 键入已得一元负号；`M-n` 留给行移动） |
| `^` / `_` | `make-script` 右上/右下；有选区时把选区当底 | `math/math-kbd.scm:136-141` | 键入解析成 SUP/SUB；选区改为 wrap |
| `(` `[` `{` `|` | 数学里默认自动配对：开定界符插空结构、闭定界符在配对边界移出、选区被包 | `math/math-kbd.scm:512-545`、`utils/edit/auto-close.scm`、`math/math-edit.scm:635` | `(`/`[`/`|` 自动配对；`{…}` 在 eikonal 里是**分组**，前缀 `{a+b` 投影成内部式子；`2(` 隐式乘法 |
| `||` | `| |` 升级成范数 `<||>` | `math/math-kbd.scm:534-535` | `||x||` 两次竖线升级成 `:double-bar`，收尾也要两条 |
| `$` | 数学 ↔ 文本开关 | `math/math-kbd.scm:109-110` | 不绑（eikonal 用 `C-m` 插入公式；文本用 `text` 模板） |
| Esc | **Meta 前缀**（`escape` → `M-`） | `texmacs/keyboard/prefix-kbd.scm:49-55` | 公式焦点下 Esc 退出公式（eikonal 约定，与 TeXmacs 不同：eikonal 没有 Meta 前缀表） |
| Backspace / Delete | `kbd-remove` 向左/向右删；结构内先删结构 | `generic/generic-kbd.scm:65-66`、`generic/generic-edit.scm:191-196` | Backspace 清当前格；Delete 前向删（M3） |
| Tab / Shift-Tab | `kbd-variant` 下一个/上一个变体 | `generic/generic-kbd.scm:54-55` | 不绑公式（空槽跳转仍是 `C-c C-n` / `C-c C-p`） |
| 方向键 / Shift+方向键 | `kbd-left/right/up/down`；Shift 扩选 | `generic/generic-kbd.scm:67-80` | 公式内按盒移动；Shift+方向键扩结构选区（M3） |

### 7.1 实现与验收（2026-11-23）

**M1 部分结构 + 显式结构命令**：`eikonal.math/typed-input.lisp` 新增
`FORMULA-PARSE-PARTIAL-STRING`：完整解析失败时，末尾的二元运算符
（`+ - * / ^ _ = < > <= >= != ->`）变成带 `(EMPTY)` 的结构，未闭合的
`(`/`[`/`|` 变成 FENCE，`{` 是透明分组；**不再**回落 `(TEXT "…")`。
`FORMULA-TYPED-VALUE` 的顺序是完整解析 → 部分结构 → 标识符 → 数字 → NIL
（NIL 表示键入串继续挂起，不写文档）。`M-f`/`M-s` 绑到
`FORMULA-FRACTION`/`FORMULA-SQUARE-ROOT`，语义与 TeXmacs 一致（包选区/当前子式，
焦点进分母/被开方数）。选区 + `^` `_` `/` `+` `-` `*` 与开定界符走
`FORMULA-EDITOR-WRAP-SELECTION*`，不再把 `(TEXT "^")` 写进第一格。

**M2 名字与补全**：parser 的未知多字母名从 `(TEXT …)` 改成数学标识符
（`FOO`/`AB`/`THETA`），符号表优先；`FORMULA-TYPED-TEMPLATE-DEFERRED-P` 仍管模板前缀。
补全候选仍是 `C-c C-\` + 状态行的 `FORMULA-COMPLETION-HINT`（`the` →
`therefore | Theta | theta`）；**没有做悬浮候选框**（见 §7.2 遗留）。

**M3 光标/选区/按键**：`INLINE-OBJECT-DELETE` 按 `:forward`/`:backward` 分派，
`FORMULA-EDITOR-FORWARD-DELETE` 删右侧字符；复合格上键入走
`FORMULA-EDITOR-APPEND-FACTOR`（`(* (FRAC a b) c)`），不再吞键；`Shift+方向键` 通过新的
`INLINE-OBJECT-EXTEND-SELECTION` 扩结构选区；`Esc` 通过
`REGISTER-FOCUS-ESCAPE-HANDLER` 在公式焦点下先退出公式。

**M4 性能**：`math-noads` 的线性符号表查找换成哈希
（`*KNOWN-SYMBOL-NAME-TABLE*`、`*SYMBOL-ENTRIES-BY-NAME*`、
`*SYMBOLS-UNICODE-BY-NAME*`），`operator-noads` / `binary-function-noads` 的
`(append noads …)` 换成尾指针（原来是 O(n²)）。500 节点击键：

| 节点 | mean | p50 | p95 | max |
| :--- | :--- | :--- | :--- | :--- |
| 50 | 0.23–0.40ms | 0–0ms | 1ms | 1ms |
| 200 | 0.95–2.83ms | 1–2ms | 1–2ms | 7–36ms |
| 500 | **3.2–4.7ms** | 2–4ms | **3–6ms** | 14–34ms |
| 1000 | 4.65ms | 4ms | 12ms | 12ms |

优化前 500 节点 p95 约 **59ms**；门槛（p95 < 16ms/键）在
`check-formula-typing-perf` 里。

**M5 收口**：三条新审计进 `dev/check-all.sh --full`（`formula-partial-input` 26 项、
`formula-caret-selection` 12 项、`formula-typing-perf` 4 项）；包侧新增
`check-formula-partial-input`（30）、`check-formula-identifiers`（14）、
`check-formula-caret-selection`（13）、`check-formula-typing-perf`（8）。
`eikonal.math make test` 全过：formula-input 249、structure 79、click 37、nodes 39、
partial 30、identifiers 14、caret 13、perf 8、forms 204、objects 63；
`eikonal.eikon make test` 20 / 82 / 23。

**改动的文件**：`eikonal.math/{structure,typed-input(new),math-objects,noads,unicode,packages}.lisp`、
`eikonal.math/tests/*`；核心 \`code/gui/clim-esa/{base/inline-object-keys,base/packages,
document-surface-commands,escape-command}.lisp`、`code/api/{packages.api-manifest,surface}.lisp\`；
`eikonal.eikon/tests/check-eikon-surface.lisp`（两条旧 TEXT 期望改成标识符）。

### 7.2 遗留（明确未做 / 边界）

- **悬浮候选框**：候选在状态行（`FORMULA-COMPLETION-HINT`），没有像缓冲区补全那样的
  浮层。原因：公式的绘制/命中在 typeset 盒里，做浮层要新的 overlay pane 与盒坐标接线；
  本轮先把候选表/前缀延迟/循环选择做对。需求仍成立，记为下一窗口。
- **Tab 空槽跳转**：TeXmacs 的 Tab 是变体切换；eikonal 公式仍用 `C-c C-n`/`C-c C-p`，
  不复用 Tab（`Tab` 在文档面是缩进/补全）。
- **`M-n` 一元负号**：不绑，避免与行移动冲突；`-` 键入已给一元负号。
- **跨 text/公式边界的完整选区**：仍是 §3 的不做项。
- **部分结构的持久化**：写入文档的仍是完整表达式/`(EMPTY)`；键入串只在编辑期存在。

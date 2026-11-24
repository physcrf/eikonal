# MI2 · 重新实现 TeXmacs 式数学输入引擎

> 状态：**completed**（2026-11-24 归档；44 项中间态审计、math `make test` 全绿）。
> 归档说明：真实窗口试用未单独留记录；归档时 `eikonal.math` 工作树另有「字面定界符」
> 实验的未提交改动，不属于本任务，后续设计债见
> [../tasks/MR1-math-design-review.md](../tasks/MR1-math-design-review.md)。
> 前置：MI1（2026-11-23）把「完整字符串解析」换成了「部分结构 + 增量编辑」，但交互层
> 仍然每键重新解析整条键入串（`FORMULA-EDITED-VALUE`），因此结构会随下一个字符回头
> 改写：`a+b^` 先显示 `(SUP (+ A B) EMPTY)`，再按 `2` 变成 `(+ A (SUP B 2))`；
> `a/` 后按 `(` 会把括号当成相邻因子而不是分母。MI2 把输入层改成真正的增量结构编辑：
> 每次按键只改当前 token/当前子式，不重解析整条公式。

## 0. 目标

1. 任一中间态都是合法结构，且**不会在下一个字符时被改成另一个结构**。
2. 运算符按优先级包住正确的左操作数：`a+b^` = `(+ A (SUP B (EMPTY)))`，
   `a+b*` = `(+ A (* B (EMPTY)))`，`a+b/` = `(+ A (FRAC B (EMPTY)))`。
3. 空槽里的开定界符填充该槽：`a/(b+c)` = `(FRAC A (FENCE :PAREN (+ B C)))`，
   `a+(b)` = `(+ A (FENCE :PAREN B))`。
4. 名字/template/词运算符在边界（空格、运算符、离开）收尾；键入中不闪烁、不落 TEXT。
5. Backspace 先退当前 token，再退空结构（`a+` → `a`），不把不可解析串写成 TEXT。
6. 保留现有公开命令、AST、测试语义；只替换输入引擎内部。

## 1. 不做

- 不改 TeX 排版、AST、document position、presentation。
- 不把 eikonal 改成 TeXmacs 的 concat 树；仍用现有二元/函数形式。

## 2. 验收

- 新增 `tests/check-formula-typing-engine.lisp`：逐前缀检查中间态与最终 AST。
- `eikonal.math make test` 全绿。
- 手工/headless 回放本文 §3 的 bug 列表。

## 3. 待修 bug（2026-11-24 探针）

| 输入 | 旧行为 | 目标 |
| :--- | :--- | :--- |
| `a+b^` → `2` | `(SUP (+ A B) EMPTY)` → `(+ A (SUP B 2))` | `(+ A (SUP B (EMPTY)))` → `(+ A (SUP B 2))` |
| `a+b*` → `c` | `(* (+ A B) EMPTY)` → `(+ A (* B C))` | `(+ A (* B (EMPTY)))` → `(+ A (* B C))` |
| `a+b/` → `c` | `(FRAC (+ A B) EMPTY)` → `(+ A (FRAC B C))` | `(+ A (FRAC B (EMPTY)))` → `(+ A (FRAC B C))` |
| `a/(b+c)` | `(LIST (FRAC A EMPTY) (FENCE ...))` | `(FRAC A (FENCE :PAREN (+ B C)))` |
| `a+(b)` | `(LIST (+ A EMPTY) (FENCE ...))` | `(+ A (FENCE :PAREN B))` |
| `a-(b+c)` | `(LIST (- A EMPTY) (FENCE ...))` | `(- A (FENCE :PAREN (+ B C)))` |
| `a;` 退格 | 可能写成 `(TEXT "a;")` | 回到 `A`，不写 TEXT |

## 4. 结果（2026-11-24）

### 4.1 改动

- `eikonal.math/input-engine.lisp`（新）：增量输入引擎。键入串只表示当前 token；
  `FORMULA-EDITOR-WRAP-TARGET` 按优先级决定运算符包住哪一层；空槽是下一个键入
  位置；相邻原子/括号/模板落在“当前项”；词运算符（`in`/`mod`/`subset`…）在空格
  边界收尾；Backspace 先退 token、再退空结构；Unicode 上下标/定界符/直接符号在
  这一层归一。
- `eikonal.math/formula.lisp`：`formula-edit-state` 新增键入段/token 段、因子上下文、
  postfix 升级、Unicode 符号前缀、范数收尾、透明分组等瞬时槽；修
  `formula-caret-local-box` 的 ftype（5 个参数）。
- `eikonal.math/structure.lisp`：移除旧的 `formula-editor-type-character` /
  `-backspace` / `-finalize-typing`（整串重解析），保留模板、导航、选区、撤销；
  `formula-editor-focus` 在引擎内部移动时不打断一段 undo。
- `eikonal.math/typed-input.lisp`：定界符表加 `{}`（透明分组）与 `⟨⟩`/`⌊⌋`/`⌈⌉`；
  旧 helper 保留给命令层。
- `eikonal.math/math-objects.lisp`：`+fence-pairs+` 加 `:none`（空定界符，透明分组）。
- `eikonal.math/tests/check-formula-typing-engine.lisp`（新）：44 项；逐前缀验证
  中间态稳定，覆盖 §3 的 7 个 bug、词运算符、`{}`/`⟨⟩`/`⌊⌋`/`⌈⌉`、`\alpha`、
  undo 粒度与空槽焦点。
- `eikonal.math/README.md`、本文件、`eikonal/CHANGELOG.md`：对齐说明。

### 4.2 验证

```sh
cd eikonal.math && make test
# check-formula-typing-engine: 44/0
# check-formula-input: 344/0
# check-formula-partial-input: 43/0
# check-formula-click: 49/0
# check-formula-structure: 86/0
# check-formula-undo: 11/0
# check-formula-caret-selection: 12/0
# check-formula-identifiers: 29/0
# check-formula-typing-perf: 10/0
# 其余 TeX 引擎 fiveam 639/0
```

### 4.3 设计决定

- **不是**把 eikonal 改成 TeXmacs 的 concat 树：AST 仍是二元/函数形式，排版引擎、
  document position、presentation 不动。
- 连续键入的边界是导航/点击/显式命令；一段键入（包括它长出的结构）只有第一次
  真改公式时记 undo。第一下没改（把 `a` 打成 `A`）时把记录权留给下一键。
- 点击/方向键进入某个已有子式后，第一下运算符只改这个子式；从空公式或
  刚长出的空槽继续键入时按优先级向外包。这样线性输入 `a+b^2` 仍是
  `(+ A (SUP B 2))`，而点进分母再按 `+` 得到 `(FRAC A (+ B …))`。
- `{…}` 用 `(fence :none …)` 承载、闭合时折回内容，是为了在不改 AST 的前提下
  让部分结构也有边界；持久化里若留下未闭合的 `{` 会保留这个透明 fence，
  math-objects 已能排版（空定界符）。

### 4.4 遗留

- `sin+`：`sin` 在运算符边界先收成 `(SIN (EMPTY))`，`+` 落在空参数上被忽略；
  与 TeXmacs 的“函数名 + 运算符在顶层”不同。不是本次 bug 列表项，未改。
- 悬浮候选框、跨 text/公式边界选区仍按 MI1 的遗留处理。
- `eikonal.math` 工作树里 CP3 的未提交改动仍在；本次只在其上追加，不覆盖
  presentation 代码。

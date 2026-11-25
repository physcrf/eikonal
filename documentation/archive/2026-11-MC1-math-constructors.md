# MC1 · 数学公式构造器与页面命名空间

> 状态：in-progress（2026-11-25 开窗；MC1a/MC1b/MC1d/MC1e 已落地，仅 MC1c
> 编辑引擎迁节点未做）。
> 来源：2026-11-25 对 `quapi.eikon` 的审查 —— 公式被写成 `(text "∫ …")`
> 这类 Unicode 文本，绕过了 `eikonal.math` 的语义层。讨论后确定两条方向：
> 公式改用**构造器 + 语义节点**，不再维护 quoted-list AST 解析器；页面在
> `eikonal-requires` 之外增加受控的 import，允许省略 `eikonal.math:` 前缀。
> 本文件是设计，不是已实现；所有 API 名与 header 字段在开窗时定稿。

## 0. 总览

| 阶段 | 内容 | 依赖 |
| :--- | :--- | :--- |
| MC1a | 语义节点 + 构造器 + `typeset-node`，`big` 改成算符原子 | 无 |
| MC1b | 页面构造器 API、`make-math-formula` 接节点、`node->form` 写回 | MC1a |
| MC1c | 输入引擎 / 结构编辑 / 路径迁到节点协议 | MC1a |
| MC1d | 页面包与 `eikonal-use`：无前缀构造器 | MC1b |
| MC1e | legacy 读取器、删 `form-spec`/`math-noads`、审计与文档 | MC1b/1c/1d |

先做 MC1a/1b 就能让新页面用构造器；MC1c 决定输入层体验；MC1d 决定页面的
命名空间；MC1e 才删旧 parser。

## 1. 目标

1. 公式不再是 quoted list DSL：`make-math-formula` 接收**语义节点对象**，
   页面直接调用构造器。
2. 构造器负责类型/槽位校验；排版层用 `typeset-node` 的 CLOS 分派，不再有
   `form-spec` 表与 `math-noads` 的 `(case (car expr))`。
3. `big` 是**算符原子**，不再带 body 槽：
   ```lisp
   (big :int)            ; ∫
   (big :int 0 'beta)    ; ∫_0^β，canonical
   ```
   上下限用 `sub` / `sup` 构造器；积分体、求和体作为兄弟节点放在 `seq` 里。
4. `.eikon` 写回用构造器形式，页面保持可执行：
   ```lisp
   (eikonal.math:make-math-formula
    (eikonal.math:seq
     (eikonal.math:big :int 0 'beta)
     (eikonal.math:text "d") 'tau ...))
   ```
5. 可选地，在页头声明 import 后正文可省略 provider 前缀；解析规则必须确定、
   冲突可见、写回可复现。

## 2. 现状证据

- `eikonal.math/math-objects.lisp`：公式语法集中在 `form-spec` 与
  `math-noads` 的 head 分派；`big-noads` 的签名是
  `(name &optional lower upper &rest body)`，body 被算符一起吞掉。
- `eikonal.math` 的输入模板 `formula-typed-template` 已经会生成
  `(BIG INT <lower> <upper> <body>)`；公式编辑器实际在操作 expression list。
- `eikonal/file-io/read.lisp` 把正文绑在 `CL-USER` 读；`eikonal-requires`
  只做 provider 声明与白名单，不做符号导入。
- `quapi.eikon` 的若干公式整条是 `(text "∫ …")`、`(text "|") a (text "⟩")`，
  以及用 `(over a)` 代替 `(accent bar a)`；这是内容生成错误，不是 reader 错误。
- 现有 `.eikon` 页面读入后，操作符按**符号身份**查 `*page-operators*`；
  不解决 package 上下文，单纯去掉前缀会 intern 到 `CL-USER`，查不到表。

## 3. 节点模型

### 3.1 类

```text
formula-tree
├── math-atom         变量 / 数字
├── math-text         直立文本，例如 "d"、"if"
├── math-sequence     子节点序列（排版/编辑的顺序单元）
├── math-big          name, sub, sup（name 来自 big-operator 表）
├── math-script       base, sub, sup（普通上下标）
├── math-accent       kind, nucleus
├── math-fence        kind, content
├── math-delimiter    left, content, right
├── math-frac         numerator, denominator
├── math-sqrt         radicand, index
├── math-operator     name, limits, body…
└── ...
```

- 语义根叫 `formula-tree`，内部节点用 `math-*`；**不要**和 K1 的文档级
  `formula-node`（`doc:inline-object` 里包一个 formula 的节点）重名。

- 节点是**不可变**的（构造返回新对象）；撤销/缓存依赖对象身份，修改走
  copy-on-write 或 document 事务。
- `math-atom` 存变量名（string 或 symbol）和值；变量不要依赖临时页面包的
  symbol 身份，推荐 `(var "a")` 作为 canonical 写法。
- `math-big` 的 `name` 是 keyword（`:int`、`:sum`），不是待求值的 symbol；
  `sub`/`sup` 可为 NIL。
- `big` 不再有 body 槽；body 是 `math-sequence` 里的后续兄弟。

### 3.2 构造器 API（示意）

```lisp
(eikonal.math:seq
  (eikonal.math:big :int 0 'beta)
  (eikonal.math:text "d")
  (eikonal.math:var "tau")
  (eikonal.math:fence :bracket
    (eikonal.math:seq
      (eikonal.math:plus
        (eikonal.math:times
          (eikonal.math:accent :bar 'a)
          (eikonal.math:sub (eikonal.math:text "∂") 'tau)
          'a)
        'h))))
```

约定：

- 算符/符号名用 keyword：`:int`、`:bar`、`:angle`、`:bracket`；
- 变量用 `(var "a")`（也接受 `'a`，但 canonical 是 `var`）；
- 文本用 `(text "d")`；数字直接写；
- 序列用 `seq`，避免和 CL `list` 混淆；
- 加减乘除用 `plus` / `minus` / `times` / `divide`（或最终定名），避免和
  CL 的 `+` / `*` 抢符号；
- `sub` / `sup` 对 `math-big` 归一化到它的 `sub`/`sup` 槽：
  ```lisp
  (sub (big :int) 0)          ; => (big :int 0 nil)
  (sup (sub (big :int) 0) 'beta) ; => (big :int 0 'beta)
  ```
  顺序无关；同一槽重复给要报错，不静默覆盖。

`make-math-formula` 只接收 `formula-tree`；老的 quoted list 只由 MC1e 的
legacy importer 处理。

## 4. 页面可执行性

页面层仍然执行真正的 Lisp 函数：

```lisp
(eikonal.math:make-math-formula
 (eikonal.math:big :int 0 'beta)
 :style :display)
```

- 构造器是登记过的页面操作符；参数按页面白名单求值；
- `big` / `make-math-formula` 都是函数，有栈、可断点、可 `print-object`；
- 不再有“公式是数据、parser 在别处”的两层调试断点；
- 需要明确：页面 eval 面比 quoted list 大，构造器必须进白名单，且只允许
  pure 构造器，不能借参数求值调用任意函数。

## 5. 页面命名空间（无前缀）

### 5.1 目标

```lisp
;;; eikonal-version: 1
;;; eikonal-requires: eikonal.base eikonal.page eikonal.math
;;; eikonal-use: eikonal.page eikonal.math eikonal.base

(document
  (make-block-page :heading (list "…") :attributes '(:level 1))
  (make-math-formula (big :int 0 'beta) :style :display))
```

### 5.2 规则

1. 读正文前建**页面包**（名字由文档路径/哈希派生），绑定 `*package*`；
   正文读完前不删。
2. `eikonal-requires` 是依赖声明；`eikonal-use` 是有序 import 列表。
   顺序就是同名冲突时的优先级；两个包导出同名且同优先级 → 报
   `page-import-conflict`，要求显式 `eikonal-imports`，不静默覆盖。
3. 缺 provider 时不能只建空壳：无前缀符号会 intern 不到 provider。要么
   先解析/加载 provider 再读，要么用按名字的延迟解析；二选一并在审计里定死。
4. 变量符号的 identity 要稳定：优先 `(var "a")`（字符串名字）；
   若允许 `'a`，页面包必须活到文档关闭，或统一 intern 到固定变量包。
   临时包读完就删会让 `'a` 变成 uninterned，保存再读不再 `eq`。
5. writer 默认写限定名；只有 header 的 `eikonal-use` 能复现时才写短名。
   短名写回必须保留 import 头，否则 roundtrip 会解析到别的符号。
6. 更稳的替代：受控门面包 `eikonal.doc` 只 re-export 文档 DSL，页面
   `eikonal-use: eikonal.doc`，冲突在门面包里一次解决。MC1d 开窗时在
   “显式多包 import”与“单门面包”之间二选一，默认倾向门面包。

## 6. 写回

- 每个节点类实现 `node->form`，输出构造器调用（不是 quoted list）；
- 页面 writer 用 `node->form`，并保证读回来是同一个对象树（语义相等）；
- 需要覆盖所有节点类；新增节点必须同时加 `node->form` 与 `typeset-node`，
  用审计防止漏掉；
- legacy 页面在 MC1e 迁移/一次性转换后，writer 只写新形式。

## 7. 出口判据

- `make-math-formula` 的公开签名只接受节点，不再接受 quoted list；
- `form-spec` / `math-noads` 的 head 分派从文档读取路径消失；legacy 解析器
  隔离在单独模块，默认不加载；
- 新 `.eikon` 用例覆盖：
  - `big` 无 body、上下限经 `sub`/`sup` 归一化；
  - `accent`、`delim`、`fence`、`seq`、`text`、`var`；
  - 保存 → 重开 → `node->form` 语义相等；
- 页面 import 用例：
  - 单包无前缀可读；
  - 两包同名冲突给出 `page-import-conflict`，不静默选一个；
  - 缺 provider 的失败路径有确定行为；
  - 变量跨保存/重开身份不丢（`var` 或持久页面包）；
- 旧 `(text "∫ …")` 公式被审计拒绝；`quapi.eikon` 的公式重写为构造器版本；
- `eikonal.math` 现有 `make test`、`check-formula-*`、`check-eikon-format`
  全绿；不动无关的 typesetting 行为。

## 8. 所有权与依赖

- `eikonal.math`：`math-objects.lisp`、`formula.lisp`、`input-engine.lisp`、
  `structure.lisp`、新增 `nodes.lisp` / `serialize.lisp`；
- `eikonal.eikon`：页面构造器注册、writer、legacy importer；
- `eikonal` 核心：`code/page/page-whitelist.lisp`、`code/file-io/read.lisp`、
  `code/page/page-header.lisp`（新增 `eikonal-use`/imports）；
- 审计：新增 `check-math-constructors`、`check-eikon-page-package`；
- 与 `eikonal.math` 当前未提交的 typesetting 改动协调：MC1a 先只加节点层，
  不碰排版盒；等那边收口再删 `form-spec`。
- 并发：MC1c 会碰输入引擎和结构编辑，同一时间只开一个窗口改 `eikonal.math`。

## 9. 风险

- **序列化成本被低估**：`node->form` 要覆盖每个节点类；这不是 parser，但仍是
  一套映射，必须用审计防止新节点漏写。
- **输入引擎迁移**：现有模板直接构造 expression list；改成节点后，焦点路径、
  空槽、undo、粘贴都要重测。
- **页面符号身份**：临时页面包会让变量符号失效；`var` 字符串或持久包必须
  在 MC1d 前定死。
- **缺 provider**：当前空壳机制与无前缀 import 冲突；需要明确的延迟解析或
  先加载策略，否则会把“可占位打开”退化成整页失败。
- **页面 eval 面**：构造器进白名单后，参数求值可能被滥用；只允许 pure
  构造器，并保留“未登记操作符 → placeholder”的边界。
- **兼容**：旧 `.eikon` 的 quoted list 不能悄悄变成两种真相；legacy 只做
  单向读取/迁移，writer 只写新形式。

## 10. 不做

- 不做 `(int (0 beta) ...)` 或 `(int big)` 这类反向/分组语法；
- 不保留“同一棵公式既能是 quoted list 又能是节点”的双真相；
- 不把 noad（排版盒）直接当文档 AST；
- 不在本任务里改 typesetting 的视觉设计；只改公式的构造/读取/写回路径。


## 11. 进展（2026-11-25）

已落地（`eikonal.math` 两个提交：`7e5c36a`、`9eca15f`）：

- **MC1a**：`nodes.lisp` 语义节点/构造器/写回，`node-typeset.lisp` 的 CLOS
  排版分派，`legacy-form.lisp` 独立导入 system（默认不加载）；`form-spec` /
  `form-noads` 从主路径删除，`math-noads` 只做节点分派。
- **MC1b**：构造器登记页面白名单；`MAKE-LOAD-FORM` 写
  `(eikonal.math:seq …)` 构造器形式；`eikonal.eikon` 的
  `check-eikon-format` 39 项通过。
- 兼容：结构编辑引擎在 MC1c 之前仍按旧 list 视图工作（从节点派生），
  BIG body 的旧路径编号、`^`/`sup`、`<=`/`leq` 等同义 head 都保留；
  `tests/check-math-nodes.lisp` 31 项。
- 验证：`eikonal.math make test` 18/19 个 check 全绿 + typesetting ASDF；
  第 19 个（typing-engine）因另一并发 session 删除临时 worktree 中断，
  单独重跑 53/53。

MC1d 已落地（`eikonal` `bacb89cd`、`eikonal.eikon` `ac9fe92`）：

- 页头 `;;; eikonal-use: pkg...`（有序）；读正文前建页面包，只 import 导出符号；
  两包同名不同符号（或与 CL 同名）报 `page-import-conflict`；缺 provider 跳过，
  正文得到确定的只读占位；页面包保持存活，`(var "…")` 是稳定身份。
- 写端默认仍写限定名（丢掉 use 不会读错）。
- `tests/check-eikon-page-package` 12/12；`check-eikon-format` 39/39、
  `check-eikon-mode` 94/94。
- `tests/check-math-constructors`（eikonal.math）169 项：每个节点类都有
  `typeset-node`/`node->form`，构造器都登记为页面操作符，legacy 默认不加载。

MC1e 部分落地（`eikonal.math` `27fc492`）：

- `check-math-constructors` 增加旧内容审计：整条公式写成 `(text "∫ …")` 的节点
  被标出，语义化的 `(big :int …)` + `seq` 不误报（172 项）。
- `quapi.eikon` 已转成构造器版本（12 条公式，页面可读、非只读、无旧式文本公式；
  旧文件里 6 条被审计标出）。转换结果暂放工作区
  `quapi.converted.eikon`，需要用户确认后再覆盖论文目录里的原文件。

MC1e 已落地（`eikonal.math` `f9f2fd4`、`eikonal.eikon` `9bde61b`/`de4b76e`）：

- `make-math-formula` 默认只收 `formula-tree` 节点；旧 quoted list 必须走显式
  迁移入口 `eikonal.math:import-legacy-formula-node` /
  `eikonal.eikon:migrate-eikon-file`，legacy system 按需加载，读路径不加载。
- 编辑器内部仍在用派生 list 视图的地方（retypeset、presentation commit、
  clipboard、formula-from-sibling）显式绑定开关，属 MC1c 残债。
- 页面 import 检查 15 项（含 big/accent/fence/seq 存盘重开 `node-equal`）；
  `make test` 20/20 check + typesetting 全绿。

出口判据对照（§7）：

1. 公开签名只收节点：**满足**（默认 NIL，迁移入口显式）。
2. `form-spec`/`math-noads` head 分派从读路径消失、legacy 隔离且默认不加载：**满足**。
3. 新 `.eikon` 用例（big/accent/delim/fence/seq/text/var、存盘重开语义相等）：**满足**
   （delim 另见 quapi 转换页；页面 import 测试 15 项）。
4. 页面 import（单包无前缀、冲突、缺 provider、变量身份）：**满足**（12+3 项）。
5. 旧 `(text "∫ …")` 被审计拒绝；quapi 重写：审计**满足**；
   `quapi.converted.eikon` 已生成（12 条公式、0 条旧式文本公式、页面非只读），
   覆盖论文目录原文件仍需用户确认。
6. 现有 math 测试全绿：**满足**（`make test` 20/20 + typesetting）。

剩余 / 残债：

- **MC1c（不在 §7 出口判据里）**：把 `structure.lisp` / `input-engine.lisp` /
  `typed-input.lisp` 从 `FORMULA-EXPRESSION` 派生 list 视图迁到节点协议，删掉视图。
  当前公开 API 已是节点-only；引擎内部仍通过显式 legacy 开关使用派生视图。
- 归档前把 `quapi.converted.eikon` 落到论文目录（需用户批准）。

## 12. 结果与归档（2026-11-25）

**§7 六条出口判据全部满足**，按 README §0.4 归档：

1. `make-math-formula` 公开签名只收 `formula-tree` 节点；旧 quoted list 由
   `*allow-legacy-formula-forms*` 默认 NIL 拒绝，显式迁移入口
   `eikonal.math:import-legacy-formula-node` / `eikonal.eikon:migrate-eikon-file`。
2. `form-spec` / `math-noads` 的 head 分派从主路径删除；legacy 在独立 system
   `eikonal.math/legacy`，默认不加载，只有迁移入口按需加载。
3. `.eikon` 新用例覆盖 `big`（无 body）/`accent`/`fence`/`seq`/`text`/`var` 与
   存盘→重开 `node-equal`；`delim` 由 quapi 转换页覆盖。
4. 页面 import：单包无前缀、两包冲突 `page-import-conflict`、缺 provider 只读占位、
   变量身份跨存盘；`check-eikon-page-package` 15/15。
5. 旧 `(text "∫ …")` 内容审计（check-math-constructors 172 项）会标出；
   `quapi.eikon` 已重写为 12 条构造器公式（0 条旧式文本公式），并已覆盖论文目录
   原文件，备份在 `quapi.eikon.pre-mc1.bak`。
6. 现有测试全绿：`eikonal.math make test` **20/20** check + typesetting ASDF；
   `check-eikon-format` 39、`check-eikon-mode` 94、`check-eikon-page-package` 15。

**改动的仓库/提交**：

- `eikonal.math`：`7e5c36a`（MC1a 节点/排版/legacy 导入）、`9eca15f`（旧视图
  兼容）、`ba29a17`（构造器审计）、`27fc492`（内容审计 + DELIM）、`cbad7b5`、
  `f9f2fd4`（节点-only 公开 API + 显式迁移）。
- `eikonal.eikon`：`ac9fe92`（页面 import 测试）、`9bde61b`（迁移命令）、
  `de4b76e`（保存/重开 node-equal）。
- `eikonal`：`bacb89cd`（eikonal-use 页面包）、`4ba25541`/`16bfa037`/
  `ac47c9f2`/`58ef7c07`（文档与任务状态）、`756fb76a`（审计 fixture）、
  `e394b4ea`（legacy 迁移文档）。

**遗留（非 §7 验收）**：

- **MC1c**：结构编辑/输入引擎仍通过 `formula-expression` 的派生 list 视图工作
  （`retypeset-formula`、presentation commit、clipboard、formula-from-sibling
  内部显式绑定 legacy 开关）。公开 API 与页面读路径已经是节点-only；按
  [../../../eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
  §12，MC1c 与 MI3.2（typed-run 输入层）必须合并设计，作为 planned 任务，
  不影响本任务出口。
- `check-eikon-cross` 仍因 `eikonal.latex` 里遗留的 `BASE:DOCUMENT` 类引用在
  quickload 阶段失败；与 MC1 无关，另行处理。

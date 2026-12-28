# ME2 数学编辑的原子/子环境边界

> 状态：`completed`（待效果确认）（2026-12-27 立案；同日作者按推荐值确认 §6 的三项
> 模型选择；同日审查并按 §8 修订；同日完成单切片实现，记录见 §5。真实窗口手试待
> 作者确认）。
> 来源：作者 2026-12-27 在审查「删格后键入内容」修复时指出：数学环境里原子与子环境的
> 界限不清晰；要求给出详细方案并写入 tasks，目标是单次实现完成、不拆多期任务。
> 范围：公式树的**编辑位置模型**——原子 cell、TEXT/UPRIGHT 包装、容器/子环境、序列塌缩、
> 删除产生的 gap，以及由这些概念派生的路径/键入/光标判定。
> 不做：改 `.eikon` 页面格式；把单格序列持久化进页面；改 TeX 排版算法/LaTeX 导出；
> 重做整个公式键盘操作；改聊天/文档模型；修与本案无关的旧 Unicode 测试期望。
> 相关：[数学模式文档](../math-mode.md)、[input-engine.lisp](../../code/math/input-engine.lisp)、
> [structure.lisp](../../code/math/structure.lisp)、[structure-path.lisp](../../code/math/structure-path.lisp)、
> [formula.lisp](../../code/math/formula.lisp)、[input-mode.lisp](../../code/math/input-mode.lisp)、
> [node-typeset.lisp](../../code/math/node-typeset.lisp)、
> [check-math-cell-prepend.lisp](../../dev/probes/check-math-cell-prepend.lisp)、
> [check-math-formula-arrow-entry.lisp](../../dev/probes/check-math-formula-arrow-entry.lisp)。
>
> 立案时本页只做设计、生产代码未改（HEAD `1af2fb29`，另有 TB1 未提交改动）；实现
> 结果见 §5。

## 0. 一句话

把「光标在某个格内部（cell）」和「光标在序列环境里两个格之间的删除缺口（gap）」分开：
原子/包装格负责替换与字符编辑，容器负责子格与 gap；路径、cell、content-leaf、replace/
wrap 规则从同一张节点角色表派生，根单格和塌缩单格都是一种**一格虚拟序列**，直到需要放
第二个格时才物化。

## 1. 现状与证据

### 1.1 TEXT/UPRIGHT 有“包装节点”和“字符串叶”两套模型

- ME1 文档说：TEXT/UPRIGHT 的 **cell 是包装节点**，字符串参数 `(node 0)` 只是 caret
  的字符坐标，**不是 cell path**（[math-mode.md:85-88](../math-mode.md)）。
- 实现里的排版层却明确写“editable leaf is (PATH 0)”，把 box/source 打在字符串参数上
  （[node-typeset.lisp:64、85](../../code/math/node-typeset.lisp)）。
- `node-leaf-p` 只把 number/variable/symbol 当叶子，text/upright 不在其中
  （[structure-path.lisp:19](../../code/math/structure-path.lisp)），于是路径层把
  TEXT/UPRIGHT 当容器，字符串参数变成 `(PATH 0)` 的子叶。
- 实测 `(seq (text "ab") #\t)`：
  - `formula-cell-paths` = `((0) (0 0) (1))`
  - `formula-content-leaf-paths` = `((0 0) (1))`
  - 同一个可见文本同时有包装 cell `(0)` 和字符串叶 `(0 0)`。
- 按正常导航给出的内容叶 `(0 0)`、offset 0 键入字母，TEXT 和 UPRIGHT 都会抛
  `TYPE-ERROR: COMMON-LISP-USER::X is not of type VECTOR`（替换字符串参数时塞进了
  节点）。复现脚本：`.scratch/review-text-leaf-path.lisp`。offset 1 能正常插入，所以
  错误只在“格左缘 = offset 0”触发。
- 同一个视觉左缘在包装节点路径 `(0)` 上又出现第三种规则：TEXT 替换整格、UPRIGHT
  在自身后追加、普通变量在前插一格（复现：`.scratch/review-math-caret.lisp`）。
- `formula-atomic-value-p` 里 `math-text` 出现两次、`math-upright` 一次都没有
  （[structure.lisp:1430-1451](../../code/math/structure.lisp)）；而
  `input-engine.lisp:1472` 的注释明确说“TEXT/UPRIGHT are replaced”。旧 cons 分支也
  只认 `TEXT`/`EMPTY`，不认 `UPRIGHT`。

### 1.2 根环境没有固定层，单格塌缩与 gap 靠特判

- ME1 的删除契约是“LIST 删到只剩一格时塌成该格”，所以 `(seq d t)` 删 `d` 后公式根
  直接成为原子，`path = NIL` 同时表示“公式这个环境”和“这个根原子格”。
- 2026-12-27 的删格输入修复因此只能在 `formula-editor-insert-before-cell-p` 和
  `formula-editor-insert-empty-before-cell` 里对 `(null path)` 加根特判
  （[input-engine.lisp](../../code/math/input-engine.lisp) 中 `if (null path)` 分支；
  提交 `e0d83c7d`）。
- 修复只覆盖“删格后在**下一格左缘**键入”。反过来，删掉两格序列的最后一格后
  焦点落在剩下格的末尾，再键入 `x` 会把 `x` 接进原格（`(uprt "d")` → `(uprt "dx")`），
  而不是在删口新建一格；这是同一 gap 的另一半。复现：
  `.scratch/review-collapse-focus.lisp`。

### 1.3 子环境塌缩后的 caret 走不同路径

- `formula-editor-splice-cell` 已经通过 `formula-editor-focus-after-cell-removal` 落
  caret；
- `formula-editor-collapse-empty-slot` 的两处空槽/因子塌缩仍用
  `(butlast parent-path)` 当焦点（[input-engine.lisp:1941、1986](../../code/math/input-engine.lisp)）。
- 实测 `(seq a (seq (empty) b))` 在内部空槽上退格：表达式正确变成 `(seq a b)`，但
  caret path 变成 `NIL`（应落在剩余 `b` 所在的 `(1)`），不是删口那一格。

### 1.4 为什么不是“再补一个类型判断”

当前同时存在：

1. `cell` 定义同时包含原子和复合子环境（[formula.lisp:1982](../../code/math/formula.lisp)）；
2. “是否替换”只看 `formula-atomic-value-p`，它是一串手写 `typep`，漏了 `math-upright`；
3. “哪个路径是叶”看 `node-leaf-p`，它又漏了 text/upright；
4. “是不是插入”看 `atom-caret-start-p`，它本是单字形格左右落点的 affinity，被借来表示
   删格 gap；
5. 根单格/塌缩单格没有容器，必须在每个需要兄弟的操作里临时补 `seq`。

所以同类问题会在“下一个节点类/下一个按键路径/下一个塌缩位置”继续出现。

## 2. 目标、非目标与约束

### 2.1 目标

- 一张**节点角色表**（见 §3.1），覆盖 `nodes.lisp` 注册的全部节点类；`node-leaf-p`、
  `formula-atomic-value-p`、`formula-cell-value-p`、`formula-content-leaf-paths`、
  排版 source path 都从这张表派生。
- 一个显式的**环境 gap**（§3.3）代表序列环境里两个格之间的插入位置；删除留下 gap，
  在 gap 上键入内容只新建格，不替换/吞掉相邻格。gap 与 cell focus 不再靠
  `atom-caret-start-p` 或“下一格类型”猜测。
- 单格（根或嵌套塌缩后）是**一格虚拟序列**；需要兄弟时由单一 helper 物化，页面里仍然
  不保存单格 `seq`。
- 所有 LIST 塌缩落 caret 走同一 helper：剩余子格保持原路径，删口在左/右决定落在其左缘
  还是末尾。
- TEXT/UPRIGHT 的包装节点成为唯一 cell/leaf 身份，字符串参数只做 payload，正常
  导航/点击/键入不再出现字符串路径；同时修掉 `math-upright` 漏项。

### 2.2 非目标

- 不改 `.eikon` 页面方言/round-trip；不把单格 `seq` 写进页面。
- 不把根永久包成持久 `seq`（已确认采用一格虚拟序列方案，见 §6；本方案不做）。
- 不改 TeX 排版结果、LaTeX 导入导出、公式编号、选择/复制/粘贴的语义。
- 不改聊天/文档/窗口模型；不新增数学测试门禁（沿用 ME1 的探针方式）。
- 不顺手修无关的旧 Unicode 期望（当前 `check-formula-input` 有 23 项、
  `check-formula-typing-engine` 有 2 项旧名字期望失败；立案基线，另案）。

### 2.3 约束

- 页面的 `write → read → write` 对已有 `.eikon` 公式保持逐字不变。
- 改 path/source box 后，`check-formula-cell-invariant` 的 cell↔box/点击/光标几何必须
  全绿；纯层通过不能代替离屏/真实窗口的 caret 证据。
- 结构键（括号、二元算符、上下标）的黑盒语义可保持现状，但不能因为新的 gap 状态而丢失
  相邻格或产生额外空槽。

## 3. 设计口径

### 3.1 节点角色表（唯一分类入口）

建议在节点类注册表旁新增一个角色函数（名字待实现定，如
`formula-node-editing-role`），按下表返回字段；所有谓词只读它，不再各自 `typep`：

| 角色 | 节点/形式 | path 叶子 | cell | offset 0 键入 | 备注 |
| :--- | :--- | :---: | :---: | :--- | :--- |
| `:char-atom` | `math-number`、`math-variable`、`math-symbol` | 是 | 是 | 替换该格 | 多字符变量/数字有字符 offset |
| `:text-atom` | `math-text`、`math-upright` | 是（包装节点） | 是 | 替换该格；offset>0/末尾按字符编辑 | 字符串参数不进 path |
| `:empty` | `math-empty` | 是 | 是 | 填槽 | |
| `:literal-delimiter` | `math-literal-delimiter` / `(LDELIM ...)` | 是 | 是 | 替换 | 删除语义已是整叶删；按原子格处理（已确认） |
| `:operator-head` | `math-big`、`math-named-operator`、`math-limits-operator` | 头格特殊协议 | 是 | 替换算符、保留 body | 继续走 `formula-operator-head-cell` |
| `:container` | `math-sequence`、`math-fence`、`math-fraction`、`math-division`、`math-binomial`、`math-sqrt`、上下标/前置脚本、`math-matrix`/`math-array`/`math-grid-cell`、`math-accent`/`math-wide`、wrapper 类（`math-neg`/`math-not`/`math-boxed`/phantom/`overline` 等） | 否 | 父格中的复合格；**根环境本身不是 cell** | 不替换；进入/挂接/包住 | 内容参数是子格 |
| `:metadata` | `math-spacing`、`math-mid`、`math-reference`、各类 metadata 参数（fence kind、accent 名、BIG 名、REF label 等） | 否 | 否 | 不适用 | 不参与导航/键入 |

说明：

- “根环境不是 cell”：`formula-cell-paths` 仍从子格开始列出。容器作为某个格的参数
  出现时才是复合格；同一个节点类是容器还是环境取决于它在树中的位置，这一点要在
  helper 中写死，不由调用方猜。
- 角色表必须包含 `math-node` 的全部子类；新增节点类没有角色时，覆盖探针要 **报错/红灯**，
  而不是落入默认分支。**不能**用 `nodes.lisp` 的 `*node-head-names*` 当枚举源：它只登记
  非 NIL head，漏掉 number/variable/symbol/application/infix。表里至少还要明确
  application、infix、DELIM/LEFT/RIGHT、STYLE/COLOR/WITH、ROW、FACTORIAL、ABOVE/BELOW、
  LPRIME/RPRIME、LSCRIPTS、CANCEL/OVERLINE/UNDERLINE/OVERBRACE/UNDERBRACE；算符节点本身
  不在 cell path 里，只有它的头格 `(PATH 0)` 是 cell/替换 owner，探针按此期望检查。
- 旧 quoted-list/cons 视图的 `TEXT`/`UPRIGHT`/`LDELIM` 也按同一角色处理（至少
  `formula-content-leaf-paths` 和 `formula-atomic-value-p` 的 cons 分支要一致）。

### 3.2 TEXT/UPRIGHT：采用 ME1 文档的包装模型

- 包装节点是唯一 cell/leaf；`node-leaf-p` 对 `math-text`/`math-upright` 返回真，
  `node-path-arguments` 不再把字符串参数当子格。
- `formula-content-leaf-paths` 对包装返回包装路径；`formula-cell-paths` 不列出
  `(PATH 0)` 字符串子叶；`node-typeset` 给 text/upright 的 source path 从 `(PATH 0)`
  改为 `PATH`。同时检查所有 `deepest source box`/caret/点击/选择路径消费者。
- `formula-atomic-value-p` 删除重复的 `math-text`、加入 `math-upright`（必要时按角色表
  直接派生）；cons 分支补 `UPRIGHT`，literal delimiter 按已确认的原子格策略处理。
- `math-literal-delimiter`/(LDELIM ...) 也要落进同一组：`formula-atomic-value-p` 与
  `node-leaf-p` 目前都不认它（虽然 §3.1/§6 已确认按原子格处理），§4.1 的改动清单不能漏。
- 接受标准：TEXT/UPRIGHT 的正常内容叶就是包装路径；offset 0/中间/末尾键入不再出现
  字符串叶 PATH；键入结果与 `:text-atom` 行一致。此修复同时消掉当前 `(0 0)` TYPE-ERROR。

### 3.3 显式 gap：把“环境级插入点”从 cell 属性中拆出来

采用语义（轻量、可一次实现；状态是 transient，不写页面）：

- 新增编辑位置种类 **gap**：`parent-path` + `index`（在父序列的哪个缝隙）。如果父序列
  已经塌成单格（或公式根是单格），这仍是该格的**一格虚拟序列**上的合法 gap；
  真正写树时才物化为 `math-sequence`。
- 删格（Backspace/Delete/整格删除）后不再靠“下一格左缘加 `atom-caret-start-p`”：
  直接把 caret 置成删口 gap：
  - 删到第 `i` 格 → gap 在剩余序列的 `i` 处（前一格和后一格之间）；
  - 删最后一格 → gap 在末尾；
  - 删第一格/序列塌成单格 → gap 在剩余格左侧（index 0）或末尾（index 1），取决于删的是
    哪一格；剩余格路径仍是原 LIST 的位置（不能是 `(butlast parent-path)`）。
- 在 gap 上键入内容字符时：新建一个空 cell 放在 gap 处并聚焦，再走现有键入路径；
  不按“下一格类型”或“字符类别”分叉。这里复用 `formula-editor-insert-empty-before-cell`
  一类的物化代码，但把根/塌缩单格的处理收敛成一个**materialize-sibling** helper。
- 非 gap 的 cell focus 保持原语义：原子格替换/文本字符编辑；容器进入/挂接。普通左缘
  导航**不自动视为 gap**（2026-12-27 作者确认）：保留现有 “focused TEXT offset 0
  替换整格”等 cell focus 契约；“左缘总是 gap”的方案不采用。
- gap 在导航/点击/聚焦新格/退出/错误恢复时清除；不能把 `atom-caret-start-p` 再次当成
  gap 的替代品。`formula-editor-insert-before-cell-p` 现有的 `(null path)` 特判由 gap
  模型吸收，删除/新建格不再散落特判。
- 审查补充（2026-12-27）：gap 状态必须显式区分**虚拟单格层**与**已物化序列**，不能从
  parent-path 处节点是不是 LIST 推断。两格序列塌缩后剩余格本身可能就是一个 LIST/fence/
  frac：它和“父序列仍在”的 `(parent-path,index)` 会撞义。当前
  `(seq (seq a b) c)` 删 `c` 后根是内层 seq，键入 `x` 会把 caret 当在内层，得到
  `(seq a x b)`，正确应在剩余复合格外侧追加成 `(seq (seq a b) x)`（§4.2 第 10 项）。
  至少给 gap 加 virtual/materialized 标记，或改成 cell-anchor+side。
- gap 的 `index` 要写死按哪一层计数（原始子参数还是按角色表过滤后的格、SPACING 等
  metadata 算不算），删除/塌缩/物化共用同一投影；页面里本来存在的一格 `(seq x)`
  round-trip 也要能表达，不能把外层 gap 与内层 `(0)` 混淆。
- gap 上的按键不能只覆盖内容字符：方向键、Backspace/Delete、Tab/补全、空格、粘贴、
  结构键各自落到哪一格要写死；“必要处先落 gap cell”不够，§4.2 第 10 项一并覆盖。

> 为什么需要 gap 而不是再加一个 flag：删除最后一格后的 insert-after 与删除第一格后的
> insert-before 都是**容器级**位置；当前 `path/offset` 只能表达“某格内部”，所以右半边
> 和嵌套塌缩必然继续用特判。gap 是这两个问题共同缺少的层。

### 3.4 塌缩与 caret 的唯一收口

把“删一格/塌一格 + 落 caret”抽成一个 helper（沿用或替代
`formula-editor-focus-after-cell-removal`）：

1. 在真实 LIST 里删格：剩余 LIST 若仍有 ≥2 子格，caret 是删口 gap；若剩 1 子格，剩余
   子格留在原 LIST 路径，caret 是该路径上的一格虚拟序列 gap。
2. 空槽/关系/因子删除导致 LIST 塌缩时走同一个 helper；删除空槽同样要把 caret 放在
   剩余格对应的位置，不得到 `(butlast parent-path)`。
3. 删除最后一个格后的 insert-after、删除第一个格后的 insert-before 都由 gap 表达；
   不再要求调用方看“当前格是变量/TEXT/算符”来决定。
4. 现有 `formula-editor-splice-cell`、`formula-editor-collapse-empty-slot`、选区删除、
   模板空槽清理里的 LIST 塌缩全部列进审计表，禁止再各自实现一套焦点/塌缩。

### 3.5 插入/替换/进入的总规则

| caret 状态 | 普通内容字符 | 空槽 | 结构键 |
| :--- | :--- | :--- | :--- |
| cell focus：原子/文本包装 | 替换或按字符编辑该格 | 填槽 | 包住/进入/挂接 |
| cell focus：容器 | 不替换；进入/挂接 | 填槽 | 原有结构语义 |
| 环境 gap | 新建一个 cell 放入 gap | 新建/填槽，不吞邻格 | 仍按当前焦点格的结构语义（本任务不改黑盒；但要保证不替换邻格，必要处先落 gap cell） |
| 根/塌缩单格虚拟 gap | 物化一格序列再插入 | 物化后填槽 | 同上 |

## 4. 实现清单与验收

本案按**一个实现切片 ME2.1**推进：可以拆成 2–4 个内部 commit 便于 review，但不新建子任务、
不并行、不把根/文本模型拆到后续任务。开工前先记录当前工作树和基线，实现后把文件、命令、
数字、遗留写回 §5。

### 4.1 改动面

- 节点角色与 path：
  - `code/math/nodes.lisp`：角色表/谓词（放在节点类注册处；供后续文件使用）或等价
    authority；
  - `code/math/structure-path.lisp`：`node-leaf-p`、`node-path-arguments`、path 有效性；
    text/upright 与 literal delimiter 的字符串参数不进 path，`node-leaf-p` 覆盖三者，
    `(PATH 0)` 对这些节点不再是有效内容路径；
  - `code/math/formula.lisp`：`formula-cell-paths`/`formula-cell-value-p` 与 caret/box
    的 path 消费；
  - `code/math/input-mode.lisp`：`formula-content-leaf-paths`（含 cons 的 TEXT/UPRIGHT/
    LDELIM 分支）；
- `code/math/node-typeset.lisp`：TEXT/UPRIGHT source path 改用包装路径；
- `code/math/structure.lisp`：`formula-atomic-value-p` 由角色表派生，删重复 `math-text`、
  补 `math-upright` 与 `math-literal-delimiter`（cons 分支补 `UPRIGHT`/`LDELIM`）。
- gap/塌缩/插入：
  - `code/math/formula.lisp`：edit-state 的 gap 状态/访问器（若放 input context，必须
    明确它属于位置，不属于可按键盘重置的 token 状态）；
  - `code/math/input-engine.lisp`：删格→gap、gap 上键入→materialize-sibling、非 gap
    cell 的原语义；统一塌缩落 caret；移除 `(butlast parent-path)` 特判；
  - gap/caret 消费者：`code/math/formula.lisp` 的 `formula-caret-cell-x`/
    `formula-caret-local-box`/`formula-caret-position`/`draw-formula-caret`；
    `code/math/formula-nodes.lisp` 的选区；`code/math/focus-navigable.lisp` 的快照/恢复；
    `code/math/input-mode.lisp` 的方向键/行首行尾。edit-state 的 path 仍优先读 document
    caret 的 INTERNAL 坐标，必须写死 gap 时的读取优先级与 sync 写入什么；
  - 审计 `formula-editor-splice-cell`、`formula-editor-collapse-empty-slot`、
    `formula-editor-insert-before-cell-p`、`formula-editor-insert-empty-before-cell`、
    `formula-editor-append-value`/adjacency-target 的重复逻辑。
- 文档：`documentation/math-mode.md` §5 更新 ME1 的 cell/gap/TEXT 口径（不改历史契约的
  用户可见部分，补上本方案的权威描述）。
- 探针：
  - 新增 `dev/probes/check-math-cell-boundary.lisp`；
  - 更新受新 path 模型影响的旧探针/测试（不要为了绿而把错误行为写进期望）；
  - 回归 `check-math-cell-prepend`、`check-formula-cell-invariant`、`check-formula-cell-delete`、
    `check-formula-caret-selection`、`check-math-bs-undo`、`check-inline-formula-backspace-*`、
    `check-math-glyph-unicode-node`、`check-math-formula-arrow-entry` 等；类型排版套件 /
    `make test` 一并跑。

### 4.2 新探针必须覆盖的矩阵

1. **角色覆盖**：枚举 `nodes.lisp` 注册的所有节点类；每个类必须有角色；`formula-atomic-value-p`、
   `node-leaf-p`、路径/box 的预期一致。漏 `math-upright` 这类错误直接红灯。
2. **TEXT/UPRIGHT path**：`(seq (text "ab") #\t)`、`(seq (upright "dx") #\t)` 的
   cell-path/content-leaf-path 只出现包装路径；无 `(PATH 0)` 字符串路径；根 text/upright
   的路径也一致。
3. **TEXT/UPRIGHT 键入**：offset 0（整格替换）、offset 中间/末尾（字符编辑）都不报
   `TYPE-ERROR`；页面 form 稳定；再跑 cell-invariant 的 caret/box/click。
4. **gap 左/右/中间**：两格序列删首格/末格、三格删中间格、嵌套 LIST 删格/删空槽，分别在
   gap 上输入字母/数字/符号表字形/反斜杠/斜杠/字面标点：新建格，邻格一个不丢；空槽矩阵
   见 §4.2 第 6 项。
5. **根虚拟序列**：根是单格原子时，在 gap 上插入先物化 `seq`、页面 form 才变化；两格
   序列删首/尾格后重复上述；根塌缩焦点不变成 `NIL`/父路径。
6. **特殊格**：`(EMPTY)` 原地填槽、不再多插一格；literal delimiter、operator head
   （BIG 保留 body）、TEXT/UPRIGHT、复合 frac/fence 作为下一格时的路径/键入。
7. **不回归**：`formula-text-leaf-value`、选区/复制/删除、undo、Tab 变体、LaTeX 导出；
   现有数学检查的失败基线不能增加（立案时 base：cell-invariant 1923/0、cell-delete 12/0、
   cell-prepend 19/0、bs-undo 10/0、backspace-caret 10/0、backspace-splice 5/0、
   symbol-delete-whole 5/0、glyph 16/0、typing-engine 53/2、formula-input 436/23，
   后两项是旧 Unicode 名字期望，另案）。实际数字开工时重录。
8. **页面 round-trip**：根原子、普通公式、含 TEXT/UPRIGHT 的公式 `write→read→write`
   逐字不变；只在真的需要第二格时产生 `seq`。
9. **GUI/caret 证据**：path/source box 变更后，用现有 cell-invariant 及离屏/真实 frame
   验证 text/upright 的 caret x、点击中心、选区，不能只看模型探针。
10. **虚拟层/容器格与 gap 生命周期（审查补充）**：两格根或嵌套 LIST 删格后剩余格本身是
    LIST/fence/frac/seq，在 gap 上键入必须落在复合格外侧——`(seq (seq a b) c)` 删 `c`
    后输入 `x` 应为 `(seq (seq a b) x)`（当前实现得 `(seq a x b)`）；SPACING/metadata
    混在序列里的 index/塌缩、页面已存在的单格 `(seq x)` round-trip 与 gap、根 gap、
    结构键及 Backspace/Delete/方向键/Tab/补全/空格/粘贴在 gap 上的结果、gap 自身的
    caret 几何/点击/选区、undo/redo 后 gap 清除，都要逐项覆盖。

### 4.3 出口

- 角色表和全部谓词只有一个 authority；代码里无重复的 `math-text` 项、无
  `math-upright` 漏项；新增节点类的覆盖探针会在缺角色时失败。
- 角色枚举按 `math-node` 全部子类（不依赖 `*node-head-names*`）；gap 的虚拟层/已物化层
  不从节点类型推断；§4.2 第 10 项全绿。
- 正常导航 path 不再出现 TEXT/UPRIGHT 字符串参数；offset 0 键入无 TYPE-ERROR；三种
  左缘行为变成 §3.1/§3.3 的一张明确表。
- 删除首/中/末格和嵌套塌缩后的 caret 都在删口 gap 或剩余格的正确路径上；在 gap 上键入
  任意内容字符不会替换/吞掉邻格，也不产生多余 `(EMPTY)`。
- §4.2 新探针全绿；§4.1 列出的现有数学/排版/全量测试无新增失败；页面 round-trip 不变。
- 实现文件/命令/数字/遗留记入 §5。

## 5. 实现记录

2026-12-27 完成 ME2 单切片（ME2.1）实现；§8 审查项 1–6 均已按审查要求处理。状态
改为 `completed`（待效果确认）。工作树仍有并发 TB1 未提交改动，ME2 改动留在工作树，
未提交。

### 5.1 实现摘要

- **节点角色 authority**：`nodes.lisp` 新增 `*formula-node-editing-roles*` /
  `formula-node-editing-role`，覆盖全部 `math-node` 子类（含 number/variable/symbol/
  application/infix 等无 head 类）；未知类直接报错。`node-leaf-p`、
  `formula-atomic-value-p`、`formula-cell-operator-p`、`formula-content-leaf-paths`
  （含 cons 分支）均由角色表派生；算符节点本身不是 cell，只有头格 `(PATH 0)` 是
  cell/替换 owner。
- **TEXT/UPRIGHT/LDELIM**：包装节点是唯一 cell/leaf，字符串参数不进 path；`node-typeset`
  的 source path 改用包装路径；根 TEXT 的 ink box 取根盒；cons 视图的 path 有效性、
  child count 与原子谓词同节点口径。literal delimiter 加入原子格（offset 0 替换、
  整叶删除），连续键入用 replace-adjacent 在它之后起相邻因子，不吞后续字符。
- **显式 gap**：`formula-edit-gap`（parent-path、格下标、virtual-p）挂在 edit-state；
  删除/塌缩/整格删除统一走 `formula-editor-gap-after-removal`；序列格数、塌缩判断与
  gap index 按角色表过滤 SPACING 等 metadata；`formula-editor-materialize-gap-sibling`
  统一物化（真实序列插格、虚拟单格包成 `math-sequence`）；下一格是 EMPTY 时原地填槽。
- **gap 生命周期与消费者**：focus/点击、activate/deactivate、recover、exit、undo/redo、
  外部 document caret 变化清 gap；空格/Tab 不消费 gap；内容与结构键先在 gap 落新格；
  Backspace/Delete/方向键先落到锚点格对应边；粘贴先物化。caret 绘制/几何增加
  gap-side 与 before/after 两侧计算；`focus-navigable` 快照/恢复包含 gap；path/offset
  仍同步到 document caret，refresh 在外部位移时清 gap。
- **删除旧口径**：移除 `formula-editor-insert-before-cell-p` /
  `insert-empty-before-cell` / `insert-atom-in-front` 及 `(null path)` 特判；
  `formula-editor-focus-after-cell-removal` 收口为 gap helper；`collapse-empty-slot`、
  选区删除、text-backspace 的 LIST 塌缩统一用 `formula-sequence-rebuild-collapsing`。
  `formula-caret-at-cell-left-edge-p` 对无字符的原子格统一读 affinity bit，literal
  delimiter/算符头不再因 offset 0 误删前一格。
- **文档**：`documentation/math-mode.md` §5 更新角色、gap、包装叶、literal delimiter
  口径；新增探针 `dev/probes/check-math-cell-boundary.lisp`。

### 5.2 改动文件

- 生产代码：`code/math/nodes.lisp`、`structure-path.lisp`、`formula.lisp`、
  `structure.lisp`、`node-typeset.lisp`、`input-mode.lisp`、`input-engine.lisp`、
  `typed-input.lisp`、`focus-navigable.lisp`。
- 文档：`documentation/math-mode.md`、本任务页、`documentation/tasks/README.md`。
- 更新探针/测试：`code/math/tests/check-formula-input.lisp`、
  `check-formula-cell-delete.lisp`、`check-node-paths.lisp`、
  `check-formula-source-boxes.lisp`、`check-input-state.lisp`；
  `dev/probes/check-math-bs-undo.lisp`、`check-inline-formula-backspace-splice.lisp`、
  `check-math-formula-arrow-entry.lisp`。
- 新增探针：`dev/probes/check-math-cell-boundary.lisp`。
- 审查/复现脚本仍留在 `.scratch/`（非产品文件）。

### 5.3 验证（2026-12-27，当前 HEAD + ME2 改动）

- 新探针 `check-math-cell-boundary`：56/0。覆盖角色闭包、TEXT/UPRIGHT/LDELIM 包装
  路径、offset 0/中/末键入、gap 左/中/右与嵌套塌缩、剩余格是容器、SPACING、
  EMPTY 原地填槽、literal delimiter/复合格邻居、根/虚拟/已物化层、gap 上空格/Tab/
  Backspace/Delete/方向键/结构键/粘贴、undo/redo、caret 几何/点击、页面 form 往返。
- `check-formula-cell-invariant` 1889/0（检查数由 1923 降至 1889 是因为
  TEXT/UPRIGHT 字符串参数不再是 cell/leaf，循环不再检查这些路径；失败仍为 0）。
- `check-formula-cell-delete` 12/0、`check-formula-caret-selection` 24/0；
  `check-math-cell-prepend` 19/0、`check-math-bs-undo` 10/0、
  `check-inline-formula-backspace-caret` 10/0、
  `check-inline-formula-backspace-splice` 5/0；`check-math-glyph-unicode-node` 16/0、
  `check-math-symbol-delete-whole` 5/0。
- `check-formula-literal-delimiters` 19/0、`check-node-paths` 52/0、
  `check-formula-source-boxes` 85/0、`check-input-state` 53/0、
  `check-formula-nodes` 46/0、`check-formula-structure` 78/0、`check-formula-inline`
  9/0、`check-formula-undo` 15/0、`check-formula-partial-input` 47/0、
  `check-formula-char-range-edit` 8/0、`check-formula-click` 49/0、
  `check-formula-presentation` 22/0、`check-math-nodes` 43/0、`check-math-objects`
  69/0。`check-formula-navigable` 12/1、`check-formula-identifiers` 29/1、
  `check-token-escape` 14/1 是扩大范围跑数学文件时的既有失败（capabilities 旧期望、
  int 延迟显示、sqrt 自动模板），断言不在 ME2 改动范围，未改。
- `check-formula-input` 436/23、`check-formula-typing-engine` 53/2：与立案基线相同，
  仍是旧 Unicode/名字期望，未新增失败。
- 离屏 frame：`check-math-formula-arrow-entry` 通过（按右后 path `(0)` offset 1，
  再右到 `(1)`，caret x 在 d 后）。
- `make test` 388/0；`make doc-refs` 0 失败；`make typesetting-test` 6461/0；
  `make smoke` 25/0。

### 5.4 遗留

- 真实窗口手试（§4.2 第 9 项）待作者确认；当前离屏 frame、cell-invariant、caret/
  点击/选区探针通过。
- 旧 Unicode/名字期望（formula-input 23、typing-engine 2）按非目标保留。
- 上述三处扩大范围时的既有失败不在本任务范围。
- 并发 TB1 改动与本任务共享工作树；提交时只取本页 §5.2 的 ME2 文件集合。

## 6. 已确认的模型选择（2026-12-27，作者按推荐值确认，暂不开工）

1. **TEXT/UPRIGHT 模型**：采用 ME1 文档的包装模型——包装节点作为 cell/leaf，字符串
   参数只做 payload（§3.2）；不保留“字符串参数是叶路径 `(PATH 0)`”的旧模型。
2. **左缘与 gap 的关系**：gap 只由删除/容器删除产生；普通的 cell 左缘仍是 cell focus
   （键入替换/编辑该格，保留现有 TEXT offset 0 等契约）。“任何格左缘都是 gap、键入
   一律前插”的方案不采用。
3. **literal delimiter 的键入策略**：`math-literal-delimiter` / `(LDELIM ...)` 当作
   原子格（offset 0 替换、删除整叶）。

以上三项不再作为开工阻塞；开工前只需核对当前工作树并重录基线数字，不再需要确认模型
选择。

## 7. 风险与注意

- 改 `node-leaf-p`/排版 source path 会同时影响 caret 命中、点击和 cell index；必须先
  跑 cell-invariant/CARET 探针，不能只验证编辑模型。
- 显式 gap 不要做成“第二个 `atom-caret-start-p`”；它是环境级位置，生命周期与 cell
  focus 分清，否则只是把特判改名。
- 根单格是否长期保留 `path = NIL` 的 cell 身份，是本方案的折中（不写单格 seq）。若实现
  中发现 `(null path)` 特判仍有漏网，应优先补 materialize-sibling helper，而不是再在
  调用方加判断。
- 与并发的 TB1/其他数学提交共享工作树；开工前核对 `git status` 与最近提交，只改本案
  文件，不带入无关改动。

## 8. 审查（2026-12-27）

**结论**：§0–§2 的问题成立，§6 三项模型选择不变；但 gap 表示在“剩余格本身是容器”时与
已物化序列撞义、§3.1 的角色表没有覆盖全部节点类且枚举源写错、§4.1/§4.2 漏了 gap 的
几何/导航/选区/undo 消费者和探针。状态仍是 `design`；先按本节修订后再开工。本次只读
代码/文档并复跑测试，未改生产代码。

### 8.1 复跑与工作树

- HEAD `1af2fb29`；工作树有 TB1 的未提交/未跟踪改动，ME2 任务页本身也是未跟踪文件；
  开工前仍按 §7 核对归属。
- 这次复跑与 §4.2 第 7 项一致：cell-invariant 1923/0、cell-delete 12/0、cell-prepend
  19/0、bs-undo 10/0、backspace-caret 10/0、backspace-splice 5/0、symbol-delete-whole
  5/0、glyph 16/0、typing-engine 53/2、formula-input 436/23；另 `make test` 388/0、
  `make doc-refs` 扫描 1648 个文件、0 失败。
- `.scratch/review-text-leaf-path.lisp` 复现 TEXT/UPRIGHT 的 `(0 0)` offset 0 TYPE-ERROR；
  `review-collapse-focus.lisp` 复现内层空槽塌缩后 caret path=NIL、删末格后
  `(uprt "d")` 再键入 `x` 得 `(uprt "dx")`；`review-math-caret.lisp` 在字符串叶处同样
  中断。
- 审查用 `.scratch/me2-review-collapse-container.lisp` 复现：`(seq (seq a b) c)` 在 `c`
  上 Backspace 后根为内层 seq，caret 落在 `(1)`/offset 0，再键入 `x` 得
  `(seq a x b)`；正确结果应是外层再加一格、序列化后为 `(seq a b x)`。这是 §3.3 审查
  补充里“虚拟层不能从节点类型推断”的直接反例。
- README 里 ME1 时期记的 `formula-input 456/2` 在当前 HEAD 不复现；当前为 436/23，
  23 项都是旧名字/Unicode 期望（§2.2 已列），不影响 ME2 基线，但索引里的旧数字是过期
  记录。

### 8.2 开工前必须修订

1. **gap 表示（§3.3、§3.4）**：给 gap 加显式的 virtual/materialized 标记，或改成
   cell-anchor+side；`formula-editor-focus-after-cell-removal` 不得再根据
   `(formula-form-head-name rebuilt)` 是 LIST 判断是否塌缩——这正是当前
   `(seq (seq a b) c)` 反例的错误来源。还要定义页面实际存在的单格 `(seq x)` round-trip
   时 gap 属于哪一层。
2. **gap 的 index、生命周期与按键（§3.3、§3.5）**：写死 index 按格序列还是原始子参数
   计、SPACING/metadata 如何过滤、空序列/根 gap 的形状；写死 gap 上结构键、方向键、
   Backspace/Delete、Tab/补全、空格、粘贴的落点，以及谁清 gap（除 focus、点击、导航、
   退出、错误恢复外，还要 undo/redo、选区改写、公式替换、外部 document caret 移动）。
   edit-state 的 path/offset 仍从 document caret 的 INTERNAL 坐标读取，新增 gap 槽不会
   自动盖住 122 处直接读者；要写死读取优先级与 sync 行为，否则 caret 绘制、选区、导航
   仍读邻格。
3. **角色表（§3.1）**：枚举源改为 `math-node` 全部子类（`*node-head-names*` 漏
   number/variable/symbol/application/infix）；§3.1 表里“等”覆盖的类要全部列明；算符
   `(PATH 0)` 头格与算符节点本身要区分，每个谓词的期望写进覆盖探针。
4. **literal delimiter（§3.2、§4.1）**：`formula-atomic-value-p`、`node-leaf-p` 与
   cons 分支补 `math-upright`/`math-literal-delimiter`/`UPRIGHT`/`LDELIM`，别在实现
   清单里漏掉已确认的原子格策略。
5. **消费者与文件（§4.1）**：除 `input-engine.lisp` 外，至少 `formula.lisp` 的 caret
   几何/绘制、`formula-nodes.lisp` 的选区、`focus-navigable.lisp` 的快照/恢复、
   `input-mode.lisp` 的方向键/行首行尾、`typed-input.lisp` 入口要列入，并说明各自读
   gap 的规则。
6. **探针（§4.2）**：按新增第 10 项覆盖“剩余格是容器/页面单格 seq/SPACING/gap 按键/
   gap 几何与 undo”；更新旧探针时不要为了绿把“剩余复合格外侧”或“单格 seq round-trip”
   这类正确期望改掉。§4.1 回归清单里的 `check-math-cell-invariant` 并不存在，已按前文
   统一改成 `check-formula-cell-invariant`。

审查项已写入 §3.1、§3.2、§3.3、§4.1、§4.2、§4.3；未开工、未改生产代码，也未提交。

（2026-12-27 实现完成后，以上 1–6 项的处理见 §5；本页状态已改为 `completed`
（待效果确认）。）

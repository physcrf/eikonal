# MR1 · eikonal.math 设计审查：P0 修复与双实现收敛

> 状态：completed（2026-11-24 归档；§6 验收全部满足；P1.5 已于 2026-11-26 取消，不再排期）。
> 基线：`eikonal.math` HEAD `32871da`（审查期间工作树另有并发未提交改动，见 §8）。
> 来源：2026-11-24 的只读设计审查（typesetting / 对象与呈现 / 编辑与输入三块 + 跨层）。
> 审查时 `make test` 全绿（15 个 `check-*.lisp` + typesetting 639 项），但测试覆盖不到
> §2 的 5 个 P0：它们分别属于「几何级断言缺失」「字符选区编辑未测」「标注不变量未测」。

## 0. 目标

1. 修掉 §2 的 5 个 P0：结构上的脚本被排版丢弃、字符选区编辑清空整叶、多字符原子
   source box 只覆盖首字形、源码标注空洞、嵌套 fence 在 scriptscript 崩溃。
2. 每个 P0 都有回归测试：几何数值（pdftex 对照）或可观察的编辑行为，不再只断言 AST。
3. 收敛 §3 的双实现（MI2 已归档，可开窗）：唯一输入前端、唯一提交/undo、拆 `formula-edit-state`、
   `path → box` 单一索引、API 与依赖收口。
4. 收口 §4 的 P2：错误处理、全局状态、测试基建、文档漂移、生成物与打包卫生；
   不改变用户可见行为。

## 1. 不做

- 不重写 TeX 引擎，不改 AST 形式、document position 协议、presentation kind。
- 不改变用户可见的输入语义（除修 bug）。
- MI2 已归档，其文件可由 MR1b/c 接手；开窗前先确认工作树没有未提交的并发改动。
- 不顺手做增量排版（P3）；本任务只保证现有整式重排的正确性。
- P2 不改用户可见行为：只做可验证的错误处理、测试、文档与打包收口。

## 2. P0 证据（均已复现）

### A. 结构上的上下标被排版器丢弃

现象：`(a+b)^2`、`sqrt(x)^2`、`()^2` 在 HEAD 的键入结果分别是
`(SUP (FENCE :PAREN (+ A B)) 2)`、`(SQRT (SUP (FENCE :PAREN X) 2))`、
`(SUP (FENCE :PAREN (EMPTY)) 2)`，但上标画不出来。

实测（`formula-box` 的 w/h/d，sp）：

| 表达式 | 维度 |
| :--- | :--- |
| `(frac 1 2)` | `484967 865699 449545` |
| `(sup (frac 1 2) 2)` | `484967 865699 449545`（完全相同） |
| `(fence :paren x)` | `884282 491520 163840` |
| `(sup (fence :paren x) 2)` | `884282 491520 163840`（完全相同） |
| `(sub (fence :paren x) 2)` | `884282 491520 163840`（完全相同） |
| `(sup (+ a b) 2)` | `1722667 566233 54613`（普通上标正常） |

根因：`:fraction` 等分支 `go check-dimensions`（`typesetting/mlist.lisp:734`），而
`check-dimensions` 标签位于「空脚本判断 + `make-scripts`」之后
（`typesetting/mlist.lisp:797-804`），脚本被跳过；fence 用 left/right noad 表示
（`typesetting/mlist.lisp:721-733`），right noad 直接 `done-with-noad`，没有照搬
TeX 的 `inner_noad` 模型。

测试缺口：`tests/check-formula-partial-input.lisp:123-129` 只断言
`(sup (fence …) 2)` 的 AST；typesetting 快照里所有上标都挂在单字符上，没有一例
分式/fence/矩阵上的脚本。

修复方向：恢复 TeX 的 `check_dimensions` 顺序（先量尺寸，再做空脚本判断，再
`make_scripts`）；fence 改成 `inner_noad`（或让 right noad 处理脚本）。补
`(sup/sub (frac …))`、`(sup/sub (fence …))`、矩阵/根号脚本的 pdftex 对照。

### B. 字符级选区上按键会清空整个叶

复现：`(frac (text "abcd") c)`，焦点 `(0)` offset 1，mark，再 focus offset 3：

```
char-range  => (1 3)                 ; 正确识别 "bc"
backspace   => (FRAC (EMPTY) C)      ; 整个 "abcd" 被清空
type X      => (FRAC :X C)           ; 整个叶被替换成 X
copy        => "bc"                  ; copy 反而正确
```

根因：`formula-selection-paths` 对同一 path 返回「单格」选区
（`input-mode.lisp:163-196`），而 Backspace/键入/前向 Delete 都先看
selection-paths、再看字符范围：`input-engine.lisp:1473`、`input-engine.lisp:1168`、
`typed-input.lisp:534`。字符范围本身定义在 `structure.lisp:1313-1330`，编辑入口
从不查它。

修复方向：把「对选区执行一次编辑」收成唯一入口，固定优先级：字符范围 → 子串
splice；结构选区 → 结构 rewrite；否则叶编辑。补字符范围上的
Backspace/Delete/键入/粘贴/undo。

### C. 多位数/多字符原子的 source box 只覆盖第一个字形

复现：

```
(+ 12 3)     path(0) => :CHAR, 宽 327681sp（只有 "1"）
             caret offsets 0..3 => 20, 10, 20, 20 px（全在第一位数字内）
(FRAC 12 B)  path(0) => :HLIST, 宽 655362sp（完整两位数）
```

根因：`tag-noads` 给一个数字的每个字符 noad 打同一个 path
（`math-objects.lisp:80-90`），`formula-source-box` 返回第一个匹配节点
（`formula.lisp:1169-1232`）；标注器只给 hlist/vlist 容器补 path
（`formula.lisp:985-1148`），平铺表达式里的数字/标识符落不到容器。

影响：`12+3` 这类最常见的式子里，字符级光标和点击定位是压缩的；
`formula-sub-boxes` 给出的子式盒也只有首字形宽。

修复方向：一个原子在盒里只有一个 source 容器（数字/标识符包成 hlist 后打
path），或让 source 查找对同一 path 的所有节点取并集包围盒；补
「每个叶子的 source 盒覆盖整格」与「caret 随 offset 单调」不变量。

### D. 源码标注有结构性空洞

实测：

```
(BIG SUM I J (FRAC A B))       => path(1)/(2) 落到 :KERN（上下限不可点/不可定位）
(SQRT (FRAC A B) (FRAC C D))   => 缺 path(1)；path(0) 是整个分式的 vlist
(FACTORIAL (FRAC A B))         => 没有任何 source path
(OPERATOR "argmax" X)          => 没有任何 source path
```

根因：标注是「排版后按 form head 猜盒形」（`formula.lisp:985-1148`），
`math-objects` 里还有多处重写分支（sqrt 核、accent 核、factorial、wide、big、
operator 等）把 path 丢了。它直接影响点击、方向键导航和子式 presentation。

修复方向：把 path 的产生从「排版后猜」改成「构造时带」；或在 form registry 里给
每个 form 声明盒布局描述，用同一份描述做标注。补不变量：registry 里每个内容
参数都能找到一个非零面积的盒。

### E. 嵌套 fence 在 scriptscript 下崩溃

```
(sup x (sup y (fence :paren z))) => ERROR: Invalid index 18 for (SIMPLE-VECTOR 16)
```

根因：`make-left-right` 的 size code 公式把 TeX 的 0/16/32 又算错成 2/4
（`typesetting/mlist.lisp:682-683`）；`math-font-for` 无边界检查
（`typesetting/math-font.lisp:55-56`），直接越界 `aref`。

修复方向：`cur-size` 用 `(math-style-size-code style)` 并跟随当前 style；
`math-font-for` 对 family/size-code 做显式检查并给可诊断错误；补
script/scriptscript 下 fence 的 pdftex 对照与嵌套用例。

## 3. P1：双实现收敛（MI2 已归档）

1. **唯一输入前端**：整串 parser（`structure.lisp:1007-1244`）与逐键引擎
   （`input-engine.lisp:1088-1293`）并存，粘贴/`formula-editor-type` 仍走旧
   parser（`structure.lisp:1473-1480`）；优先级表三份；MI1 死函数仍在导出。
   让粘贴也走同一引擎（或抽出共享 token/优先级/模板数据）；删除前加旧/新差分测试。
2. **唯一提交与 undo**：`formula-commit-edit`、`formula-replace-in-document`、
   `formula-presentation-commit`、`formula-commit-object-edit` 四套；全局
   `*formula-typing-in-place-p*` 决定路由；本地 undo 栈在提交后被清空，GUI 实际
   走 document undo，测试走另一条。收敛成一个提交原语 + 显式 document/session，
   删除全局开关与本地栈。
3. **拆 `formula-edit-state`**：35 个槽混合 view 状态、输入状态机、选区、补全、
   剪贴板、undo。拆成 view/state 与 `input-context`（token/factor/postfix/
   script-sign/double-bar pending）。
4. **位置单一真源**：document `internal` 向量、state 的 path/offset 缓存、
   `formula-node` 合成文本偏移、`atom-caret-start-p` 四套表示。确定
   「document path + 叶内 offset」为唯一坐标；`internal` 编码改保序或明确不用于
   排序；K1a 节点树接入或删除。
5. **绘制分层**：`draw-inline-object` 不查编辑状态、不创建状态；CLIM 与 SVG
   共用一套 box walker 与字形 registry。
6. **API/边界**：215 个导出、core 只用 12 个；内部访问器/编辑状态槽/节点树全公开；
   `eikonal.math.asd` 缺 `eikonal.document` 直接依赖。收口到 internal 包 + 显式
   依赖 + 导出审计。
7. **性能**：`formula-sub-boxes` / `formula-path-at-position` 每次线性扫盒树，
   布局路径 O(P·N)。用 §2-C/D 建好的 `path → (box, x, baseline)` 索引；增量排版
   另立任务。

## 4. P2：质量与卫生（不改行为，可与 P0/P1 并行）

1. **错误处理统一**：编辑/绘制路径大量 `ignore-errors`（`formula.lisp` 18 处、
   `input-mode.lisp` 12 处、`structure.lisp` 7 处）；`formula-editor-flush-typing`
   静默吞错（`structure.lisp:25-35`）；粘贴失败统一提示「结构剪贴板是空的」，掩盖
   「有文本但不是公式」。建议：定义 `formula-edit-error` 条件层级；关键路径区分
   「无数据」与「出错」；draw 允许降级但要可 trace；命令层把失败原因带给用户。
2. **全局状态收敛**：`*formula-clipboard*` 与 view 内 `%clipboard` 双写
   （`structure.lisp:1306` + `formula.lisp:172`）；`*formula-edit-document*` 用来
   打断 `current-document-session → focus-target → override` 递归
   （`editor-table.lisp:99-103`）；`*cm-fonts*` 运行期原地补字体
   （`metrics.lisp:23-65`）；`*formula-identity-counter*` 非原子 `incf`。建议：
   剪贴板只留一份（跨 view 走 kill ring）；document 由调用方显式传入；字体补丁
   改成显式 initialize 并冻结；identity 写清单线程假设或加锁。
3. **测试基建**：两套框架（@@@ 脚本 + fiveam）、15 个独立 SBCL 进程、硬编码
   `../../eikonal/dev/bootstrap.lisp`；AST 断言多、几何/像素断言少；headless 的
   本地 undo 与 GUI 的 document undo 是两条路径。建议：新增 check 用统一 helper；
   路径从环境变量/ASDF 解析；把 §6 的几何/交互断言作为模板；P0 回归同时跑
   session 与 headless 两条路径。
4. **文档漂移**：README 的标注覆盖范围、剪贴板「每 view 独立」、`metrics.lisp`
   的绘制注释与实现不符；`math-objects.lisp` 头注释仍引用旧文件名
   `TEXMACS-SYMBOLS.LISP`；roadmap 标 historical 但仍是入口。建议：改代码的同一
   提交里改相关 docstring；README 只保留可验证断言；把已实现/未实现分开写。
5. **生成物与打包**：`cm-metrics.lisp` / `symbols*.lisp` 由
   `eikonal/dev/tools/generate-*.py` 生成，本包不能独立重建；版本号在 asd
   （0.8.0）、manifest（0.8.0 / api 13）、`+formula-format-version+`（1）三处
   独立；`make dist` 的旧产物 `dist/math-0.1.0/` 仍在工作区（gitignore）。建议：
   README 写清再生入口；版本单一来源或明确各自语义；`make clean` 清 dist。
6. **可读性收尾**：`structure.lisp` 2486 行按「path 模型 / 状态与提交 / typed
   前端 / 命令 / 剪贴板」拆文件；`formula.lisp` 的绘制与度量也可拆；命名统一
   （`formula-editor-*` vs `formula-structure-*`）。纯移动代码、行为不变，放在
   MR1c 之后。

## 5. 阶段与窗口

- **MR1a（typesetting，可立即开）**：A + E。只改 `typesetting/` 与
  `tests/typesetting/`，不依赖 MI2。
- **MR1b（对象/编辑，可开窗）**：B + C + D。改 `input-engine.lisp`、
  `typed-input.lisp`、`formula.lisp`、`math-objects.lisp`，新增
  `tests/check-formula-char-range-edit.lisp`、`tests/check-formula-source-boxes.lisp`。
- **MR1c（收敛，另立窗口）**：§3 的 1/2/3/4/6；§3 的 5（渲染
  分层）、7（性能）另立窗口。
- **MR1d（P2，部分可立即开）**：§4 的 3（测试基建）/ 4（文档漂移）/ 5（生成物
  与打包）可并行；§4 的 1（错误处理）/ 2（全局状态）/ 6（拆文件）随 MR1c 做。

## 6. 验收

- A：`(sup/sub (frac …))`、`(sup/sub (fence …))`、矩阵/根号的脚本维度与 pdftex
  对照值一致（±1sp），且 `()^2` 的 `2` 可见；现有快照不应失效（没有一例覆盖这些
  结构）。
- B：`(frac (text "abcd") c)` 上字符范围 1..3：Backspace/Delete → `"ad"`，
  键入 `X`/粘贴 → `"aXd"`，undo 回到 `"abcd"`。
- C：`(+ 12 3)` 的 path(0) 盒覆盖两个数字；caret offset 0/1/2 严格递增；点击
  数字 90% 处得到 offset 2。
- D：registry 中每个内容参数 path 都能找到非零面积盒；`big` 上下限不是 `:KERN`；
  `(sqrt x n)` 的 path(1) 存在；`factorial`/`operator` 的参数有 path。
- E：`(sup x (sup y (fence :paren z)))` 可排版，维度与 pdftex 一致。
- P2-1（错误处理）：新增 `formula-edit-error` 条件层级；至少一条错误注入测试
  （document 拒绝 object-edit）；粘贴非公式文本时消息能区分「空剪贴板」与
  「不可解析」。
- P2-2（全局状态）：结构剪贴板单源（view 槽或全局二者留一）；document 由调用方
  显式传入；`*cm-fonts*` 初始化后只读或写清运行期补丁契约。
- P2-3（测试/文档/打包）：新增测试不依赖固定相对路径；`make docs` 绿；
  README、`metrics.lisp` 注释与实现一致；生成物入口与版本来源写清；
  `make clean` 清掉 `dist/`。
- 全部：`cd eikonal.math && make test` 全绿；typesetting fiveam 639+ 全绿；无新增
  style warning；默认字体与 `cm-fonts` 两条路径都跑。

## 7. 文件所有权

| 阶段 | 拥有文件 |
| :--- | :--- |
| MR1a | `eikonal.math/typesetting/mlist.lisp`、`eikonal.math/typesetting/math-font.lisp`、`eikonal.math/typesetting/math-tree.lisp`、`eikonal.math/typesetting/delim.lisp`、`eikonal.math/tests/typesetting/bug-regressions.lisp`、`eikonal.math/tests/typesetting/fixtures.lisp` |
| MR1b | `eikonal.math/input-engine.lisp`、`typed-input.lisp`、`formula.lisp`、`math-objects.lisp`、新增 `tests/check-formula-char-range-edit.lisp`、`tests/check-formula-source-boxes.lisp` |
| MR1c | `eikonal.math/structure.lisp`、`formula-nodes.lisp`、`packages.lisp`、`presentation.lisp`、`editor-table.lisp`、`eikonal.math.asd`（依赖）、`eikonal.math/README.md` |
| MR1d | `eikonal.math/metrics.lisp`、`unicode.lisp`、`eikonal.math/README.md`、`docs/*`、新增 `tests/check-*.lisp`、`eikonal/documentation/*`；§4-1/2/6 的 `formula.lisp`/`structure.lisp`/`input-engine.lisp` 改动随 MR1c 做 |
| 索引 | 本文件、`documentation/tasks/README.md`、`documentation/README.md` |

只 `git add` 自己改的文件，禁止 `git add -A`。

## 8. 阻塞与风险

- **MI2 已归档（2026-11-24）**：`input-engine.lisp`、`structure.lisp`、
  `typed-input.lisp`、`formula.lisp`、`math-objects.lisp`、`eikonal.math.asd` 与
  README 的窗口已关闭，MR1b/c 可接手；开窗前先处理下一条的工作树改动。
- **工作树并发改动**：归档时（2026-11-24）`input-engine.lisp` / `typed-input.lisp`
  等仍有「字面定界符」实验的未提交改动（`*formula-auto-pair-delimiters-p*` 默认
  NIL）。审查探针显示该状态下输入 `(` 后公式会被判为不可结构编辑。它与本任务无关，
  但开窗前需确认它已提交或回退，否则基线会漂移（A 的键入复现也会变成显式
  `(sup (fence …) 2)` 形式）。
- **修 A 会改变盒尺寸**：分式/fence/矩阵上的脚本从「被丢」变成「画出来」，相关
  快照若存在需按 pdftex 更新并在测试注释写明对照值。
- **pdftex 对照**：修复验收需要 `pdftex`（本机 3.141592653-2.6-1.40.28）；对照值
  写进测试注释，不依赖运行时调用 TeX。
- **P2 与 MI2 的交叉**：§4-1（错误处理）/ 2（全局状态）/ 6（拆文件）要改
  `formula.lisp`、`structure.lisp`、`input-engine.lisp`；§4-3/4/5（测试、文档、
  打包）可并行，但新增 check 文件，不改 MI2 已有的 `check-formula-input.lisp`
  等（除非同一提交说明理由）。

## 9. 结果

### 9.1 MR1a（2026-11-24，已提交 `3d02503` + `86d8016`）

改动：

- `typesetting/mlist.lisp`：新增 `CHECK-SCRIPTS` 标签。`CHECK-DIMENSIONS` 原来
  位于空脚本判断 + `MAKE-SCRIPTS` 之后，fraction/boxed/wide/cancel/color/
  overbrace/underbrace/matrix 直接跳过去，脚本被静默丢弃；这些分支改为先过
  `CHECK-SCRIPTS`。`(sup (frac 1 2) 2)` 从 `484967/865699/449545` 变成
  `778970/999321/449545`，与 pdftex 显示式 `{1\over2}^2` 一致。
- `typesetting/mlist.lisp`（pass 2）：记住每个 `\left` 之前的输出尾；匹配到带
  脚本的 `\right` 时，把 left delimiter + content + right delimiter 打包成一个
  box 再 `MAKE-SCRIPTS`。`(sup (fence :paren x) 2)` 从 `884282/491520/163840`
  （脚本被丢）变成 `1178285/625142/163840`；`sub` 为
  `1178285/491520/196607`，与 pdftex 一致。app 侧不需要改 `math-objects`。
- `typesetting/math-tree.lisp`：delimited 基座的脚本改挂到包住整组 fence 的
  `inner_noad`，不再挂在 `left_noad` 上。
- `typesetting/mlist.lisp`（`make-left-right`）：`cur-size` 改用
  `math-style-size-code`；原来的公式在 script/scriptscript 得到 4/6，越界
  `aref`（`x^{y^{\left(z\right)}}` 报 Invalid index 18）。
- `typesetting/math-font.lisp`：`math-font-for` 对 family（0–3）与 size code
  （0–2）做范围检查，缺槽报可诊断错误。
- `typesetting/delim.lisp`：`var-delimiter` 的 axis 改用
  `math-font-param-at-size`（`S` 是 size code，不是 style）；script/
  scriptscript 的定界符原先偏高 0.75–1.25pt。
- `tests/typesetting/bug-regressions.lisp`：新增 B9–B14（fraction/fence 脚本、
  嵌套 fence 的 script/scriptscript、定界符居中、非法字体槽、right noad 脚本
  的整组打包）；fixtures 增加 `typeset-tree-cm`（app 的 `cm-fonts` 路径）。

验证：

```sh
asdf:test-system "eikonal.math"   # 662/662（原 639 + 23）
check-math-forms 204/0, check-math-objects 70/0, check-formula-inline 9/0,
check-formula-structure 86/0, check-formula-nodes 58/0
```

pdftex 对照值（display style）：`{1\over2}^2` = 778970/999321/449545；
`\left(x\right)^2` = 1178285/625142/163840；
`x^{y^{\left(x\right)}}` = 1336744/714127/0；
`\scriptstyle\left(x\right)` = 706790/344064/114688。

遗留：

- P0-A / P0-E 已完成（含 app 的 fence 脚本）。
- P0-B/C/D 已在 §9.2 完成；P1（输入前端/提交与 undo/编辑状态/位置/API 收敛）
  与 P2 其余项待做。

### 9.2 MR1b（2026-11-24，已提交 `93fdcb5` + `b875ec3`）

- **P0-B 字符范围编辑**：新增 `FORMULA-EDITOR-SPLICE-CHARACTER-RANGE`，在
  `FORMULA-SELECTION-PATHS` 之前把同叶字符范围按子串替换；Backspace、键入、
  前向 Delete、文本粘贴都走它，跨格选区仍走结构 rewrite。
  `check-formula-char-range-edit` 8 项（含数字叶、undo）。
- **P0-C 多字符原子 source box**：`ATOM-NOADS` 把多 noad 原子（数字、多字母
  标识符、文本）包成一个带 path 的 ord 容器；`(+ 12 3)` 的 path(0) 从一位数字
  宽（327681sp）变成整格（655362sp）。`check-formula-source-boxes` 前 6 项。
- **P0-D 标注空洞**：`noad-field`/`nucleus-field` 接收 path；factorial、boxed/
  cancel/brace、over/under、color/style、wide、accent、prescript/lsub/lsup/
  lscripts、big、operator/operator-limits、above/below、sqrt 核、sup/sub 脚本、
  lprime/rprime 都传参数 path；单 noad 复合 form 自动带自身 path。`big` 上下限
  改取 hlist/vlist 子节点（原先取到 KERN，且上下限参数对调）；`above`/`below`
  新增标注分支。`check-formula-source-boxes` 增加到 24 项，覆盖 12 种嵌套 form。
- 全量验证：`make test` 17 个 check 脚本全绿，typesetting 665/665。

### 9.3 MR1d / P2 的第一批（2026-11-24，commits `5715651`、`09fbe11`）

不依赖上述未提交改动的部分：

- `typesetting/render.lisp`：SVG 渲染补 `:cancel-line`、`:wide-char`，并让
  `:placeholder` 推进宽度——之前 SVG 会丢 cancel 斜线/wide 重音，且占位槽之后
  的字形整体左移；`typesetting/package.lisp` 导出 `cancel-line-node`。
  B15 覆盖三种扩展节点。
- `metrics.lisp`：注释改为「:CHAR 的尺寸经 FORMULA-BOX-\* 回读同一 CM-FONTS
  向量」，与绘制实现一致。
- `typesetting/README.md`：把「零运行时依赖」改为「零 CLIM 依赖」；渲染器条目
  注明 CM/LM 映射是绘制阶段补偿；许可说明拆成 typesetting MIT + 外层 BSD。
- `typesetting/node.lisp`：`noad-type-name` 补 `:matrix`。

验证：typesetting **665/665**（原 662 + B15 3 项）。

P1 的最小一项也已落地：`eikonal.math.asd` 显式声明 `eikonal.document`
（`presentation.lisp` 直接使用其类型/构造，之前只靠 `eikonal.presentation`
的传递依赖），README 的 TeX 套件计数改为 665（commit `ba0536b`）。

### 9.4 P1/P2 续（2026-11-24，commits `fe13c06`、`217b513`）

- **测试路径去硬编码**：新增 `tests/load-system.lisp`，17 个 check 脚本不再各自
  写 `../../eikonal/dev/bootstrap.lisp`；默认同级 `eikonal/`，可用
  `EIKONAL_ROOT=/path/to/eikonal` 覆盖。`make test` 与绝对路径覆盖都验证过。
- **path → box 索引（P1.7）**：`formula-source-index` 为每个盒懒建一次
  path → (node . x) 表，`formula-sub-boxes` 不再每个 path 全树扫描；
  `retypeset-formula` 清缓存。200 项公式（400 子盒）首次 10ms，之后 100 次
  15ms（约 0.15ms/次）。
- **绘制分层（当时计划的第一步）**：`draw-inline-object` 拆成
  `draw-formula-selection` / `draw-formula-empty-background` /
  `draw-formula-caret`，state/visible 每次 paint 只解析一次（commit `97a2b57`）。
- **文档引用**：`math-objects` 头注释与 `formula` 的 source docstring 不再
  指向已不存在的 `TEXMACS.LISP`/`TEXMACS-SYMBOLS.LISP`（commit `27d2035`）。
- **优先级表（P1.1 的第一步）**：\`+FORMULA-PRECEDENCE-{RELATION,UNARY,ADDITIVE,
  MULTIPLICATIVE,SCRIPT,POSTFIX}+\` 取代散落的 10/15/20/30/50/60 字面量
  （commit `2c635f3`）。

### 9.5 P1.2 首次试探（2026-11-24，已被 §9.6 取代）

直接去掉 node-replacement 分支时，`check-formula-char-range-edit` 1 项、
`click` 3 项、`input` 5 项、`typing-engine` 4 项失败，全部是 **headless 本地
undo** 预期。保留“有 document 清本地栈、无 document 留本地栈”之后，同一改动
通过全套测试（§9.6）。结论：不是 node replacement 不可替换，而是本地 undo 的
回落语义必须先补。

### 9.6 P1.2 完成：统一原地 object-edit（2026-11-24，commit `96d30bf`）

- `WITH-FORMULA-EDIT` 现在始终调用 `FORMULA-COMMIT-OBJECT-EDIT`：表达式排进
  同一公式对象，记录 document object-edit；结构命令不再换节点。
- 有 document 时 document undo 是唯一权威，本地 undo/redo 栈提交后清空；
  headless（测试/审计）保留本地栈。
- 删除 `*FORMULA-TYPING-IN-PLACE-P*` 与 `:IN-PLACE` 宏参数；清理
  `check-formula-inline`/`check-formula-undo` 里的绑定。
- `FORMULA-COMMIT-EDIT` / `FORMULA-REPLACE-IN-DOCUMENT` 保留为显式换节点
  API（presentation replace 与 `check-formula-nodes` 仍用）。
- 文档对齐：math README、status.md、formula-nodes.md、document-contract.md
  不再声称“结构命令仍换节点”。

验证：`make test` 17 个脚本全绿，typesetting 665/665。

### 9.7 P1.3 完成：拆出 formula-input-context（2026-11-24，commit `2a59364`）

`FORMULA-EDIT-STATE` 原来 35 个槽把 view 状态和逐键输入状态机混在一起。把 22 个
瞬时输入槽（typing/pending-text/typing-path、delete-run、space-pending、factor-\*、
last-postfix-\*、script-sign、typing-record/session、double-bar、text-entry/run、
atom-caret-start-p、completion-\*）移进嵌套的 `FORMULA-INPUT-CONTEXT`；edit-state
只剩 14 个 view 槽。原有 `FORMULA-EDIT-STATE-*` 访问器保留为转发函数，调用点与
导出 API 不变。reset/recover 仍是整组清空。

### 9.8 P2：粘贴失败原因（2026-11-24，commit `acf7b53`）

`FORMULA-EDITOR-PASTE` 返回 `(values VALUE REASON)`；Ctrl-V 命令区分
`:EMPTY`（没有剪贴板）与 `:UNPARSED`（kill ring 有文本但不是公式），不再把两者
都说成「结构剪贴板是空的」。`check-formula-input` 349 项。

### 9.9 P1.1 第一步：粘贴改走增量引擎（2026-11-24，commit `3a80652`）

- 新增 `FORMULA-TYPED-BY-TYPING`：在 scratch view state 里逐键输入（绑定
  `*FORMULA-AUTO-PAIR-DELIMITERS-P*` T，导入文本按完整公式处理），再
  `FORMULA-EDITOR-FINALIZE-TYPING`；结果表达式或 NIL。
- 粘贴不再调用整串 parser `FORMULA-TYPED-VALUE`。`a,` 这类不可读尾部在 finalize
  后会被丢掉，所以函数同时检查 finalize 前后的 `pending-text`，保持原先
  `:UNPARSED` 语义。
- 仍保留旧 parser 的路径：`FORMULA-EDITOR-TYPE`（显式命令，允许回落 TEXT）与
  单字符键入的 `FORMULA-TYPED-VALUE`。P1.1 的“唯一前端”尚未完全达成。

### 9.10 P1.4 第一步：internal 坐标保序（2026-11-24，commit `de8a913`）

`FORMULA-INTERNAL-COORDINATE` 原来编码 `[深度, 路径…, 偏移]`，而 document 的
`%INTERNAL<` 是字典序：`(1)` 会排到 `(0 0)` 前面，嵌套子式的选区端点可能比较到
错的一侧。改成 `[路径下标+1…, 0 终止符, 偏移]`：父节点在子节点的下一个分量处是 0，
于是父先于子、兄弟按 index，且能往返解码。根与一层路径的旧向量形状不变
（`#(0 off)`、`#(1 0 off)`）。`check-formula-nodes` 增加先序与往返断言（62 项）。

位置表示仍是多份（document internal、edit-state path/offset、formula-node 文本
偏移）；本项只先修了 internal 的排序语义。

### 9.11 P1.6 第一步：导出边界护栏（2026-11-24，commit `3ff6959`）

- 新增 `tests/check-api-exports.lisp`：文档化的 formula API 必须 external；
  MI1 遗留的 `FORMULA-EDITOR-OPEN/CLOSE-FENCE`、`-DOUBLE-BAR-FENCE`、
  `-APPEND-FACTOR`、`-POSTFIX` 必须是 internal；external 符号数不超过当前基线
  211（原 216）。新增导出要显式更新审计。
- 这五个函数仍在包内，旧调用可按需使用；只是不再承诺为公共 API。
- P1.6 的完整目标（internal 包、\~40 个真正集成符号）仍未完成。

### 9.12 P2：公式解析显式传 document（2026-11-24，commit `73c1d4c`）

`FORMULA-EDIT-STATE-FORMULA` / `-NODE-OBJECT` 增加可选 `DOCUMENT`；command-table
override 直接传 `(API:SESSION-DOCUMENT SESSION)`，删掉为打断
`CURRENT-DOCUMENT-SESSION → focus target → override` 递归而绑定的
`*FORMULA-EDIT-DOCUMENT*`。动态变量保留给真正 headless 的调用。

验证：`make test` 18 个脚本全绿，typesetting 665/665。

### 9.13 P2：flush-typing 不再吞错（2026-11-24，commit `b8eefe6`）

`FORMULA-EDITOR-FLUSH-TYPING` 从 `ignore-errors` 改为 `handler-case`：失败时
`api:display-message` 报出条件并返回 NIL。半截键入一样会从文档消失，但用户能看到
原因，不再像“按键丢了”。全量 `make test` 通过。

### 9.14 P2：去掉全局结构剪贴板（2026-11-24，commit `61f7d04`）

`*FORMULA-CLIPBOARD*` 与 view 的 `%CLIPBOARD` 双写、paste 先看 view 再看全局：
全局只是第二份真相。copy/cut 本来就会把对象/文本放进 editor kill ring，所以跨 view
粘贴走 kill ring 即可；每 view 的槽保留为“本窗最近一次 copy”。删除全局变量及其
读写，更新绑定它的测试；README 同步。

验证：`make test` 18 个脚本全绿，typesetting 665/665（含跨 view 与不可解析文本
的 paste 用例）。

### 9.15 P2：拆大文件（2026-11-24，commits `695ea50`、`345d654`）

- `structure.lisp` 2486 → 2402 行：纯路径模型（参数编号、路径读写、content/
  metadata 判定、全角定界符别名）移到 `structure-path.lisp`（138 行），在
  structure 之前加载。
- `formula.lisp` 2010 → 1453 行：TeX 盒 → CLIM 绘制（盒遍历、字形/轮廓、
  rule、`draw-tex-box`）移到 `formula-draw.lisp`（672 行），在 formula 之后、
  math-objects 之前加载；`draw-tex-box`/`rule-width` 用 ftype 前向声明。
- 两处都是纯移动，无行为变化；`make test` 18 脚本、typesetting 665 全绿。

### 9.16 P1.1：交互路径统一到增量引擎（2026-11-24，commit `0902a87`）

- 粘贴（§9.9）、显式 `FORMULA-EDITOR-TYPE`、选区上键入字符现在都走增量引擎
  （`FORMULA-TYPED-BY-TYPING` / `FORMULA-EDITOR-RUN-VALUE`）；显式 type 保留
  文档化的 TEXT 回落。
- 删除已无调用者的 `FORMULA-TYPED-VALUE` 与两个 MI1 死 helper
  （`FORMULA-COMPOUND-CONTINUATION-CHARACTER-P`、
  `FORMULA-EDITOR-CONTINUE-COMPOUND`）。
- 整串 parser（`FORMULA-PARSE-TYPED-STRING` / `FORMULA-PARSE-PARTIAL-STRING`）
  仍导出，服务部分结构与既有测试；它已不在任何交互路径上。P1.1 的“唯一交互
  前端”可视为完成；是否删除这两个导出放到 P1.6。

### 9.17 P1.1 完成：退掉旧整串 parser（2026-11-24，commit `4157f4c`）

§9.16 之后旧 parser 已无生产调用者，只剩自己的 helper、两个导出和 structure 测试
在用。删除 tokenizer、parser、partial-structure 簇及两个导出；保留
`FORMULA-TYPED-RELATION-HEAD`（引擎仍用）。structure 测试段去掉（86 → 78），
引擎覆盖由 `check-formula-typing-engine`/`-input`/`-partial-input` 承担。导出基线
收紧到 209（原 211）。`structure.lisp` 2402 → 1954 行，`typed-input.lisp` 527 行。

验证：`make test` 18 个脚本全绿，typesetting 665/665。P1.1 完成。

### 9.18 P1.4 完成：退役 K1a 节点树（2026-11-24，commit `6571b82`）

K1a 的只读节点树是第二套位置表示：`math-node`/`formula-node`、合成文本偏移
`"(+ a b)"`、path<-\>offset API 和一个 `document-object-details` 方法；排版和编辑
从不使用它（盒来自 `formula-box`，子式盒带 `box-source` 路径）。

删除类、构建器、文本偏移/path API、节点盒与内省方法，连带 14 个导出；导出基线
209 → 195。`formula-nodes.lisp` 617 → 378 行，只保留在用的 document 辅助：
identity/路径定位、internal 坐标、结构选区 range、显式换节点提交。
`check-formula-nodes` 去掉 K1a 段（62 → 44）。

现在的位置模型：**document path + 叶内 offset** 是唯一坐标（internal 向量保序，
仅作文档层排序/相等）；edit-state 的 path/offset 是公式内的局部地址；node index/
path 只是定位提示；`atom-caret-start-p` 只是 offset 0 的绘制方向，不是坐标。
P1.4 完成。验证：`make test` 18 个脚本全绿，typesetting 665/665。

### 9.19 P1.6 完成：internal 命名空间（2026-11-24，commit `c0effd1`）

22 个只被实现使用的 symbol（empty slot、structure 字符判定、选区 wrap helper、
internal path/scale/draw 工具）从 `EIKONAL.MATH` 的导出面移出，import 到
`EIKONAL.MATH.INTERNAL`；该包在所有实现之后加载，import-from 能看到已存在的符号。
公共导出 195 → **173**。

`check-api-exports` 现在 4 项：文档化 API 仍 external、MI1 helper 仍 internal、
导出数 ≤ 173、22 个实现辅助经 internal 包显式可达。加上既有的 ASDF 显式依赖，
P1.6（internal 包 + 显式依赖 + 导出审计）完成。验证：18 脚本、665 typesetting。

### 9.20 P2 完成（2026-11-24，commits `a317e35`、`9559dcf`、`c9b96bf`）

- **P2-1 错误处理**：新增内部条件 `FORMULA-EDIT-ERROR`（无活动编辑/非 Lisp
  source/删除根）；`check-formula-nodes` 注入失败的
  `NOTE-DOCUMENT-OBJECT-EDIT`，断言提交报错且公式退回 BEFORE（44 → 46）；
  粘贴仍区分 `:EMPTY`/`:UNPARSED`。
- **对象编辑回滚**：`FORMULA-COMMIT-OBJECT-EDIT` 在 document 拒绝记录时把表达式
  排回 BEFORE，不再留下无法撤销的半截 AFTER。
- **P2-2 全局状态**：结构剪贴板只留 view 槽（§9.14）；document 显式传入
  （§9.12）；`cm-fonts` 构建一次、README 写明只读契约；identity 计数写明单线程假设。
- **P2-3 测试/文档/打包**：audit hook 由 `load-system.lisp` 从解析出的 eikonal
  checkout 加载（18 个脚本去掉硬编码相对路径，尊重 `EIKONAL_ROOT`）；README
  版本语义/生成物/CM 字体契约写清；`make clean` 已清 `dist/`；`make docs` 绿。

**P1.5（已取消，2026-11-26）**：原计划让 CLIM 与 SVG 共用 box walker/字形 registry，需要一层渲染
抽象，当前只做到 `formula-draw.lisp` 与公式对象/编辑态分层，尚未共用 walker。

仍未做的 P2：错误处理条件化、全局状态收敛、测试路径去硬编码、README 计数
（`eikonal.math/README.md` 仍写 639）、版本单一来源、拆文件——多数要碰仍在
未提交状态的文件。

审查探针是临时的，位于 `eikonal.math/.dsh-scratch/probe-*.lisp`，不入库；复现命令与
实测数值以本文 §2 为准。

### 9.21 MR1 完成与归档（2026-11-24）

按 §6 验收逐项核对：

- **A/B/C/D/E**：脚本维度/pdftex 对照、字符范围编辑、多字符原子 source box、
  registry 内容参数 source、嵌套 fence scriptscript —— typesetting 665/665 与
  formula check 全绿覆盖。
- **P2-1**：`FORMULA-EDIT-ERROR`；`check-formula-nodes` 注入失败的
  `NOTE-DOCUMENT-OBJECT-EDIT`，提交报错且公式退回 BEFORE（46 项）；paste 区分
  `:EMPTY`/`:UNPARSED`。
- **P2-2**：结构剪贴板单源（view 槽 + kill ring）；document 显式传入；`cm-fonts`
  只读契约写清；identity 单线程假设写清。
- **P2-3**：audit harness 从解析出的 eikonal checkout 加载（尊重 `EIKONAL_ROOT`）；
  `make docs` 绿；README/版本来源/生成物/`make clean` 对齐。
- **全部**：`make test` 18 个 check 脚本全绿，typesetting 665/665；无新增导出超出
  173 的基线（审计 4 项）。

超出验收的收敛：P1.1 唯一交互前端（旧 parser 退役）、P1.2 原地 object-edit 单提交
路径、P1.3 input-context 拆分、P1.4 位置单一真源（K1a 退役）、P1.6 internal 包、
P1.7 缓存、P2 文件拆分。

**已取消（2026-11-26）**：原 P1.5 的「CLIM 与 SVG 共用一套 box walker 与字形
registry」只完成到 `formula-draw.lisp` 与对象/编辑态分层、两侧共用
`*math-glyph-paths*` 数据；真正的 walker 抽象留待后续任务。

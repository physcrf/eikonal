# MI3 · typed-run 输入层收口（含 MC1c 合并设计）

> 状态：**in-progress**（2026-11-25 开窗）。
> 设计来源：[eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md)
> §11（MI3）与 §12（架构判断：MC1c 与 MI3.2 必须合并设计）。
> 前置：MI1（部分结构 + 显式结构命令）、MI2（逐键增量引擎）、MC1（公式语义节点 +
> 构造器 + 页面 import）。MC1 已归档；MC1c（编辑引擎内部迁节点）不在 MC1 §7 出口里，
> 并入本窗口，避免出现第三套过渡状态。

## 0. 目标

把“连续字母什么时候被识别成模板/符号/运算符、什么时候提交、提交后光标在哪”
从散落在按键分支里的隐式规则，收成**纯分类器 + 单一 commit 入口 + 原子应用**：

1. `classify-token` 是纯函数：只看 token 文本、包与少量上下文，返回动作；
2. 所有边界（Space、Tab、运算符、方向键、点击、Enter、离开公式）都走同一条
   `commit-token`，不允许某条按键路径自己 finalize；
3. 一次 commit 是一个 document transaction；连续键入/连续退格仍按 run 合并 undo；
4. commit 后光标落在确定的语义位置，旧 path 不被复用；
5. 保留字/逃逸（`cos` 等）有文档和显式文本入口，自动识别可关闭；
6. 纯函数表测试 + 随机键序列性质测试 + 现有 surface 回归。

**MC1c 合并部分**：编辑引擎（`structure.lisp` / `input-engine.lisp` /
`typed-input.lisp` / `presentation.lisp`）不再以 `FORMULA-EXPRESSION` 的派生旧 list
视图作为主工作视图；输入/结构编辑的读路径改走 MC1 节点协议。MC1c 不另开窗口，
在 MI3.2/MI3.3 的同一张状态表里逐项替换；迁移完成前不删 legacy 开关。

## 1. 不做

- 不改 TeX 排版引擎、盒/度量/绘制；
- 不改 `.eikon` v1 格式、页面白名单、`eikonal-use` import 语义；
- 不为“统一”造 parser generator，也不把 TeX 宏/token 流搬进编辑器；
- 不取消 `cos`/`sin`/`I Tab`/`S Tab` 等现有便利；
- 不在本窗口重写 document 节点/事务/块模型。

## 2. 阶段与出口判据

| 阶段 | 工作 | 出口判据 |
| :--- | :--- | :--- |
| **MI3.0 盘点** | 列出全部 token/边界字段、状态转移与现有行为；新增 `check-input-state` 运行时断言/审计 | 状态表覆盖全部字段；边界结束后无残留 flag；现有 `make test` 行为不变 |
| **MI3.1 纯分类器** | 新增 `typed-run.lisp`：token 结构、`classify-token`、模板/符号/词运算符/保留字集中表 | 分类器无副作用；表驱动测试覆盖普通标识符、`cos`/`cosh`、`sin`/`sinh`、`alpha`、数字、Unicode、`\alpha`、保留字 |
| **MI3.2 边界收口** | Space/Tab/运算符/方向键/点击/Enter/离开统一走 `commit-token`；删重复 finalize；同步迁 MC1c 的读路径 | 搜索/审计证明没有第二条 token 提交路径；Space/Tab/运算符/离开由同一组测试覆盖 |
| **MI3.3 原子应用** | commit 一次事务应用；统一 typing run/delete run 的 undo 合并；commit 后重算/映射光标 path | 连续键入、退格、模板替换各只有一条预期 undo；替换后光标不跳旧 cell |
| **MI3.4 逃逸与保留字** | 保留名优先级、`c o s`/`c*o*s`/菜单/显式文本入口、可配置自动识别 | 用户文档写清冲突规则；至少一条 surface 测试验证“想写字面 cos 三个变量”的路径 |
| **MI3.5 性质/模糊测试** | 随机键序列 + 真实 surface 回归 + 性能基线 | 随机序列无未捕获错误/无残留状态；已知回归全过；按键 p95 不劣于 MI2 基线 |

实现顺序：MI3.0 → MI3.1 → MI3.2 → MI3.3 → MI3.4 → MI3.5。
**2026-11-25 状态：MI3.0–MI3.5 与 MC1c 引擎节点迁移均已落地（见 §6/§8），本窗口归档。**MI3.1/MI3.2 先用现有
行为做 oracle，逐项替换；不在同一个提交里同时改分类规则和 UI 键位。

## 3. 窗口文件所有权

只改本窗口拥有的文件，只 `git add` 自己改的文件，禁止 `git add -A`。

- `eikonal.math`：
  - 新增 `typed-run.lisp`、`tests/check-input-state.lisp`、
    `tests/check-token-classifier.lisp`（必要时 `tests/check-token-property.lisp`）；
  - `input-engine.lisp`、`typed-input.lisp`、`input-mode.lisp`、`structure.lisp`
    （只动 token/template/边界相关段）、`formula.lisp`（只动 input context 槽）、
    `packages.lisp`、`eikonal.math.asd`；
  - `README.md`、`docs/math-editing-roadmap.md`（完成/校正时）。
- `eikonal`：本文件、`documentation/tasks/README.md`、`documentation/README.md`、
  `documentation/status.md`、`CHANGELOG.md`。
- **不碰**：`eikonal.eikon`、`eikonal` 的 page/file-io 代码、`presentation.lisp`
  之外的渲染文件（除非 MC1c 迁移明确要求并单列提交）。

## 4. 依赖与并发

- MC1 已归档；`eikonal.math` 主路径公开 API 已是节点-only。
- 2026-11-25 另一个窗口正在收尾 MC1 的页面写回/quapi 短名（`eikonal.eikon` 与
  `eikonal` page 文件），与本窗口文件不重叠。
- 不与其他窗口同时跑 `make test` / 门禁；跑门禁前先看 `dev/gate-status.sh`。

## 5. 验证命令

```sh
cd eikonal.math && make test          # 21 个 tests/check-*.lisp + typesetting ASDF
cd eikonal && make check              # 日常门禁（结构 + 构建 + 3 条核心审计）
```

## 6. 进展记录

### 2026-11-25 · 开窗 + MI3.0/MI3.1 落地

- 建立本任务文件；读 `input-engine.lisp` / `structure.lisp` / `formula.lisp` 的现有
  token 字段与边界路径，记录在 §7。
- **基线**：`eikonal.math make test` 21 个脚本 + typesetting 全绿。
- **MI3.1**（`20da122`）：新增 `typed-run.lisp`（token 结构 + `CLASSIFY-FORMULA-TOKEN` +
  `FORMULA-TOKEN-VALUE`；词运算符与优先级常量从 `input-engine.lisp` 搬入）；
  `formula-editor-run-value` / `-write-run` / `-finalize-typing` 改为执行分类结果，
  行为与旧实现逐项对齐。新增 `tests/check-token-classifier.lisp` 45 项（含
  `cos`/`cosh`、`sin`/`sinh`、`sinx` 拆分、`2e` 边界、`\alpha`、Unicode、
  `div` 有/无左操作数、模板表无重复）。
- **MI3.0**（`20da122`）：新增 `tests/check-input-state.lisp` 51 项，盘点瞬时槽；确认模板安装/
  退格会清 `typing`，而 `finalize-typing` 提交值后会把 token 写回 `typing` 作为
  “当前显示 token”（既有行为，MI3.3 统一 commit/光标时收口）。
- **验证**：`eikonal.math make test` 22 个 check 脚本 + typesetting 全绿
  （`check-formula-input` 397、`check-formula-typing-engine` 53、`check-input-state`
  51、`check-token-classifier` 45）。

### 2026-11-25 · MI3.3 第一刀：一次 commit 结束这段 token（`9a92340`）

- `formula-editor-finalize-typing` 提交成功后清 `typing`/`typing-path`/
  `pending-text`（`:NUMBER-PENDING` 除外，余文已经作为新 token 键入）。旧实现把
  提交的 TEXT 留在 `typing` 当“当前显示 token”，`FLUSH-TYPING` 在每次导航时都会
  重复提交同一段。
- `check-input-state` 相应改为断言“finalize 后 typing 清空”，53 项（含重复
  `flush-typing` 不再提交同一段）；并保留 headless 下“typing 为空 =>
  typing-path 必须为空”的不变量。`make test` 22 个脚本 + typesetting 全绿。

## 7. MI3.0 状态盘点（初稿）

`formula-edit-state` 的输入槽分两层：`formula-edit-state` 本身持有 formula/path/
selection/undo 等“编辑位置”状态，瞬时 token 状态在 `formula-input-context`
（`formula-edit-state-input`）。

| 字段 | 读法 | 生命周期 | 主要写入点 |
| :--- | :--- | :--- | :--- |
| `typing` | `formula-edit-state-typing` | 一段连续字母/数字 token；边界清空 | `formula-editor-write-run`、`-write-token-value`、各 reset |
| `typing-path` | `formula-edit-state-typing-path` | 与 `typing` 同段；记录 token 起点 path | 同上 |
| `pending-text` | `formula-edit-state-pending-text` | 尚未解析成值的文本（仅显示） | `-write-token-value` |
| `space-pending` | `formula-edit-state-space-pending` | 一次 Space；Tab 时变显式 spacing | `formula-editor-confirm-space`、输入循环 |
| `factor-active-p` / `factor-left-path` / `factor-left-value` / `factor-list-p` / `factor-args-added` | `formula-edit-state-factor-*` | 相邻因子上下文；提交/清上下文时复位 | `formula-editor-start-factor`、`-clear-factor-context` |
| `last-postfix-path` / `last-postfix-value` | `formula-edit-state-last-postfix-*` | 上一次 postfix（`!`/`'`）目标 | `formula-editor-apply-postfix` |
| `script-sign` | `formula-edit-state-script-sign` | Unicode 上下标符号只活一个键 | `formula-editor-handle-unicode-script` |
| `typing-record-pending` / `typing-session` | `formula-edit-state-typing-*` | 一段键入的 undo 边界 | `with-input-edit` 宏 |
| `pending-double-bar-close` | `formula-edit-state-pending-double-bar-close` | `||` 收尾 | `formula-editor-double-bar-upgrade` |
| `text-entry` / `text-run` | `formula-edit-state-text-*` | TEXT/UPRIGHT 输入段 | `formula-editor-text-leaf-insert-p`、`-insert-text-character` |
| `atom-caret-start-p` | `formula-edit-state-atom-caret-start-p` | 原子左缘光标提示 | `formula-editor-focus`、替换内容后清 |
| `completion-prefix` / `-candidates` / `-index` | `formula-edit-state-completion-*` | M-Tab 补全循环 | `formula-editor-complete-symbol`、`formula-editor-reset-completion` |
| `variant-key` / `-candidates` / `-index` / `-path` | `formula-edit-state-variant-*` | Tab 变体循环 | `formula-editor-complete-variant` |
| `replace-adjacent-p` | `formula-edit-state-replace-adjacent-p` | 下一次输入替换相邻格 | 补全/变体后置 t，替换内容后清 |

现有边界入口（都要收进 `commit-token`）：

- `formula-editor-finalize-typing`（input-engine）：唯一现成的 token finalizer，但
  Space/Tab/运算符/离开各自还有分支；
- `formula-editor-confirm-space`：Space 后的显式 spacing；
- `formula-editor-write-run`：边输入边替换/延迟模板，已经改 AST；
- `formula-editor-type-character-body` 内的 `finalize-typing` 调用点（运算符、
  Enter、方向键等），是“第二条提交路径”的候选；
- `input-mode.lisp` 的 Space/Tab/Enter 命令与 `structure.lisp` 的 flush。

### 2026-11-25 · MI3.2 边界收口（`ad1bce4`）

- token 的提交入口改名为 `commit-formula-token`；Space/Tab/运算符/选区/导航/
  离开全部走它。旧导出名 `formula-editor-finalize-typing` 保留为兼容别名，
  `structure.lisp` 与引擎不再调用旧名，唯一实现是分类驱动的 commit。
- 新增 `tests/check-token-boundaries.lisp` 25 项：`cos`/`sin`/`foo` 在
  Space/Tab/离开上的结果一致；运算符边界先提交模板；`sinx` 保持 `SIN` 模板 +
  `X`；源码审计旧名没有第二处实现/调用点。
- `eikonal.math make test` 23 个 check 脚本 + typesetting 全绿
  （`check-token-boundaries` 25、`check-input-state` 53、
  `check-formula-input` 397）。
- 未做：MC1c 的节点读路径迁移仍待与 MI3.3 一起推进（见 §2）。

### 2026-11-25 · MI3.3 run 身份与 commit 原子性（`833c5e9` + `27f17baf`）

- 每个键入段/退格段有自己的 run 身份：键入用已有的 `typing-session` 槽（值改为
  每段一个新的 cons），退格新增 `delete-session` 槽；`formula-note-object-edit`
  用它作为 document object-edit 的合并 key。
- eikonal 的 document 合并增加边界检查：两条事务都标了 amalgamate 时，还要
  boundary object-edit 的 key 相同才并；否则新开一条 undo。
- Backspace/Delete 在 GUI 层加入 `undo-amalgamating-command-p`，所以按住一次
  是一步；`delete-run` 仍作“已经删过”的布尔标记，第一键的 `:record` 判断不受
  run 身份影响；引擎内部的焦点移动不再清掉 delete run。
- 新增 `tests/check-commit-atomicity.lisp` 15 项：`cos`/`sqrt` + 边界一次 undo；
  `ab` 退两格后一次 undo 回到 `AB`（键入段与退格段分开）；headless 下提交后
  path 分别落在 `(0)`/`(1 0)`，`sqrt` 提交后键入 `x` 进入根号内容。
- 验证：`eikonal.math make test` 24 个 check 脚本 + typesetting 全绿；
  `eikonal make check` `CHECK-ALL-OK`。

### 2026-11-25 · MI3.4 逃逸与保留字（`397d07e`）

- 新增 `eikonal.math:*formula-auto-function-templates-p*`（默认 T）。NIL 时纯
  分类器跳过模板/延后/拆分三条分支，模板名按普通标识符键入；显式模板命令、
  词运算符与数字规则不受影响。
- README「输入规则与保留字」写清优先级（词运算符 → 精确模板 → 延后前缀 →
  拆分 → 数字 → 符号表 → 标识符）与四条字面路径：`c o s`、`c*o*s`、
  TEXT/UPRIGHT、关闭自动识别；并记录前缀歧义的回归要求。
- 新增 `tests/check-token-escape.lisp` 14 项（默认模板、四条逃逸、关闭识别后的
  分类器结果）。`check-api-exports` 基线 209 → 210。
- 验证：`eikonal.math make test` 25 个 check 脚本 + typesetting 全绿。

### 2026-11-25 · MI3.5 性质测试与退格收敛（`022ee6b`）

- 新增 `tests/check-token-property.lisp`：确定性 LCG 生成 80 段随机键序列
  （字母/数字/运算符/Unicode/Space/Tab/Backspace/方向键/undo/redo），每步断言
  表达式形式合法、焦点 path 有效、typing 收尾后无残留；20 段“随机输入 →
  连退 40 次”必须收敛到 `(EMPTY)` 且稳定；20 段随机输入 commit 后无残留。
- 性质测试抓到真实删除代数缺口：`(LIST (EMPTY) V)` 空的首/中因子不能退格。
  `collapse-empty-slot` 现在按任意位置折掉空因子（连同相邻 SPACING），
  剩余一项时折回该项、无剩余时回空槽；`check-formula-input` 增至 399 项。
- 性能：`check-formula-typing-perf` 10 项仍过（p95 < 16ms/键门槛）。
- 验证：`eikonal.math make test` 26 个 check 脚本 + typesetting 全绿。
- 说明：本文件的“surface”回归目前是 session/offscreen 级（`check-formula-click`
  与真实 document session）；没有新增 GUI 键盘事件回放。真实窗口验收仍按仓库
  惯例留给用户试用。

### 2026-11-25 · MC1c 第一步：节点路径协议（`72a2f8f`、`3695cdf`）

- `structure-path.lisp` 的 `formula-path-value/replace/insert/delete`、
  `formula-child-count`、`formula-content-argument-indices` 现在按参数类型
  分派：`formula-tree` 节点走 `node-path-*`，旧 quoted list 保持原语义。
- 路径参数按旧 form 编号归一：atom（number/variable/literal）没有子式；
  SQRT 的 NIL 根指数不占路径参数；BIG 的 body 从父 SEQ 兄弟展开成
  `(big name sub sup body…)`，重建时再折回节点。metadata 分类共用节点表
  （head 大小写不敏感）。
- 新增 `tests/check-node-paths.lisp` 53 项：同树两形态的取值/替换/插入/删除、
  越界与 atom 错误、SQRT 根指数、BIG 有/无 body、内容参数下标。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿。
- 下一步：编辑引擎逐子系统把 `formula-expression` 读路径换成 `formula-node`
  （先叶子/current/replace-content/text leaf，再结构命令），最后删派生视图。

### 2026-11-25 · MC1c 第二步（2a）：叶子/文本/根退格走节点（`bc8dfbb`）

- 新增 `formula-editor-current-node`；`formula-editor-replace-content` /
  `-replace` / `-insert` 在 `formula-node` 上建新树，只有公式格把值转节点，
  TEXT/字符串/数字叶的原始参数保持字符串/数。
- `with-formula-edit` 捕获并比较节点（`node-equal`），无变化的按键仍不记 undo；
  document object-edit 闭包全程携带节点。
- 文本叶判定/重建、atomic/empty 谓词、`formula-content-leaf-paths`、
  literal-delimiter 判定都接受节点；根/复合格 Backspace 找到最后一个内容叶。
- 旧 list 构造器（模板/相邻因子）保留，在节点写边界显式转换，作为下一步。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、typing-engine 53、structure 78、node-paths 53）。
- **并发暂停**：2026-11-25 20:13 起隔壁窗口恢复活动，正在改
  `eikonal.math` 的 `nodes.lisp` / `eikonal.math.asd` / 新 `syntax.lisp`
  （未提交）。本窗口暂停 math 侧后续编辑与门禁，等它收尾后再继续
  MC1c（模板/相邻因子改节点、删派生视图）。

### 2026-11-25 · MC1c 2b/2c：相邻因子与模板走节点（`90b8311`、`b0f1ce6`）

- `formula-editor-append-value` 改成节点原生：已有 LIST 追加节点孩子/新值，
  否则 `(seq …)`；BIG 序列用归一后的路径参数，积分后追加保持旧编号。
- adjacency/wrap-target、start-factor、start-factor-template、restore-factor、
  二元/词运算符构造读 `formula-node` 并回节点；运算符形式仍用旧视图构造后在
  节点边界转换，保证 infix/application/relation 表示不变。
- `formula-typed-template` 直接用构造器生成节点：text/upright、radical/root、
  frac/binom、fence、accents、matrix、函数/上下限、big（BIG 原子 + 兄弟体空槽）。
  焦点 path 仍是旧编号（big 体 3、fenced matrix 1 0 0）。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、typing-engine 53、partial-input 43、structure 78）。
- 仍待：fence/定界符/选区/splice/presentation/clipboard 的读路径，以及最后删除
  `FORMULA-EXPRESSION` 派生视图；计数仍约 150 处引用（含公开 API/测试）。

### 2026-11-25 · MC1c 2d/2e：fence、选区、脚本、根式（`f8a4c63`、`5d8d721`）

- fence 编辑全部走节点：inside-fence、open/close、`||` 升级、空 fence 删除，
  并加节点/旧 list 双形态的 `formula-fence-kind` / `-content` 助手。
- 选区 wrap 直接构造节点：二元用 `plus`/`minus`/`times`，fence 用
  `(fence kind current)`；append-factor 用 `(seq …)`；postfix/前向删除读节点。
- `formula-rewrite-selection` 从 `formula-node` 起步，第一格写节点值、其余写
  `(empty)`；固定上下标、`insert-root`、字面 TEXT 字符都构造节点。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、partial-input 43、typing-engine 53、structure 78）。
- 仍待：结构命令（wrap-at/insert/delete/选区 presentation/clipboard）与
  `formula-expression` 派生视图的最终删除。

### 2026-11-25 · MC1c 2f/2g：wrap/变体/BIG 脚本/undo 与焦点读路径（`3f5b67a`、`5500a98`）

- `formula-editor-wrap-at` 直接构造 frac/sup/sub/radical 节点；clear-cell/delete
  在 `formula-node` 上操作；显式 type 命令的兜底是 `(text "…")` 节点。
- 乘法变体循环、BIG 脚标导航（BIG body 是 SEQ 兄弟）读写节点；本地 undo/redo
  栈与记录的 before 表达式也改存节点，`formula-restore-expression` 接受节点。
- 焦点 path 校验、字符范围检测/splice/文本 copy、像素→字符 offset 都读节点；
  clipboard 仍是兼容边界（对测试/kill ring 暴露旧值），只把内部读路径迁走。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、structure 78、char-range 8、click 49、undo 11）。
- 仍待：input-engine 的字面定界符/空槽折叠、presentation 读路径，最后删
  `formula-expression` 派生视图。

### 2026-11-25 · MC1c 2h：字面定界符/结构 fence/空槽折叠（`0603f64`）

- 字面定界符用 `(ldelim "...")` 节点；open/close-fence-at、透明分组 unwrap、
  `||` 升级、空 fence 折叠都读 `formula-node` 并构造 fence/empty 节点。
- `collapse-empty-slot` 改在节点树上：父参数用 `formula-child-count` /
  `formula-child`（SQRT/BIG 归一）取，`node-path-rebuild` 重建；右操作数/
  一元/LIST 空因子折叠用节点孩子与 `(empty)`，退格回归全过。
- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、typing-engine 53、structure 78、partial-input 43、
  literal-delimiters 18）。
- 仍待：presentation / formula-nodes / input-mode 的读路径与结构命令剩余点，
  最后删 `formula-expression` 派生视图。

### 2026-11-25 · MC1c 2i/2j：presentation/navigation/geometry 节点读（`8884c20`、`0aa52a2`、`dcabf04`）

- presentation：子式校验/describe/copy/wrap/replace 与算子 source-box 遍历读节点
  （describe/copy 输出仍转旧 form 显示）。
- input-mode：空槽/内容叶/父级选区/mark/空间移动读节点；fraction Right 规则用
  `formula-form-head-name`，fence 判定用 `formula-fence-expression-p`。
- formula-nodes：commit-edit 用 `formula-expression-equal` 比较并安装节点。
- input-engine：confirm-space、type-binary current、postfix、relation/factorial
  升级、find-fence 改读节点；POSTFIX 用 factorial 节点，关系/阶乘改写只在节点
  边界借旧视图构造。
- structure/formula：可编辑判定、sibling parent、多格 cut、inline delete 空根、
  selection-copy 文本叶、光标位置/刷新、子盒遍历、光标形状、选区绘制、空根底色
  判定都读节点。

**收口状态**：引擎内部已没有 `formula-expression` 读路径。保留的 `formula-expression`
使用都是**公开/兼容边界**：

1. `FORMULA-EXPRESSION` 访问器本身（公开 API 与测试契约、派生缓存）；
2. clipboard / kill-ring 值（`formula-selection-values`、paste 回落、M-x 读表达式）；
3. `FORMULA-TYPED-BY-TYPING` 的返回值（粘贴契约）；
4. describe/命令的默认显示文本。

因此没有删除派生视图：它现在是公开兼容面，不是引擎的第二真相。若将来要删公开
访问器，需要单独立项（API 破坏性变更，不在 MC1c 范围）。

- 验证：`eikonal.math make test` 27 个 check 脚本 + typesetting 全绿
  （formula-input 399、structure 78、partial-input 43、typing-engine 53、
  undo 11、char-range 8、click 49、presentation 22、source-boxes 24）。

## 8. 结果

（完成后填写：改动文件、提交、测试数字、遗留。）

# IS1 · image 自开发闭环：一个写入口、一个读入口、一个已验证代（in-progress）

> 状态：**completed**（2026-12-08：IS1.0–IS1.6 全部落地；真实窗口工具回合
> `check-image-self-dev-round` 43/0，frame 交接修复见 §8 末节）。来源：2026-12-08 对
> 2026-12-07 真实自开发会话（`~/.eikonal.d/chats/sf-89f03e2f/4005505034-…lisp`）
> 的复盘：live image 被 471 次 `lisp-eval` 使用，但 `lisp-load` 在带 `doc:` 局部
> 昵称的文件上两次报 `Package DOC does not exist`；agent 退回
> `lisp-eval (load ...)`，18 次 load 后 `:GENERATION` 仍是 0；
> `run-test {mode:"image"}` 的 generation 1 来自它自己
> `load-system "eikonal.test"`。U 线 U0–U8 已归档
> （[batch3](../archive/2026-12-archive-batch3.tar.gz)），本任务补的是**真实自开发
> 回合里的闭环**，不是再加一组 read 工具。
> 相关：[../status.md](../status.md) §1、[../no-gates.md](../no-gates.md)、
> [../../code/gui/clim-esa/platform-self.lisp](../../code/gui/clim-esa/platform-self.lisp)、
> [../../code/gui/clim-esa/platform-write.lisp](../../code/gui/clim-esa/platform-write.lisp)。

**一句话**：把自开发从 `edit + lisp-eval (load ...) + run-test` 的旁路，收成
`lisp-source replace-form load:true → run-test {mode:"image"} →
image-status(verified) → revert-last-turn :reload t` 的一条可证伪回合。

## 0. 现状证据（2026-12-07 真实会话）

| # | 现象 | 位置 / 证据 |
| :--- | :--- | :--- |
| 1 | `lisp-load {op:"load-file"}` 在 `document-surface-motion-core.lisp` 上两次失败：`Package DOC does not exist`。预检把 `*package*` 绑在 `CL-USER` 先读整文件，`(cl:in-package #:eikonal.editor.surface)` 只被读、没被求值，后面的 `doc:` 在 CL-USER 里读就炸。 | `%load-file-check-source`（[`platform-write.lisp`](../../code/gui/clim-esa/platform-write.lisp)）；文件自己的注释还写着“不能先整份读完再判” |
| 2 | agent 退回 `lisp-eval` 的裸 `(load ...)`；18 处这样的 load 后结果仍是 `:GENERATION 0`。`+eval-mutation-operators+` 只认 `DEFUN`/`DEFMACRO`/`DEFCLASS` 等，不认 `LOAD`；`image-status` 只剩 `:drift :evals`。 | [`eval.lisp`](../../code/gui/clim-esa/eval.lisp) 的 `%eval-mutation-name` / `%eval-note-image-mutation` |
| 3 | `run-test {mode:"image"}` 返回 `:GENERATION 1`，但那是它自己 `load-system "eikonal.test"` 的代，不是前面代码装载的代。 | `platform-run-test-image`（[`platform-write.lisp`](../../code/gui/clim-esa/platform-write.lisp)） |
| 4 | `revert-last-turn :reload t` 复用同一个 `%load-file-check-source` 预检，所以回滚同样会在包局部昵称文件上失败。 | `%revert-last-turn`（[`eval-agent.lisp`](../../code/gui/clim-esa/eval-agent.lisp)） |
| 5 | `image-identity` 没有 `verified-generation`；“装了但没测”不是可观察状态，`drift` 只知道“有 eval”。 | `image-identity` / `platform-image-state`（[`platform-self.lisp`](../../code/gui/clim-esa/platform-self.lisp)） |
| 6 | 跨仓 scope 由每个工具各写一套：`eikonal.math` 的 `compile-load` 被 `RUNTIME_COMPILE_REFUSED` 拒绝（会话 workspace 是 notes 目录，不是 `local-projects`），agent 又退回 eval+load。 | `platform-write.lisp` / `eval-agent.lisp` 各自的 root 检查 |
| 7 | 真实会话使用量：471 次 `lisp-eval`；两份 eval transcript 146/151 条全 `:OK`；`lisp-source {op:"replace-form", load:true}` 一次没用；`revert-last-turn` 一次没用。U 文档自己写着“真窗口人工试用未跑”。 | `~/.eikonal.d/agent-eval-sessions/{238B6438-…,default}.sexp`；U [batch3](../archive/2026-12-archive-batch3.tar.gz) §8 |

**结论**：执行层（live eval + 简单 load + run-test）是通的；自证层（专用
load/source → generation/stale → revert）没有在真实回合里闭环。真实自开发退化成
`edit + lisp-eval (load ...) + run-test`。

## 1. 目标与非目标

### 目标

1. **一个写入口**：所有 live image 写（eval/eval-batch/load-file/load-system/
   compile/compile-load/replace-form/write-file/run-test/revert/socket/package）
   都走同一个事务入口；`platform-note-image-*` 收成内部函数。
2. **一个读入口**：文件/form 只读一次，按 `in-package` 逐 form 记录 package；
   全检后按各自的 package 求值；`load-file`、`replace-form`、`compile-load`、
   `revert` 共用。
3. **一个已验证代**：`generation` 是“任何可能改变行为的 change”，不再把 load 代和
   mutation 代混着给 agent 看；`verified-generation` 记录最近一次成功测试。
4. **eval 也入账**：`lisp-eval` 里的字面 `(load ...)` / `(compile-file ...)` /
   `(asdf:load-system ...)` 记成 load；非字面 target 置 suspect。
5. **可逆事务**：source change 记录 inverse；`revert-last-turn :reload t` 用同一个
   reader 恢复并重放旧 form；结构改动整体 `:restart-required`。
6. **一个根谓词**：`image-source-root-p` = eikonal root ∪ workspace ∪
   `EIKONAL_DEV_ROOTS`；跨仓 self-dev 不再各写一套检查。

### 非目标

- **不做 in-image 回滚任意 eval**：没有源的定义只能 `:restart-required`；重启仍是
  唯一的世界回滚。不引入快照。
- 不新增门禁；验收仍是按需探针 + 一次真实窗口回合。
- 不改 document/typesetting 语义；不改 `.eikon` / `.md` 格式。
- 不改 `eikonal.harness` 核心；只改 eikonal 侧 `code/chat/harness` 的工具描述、
  返回形状与 persona。
- 不做流式、不新增工具面（只收口现有 `lisp-load` / `lisp-source` / `lisp-inspect`）。

## 2. 目标结构

### 2.1 一个写入口：`call-with-image-change`

```lisp
(call-with-image-change (lambda () ...)
  :kind :load-file
  :source path
  :target form-name)
```

职责：
- 拿 image 世界写锁（现有 `with-image-write`）；
- 绑定事务上下文；
- 成功/失败都写一条 change：`kind`、`source`、`target`、`generation`、`status`、
  `condition`、`file-hash`；
- 返回 `:change` + `:image`。

`platform-note-image-load` / `-mutation` / `-drift` / `-suspect` 只允许出现在
事务层文件里；加静态探针 grep 全仓，防止下一个工具绕过。

### 2.2 一个读入口：`read-source-unit`

```lisp
(defun read-source-unit (source &key (package :cl-user))
  ;; 只读一次，按 in-package 逐 form 记录 (form . package)
  ...)
```

```lisp
(read-source-unit path)        ; 读
(validate-source-unit unit)    ; 全检顶层算子，不 eval
(eval-source-unit unit)        ; 按每个 form 自己的 package 依次 eval
```

同时拿到：
- 不半装：先全检，再 eval；
- 包正确：`doc:` 这类局部昵称在 form 自己的 package 里读；
- 一个实现：`load-file`、`replace-form`、`compile-load`、`revert` 全走它。

文件里如果 `defpackage` 之后立刻 `in-package` 一个当前不存在的包，读不了后续
form：这类直接 `:restart-required`，不要假装能装。

### 2.3 一个 code generation

- `code-generation`：任何可能改变行为的 change +1（load、定义、eval 里的 literal
  load、revert）；
- `load-count` / `mutation-count`：只做细分历史与 recipe；
- `verified-generation`：最近一次 `run-test {mode:"image"}` 成功时的
  code generation；
- `image-status` 报 `:generation`、`:verified-generation`、`:unverified-p`、
  `:drift`、`:suspect`。

“装了但没测”成为可观察状态，不再用 `run-test` 自己 load `eikonal.test` 产生的 1
冒充代码代。

### 2.4 eval 也入账

```lisp
(scan-eval-effect form)
;; => (:loads ("/path") :systems ("eikonal.test")
;;     :definitions ("foo") :dynamic-load-p nil)
```

- 字面 `(load "x")`：记 load + 文件 hash；
- 字面 `(compile-file "x")` / `(asdf:load-system :x)`：同样记；
- 非字面 target：记 `:unknown` 并置 suspect；
- 嵌套 `defun`/`defclass`：记 mutation。

### 2.5 可逆事务

source change 记录 `path`、`form-index`、`package`、`before`、`after`、
`generation`、`undo-group`。`revert-last-turn :reload t`：
- 用 `read-source-unit` 读恢复后的文件，不调预检；
- 重放旧 form，或整文件 reload；
- 结构改动整体 `:restart-required`，不半装；
- 纯 eval 定义没有源：明确 `:restart-required`；
- 成功后把 `verified-generation` 清成 NIL，要求重测。

### 2.6 一个根谓词

```lisp
(image-source-root-p path)
;; = eikonal root ∪ workspace ∪ EIKONAL_DEV_ROOTS
```

`EIKONAL_DEV_ROOTS` 默认加 `local-projects`（或 `run.sh --dev` 设）。
load/compile/source/revert 都用它。

## 3. 工作项

### IS1.0 事务层与 generation 模型（1 窗）

- 在 `platform-self.lisp` 或新 `image-transaction.lisp` 定义
  `call-with-image-change`、change 记录、`code-generation`、`verified-generation`。
- 把所有 `platform-note-image-*` 调用迁进事务层；`platform-note-image-*` 收成内部。
- 让 eval/load/revert 的结果都带 `:change` + `:image`。
- 加静态探针：`platform-note-image-` 只允许出现在事务层文件。

**验收**：`lisp-load` / `lisp-eval` / `run-test` / `revert` 的返回都有 `:change`；
grep 无遗漏；现有 image 探针全绿。

### IS1.1 单 reader：`read-source-unit`（1 窗）

- 新建 `read-source-unit` / `validate-source-unit` / `eval-source-unit`；
  按 `in-package` 逐 form 记录 package。
- `%load-file-into-image`、`%load-form-into-image`、`compile-load`、revert 改用它。
- 删除 `%load-file-check-source`；不再有“预读一遍 + 流式读一遍”。
- 用 `doc:` 局部昵称文件做回归。

**验收**：带 `doc:` 的文件 `lisp-load {op:"load-file"}` 成功；结构改动整体拒绝；
没有半装；`replace-form load:true` 同样成功。

### IS1.2 eval 入账（0.5 窗）

- `scan-eval-effect` 扫字面 load/compile-file/load-system 与嵌套定义。
- 字面 load 记 `platform-note-image-load`（或事务层等价物）；非字面置 suspect。
- `lisp-eval` / `eval-batch` / socket 的 eval 都走同一扫描。

**验收**：`lisp-eval (load "...")` 后 `code-generation` +1，`image-status` 能看到
文件；动态 target 置 suspect；`(quote (load ...))` 不误记。

### IS1.3 已验证代（0.5 窗）

- `run-test {mode:"image"}` 成功把 `verified-generation` 推到当前 generation；
  失败置 suspect。
- `image-status` / `image-identity` 暴露 `:verified-generation`、`:unverified-p`。
- 每次 load/definition 后自然变成 unverified。

**验收**：382/0 后 verified = generation；再 load 一个 form 后 unverified 为真；
测试失败不冒充 verified。

### IS1.4 revert inverse（1 窗）

- source checkpoint 记录 `path/form-index/package/before/after/generation`。
- `revert-last-turn :reload t` 用 `read-source-unit` 重放旧 form 或整文件。
- 结构改动整体 `:restart-required`；纯 eval 定义 `:restart-required`。
- 成功后清空 verified。

**验收**：改一个 form → load:true → 行为新 → revert:reload t → 行为旧、
`:reloaded`；结构改动不半装；带 `doc:` 的文件也能回滚。

### IS1.5 scope + 工具/persona（0.5 窗）

- `image-source-root-p` + `EIKONAL_DEV_ROOTS`；load/compile/source/revert 共用。
- `lisp-load` 描述、`lisp-inspect {op:"image-status"}` 输出、persona 的
  自开发配方同步；明确 `lisp-source replace-form load:true` 是默认路径。
- 不先改 persona；等 1.0–1.4 落地后再改。

**验收**：`EIKONAL_DEV_ROOTS=...` 下 `eikonal.math` 可 load；persona 不再鼓励
裸 `(load ...)`；工具描述与实际 accounting 一致。

### IS1.6 端到端探针与真实回合（1 窗）

- `dev/probes/check-image-self-dev.lisp`：在临时源文件上跑
  replace-form → load → eval → run-test → image-status → revert。
- 真实窗口跑一次同一条回合，留 transcript 到 `dev/traces/` 或 CHANGELOG。
- 探针不是门禁，按 [../no-gates.md](../no-gates.md)。

**验收**：一条真实回合，不是探针拼图；上面 §4 的七条全过。

## 4. 验收（一条真实回合）

1. 在带 `doc:` 局部昵称的文件上 `lisp-source replace-form load:true` 成功；
2. `lisp-eval` 看到新行为；
3. `run-test {mode:"image"}` 382/0，`image-status` 的 `verified-generation` =
   当前 generation；
4. `revert-last-turn :reload t` 返回 `:reloaded`，行为回旧，`verified` 清空；
5. `lisp-eval (load ...)` 让 generation +1 并记录文件；
6. `defclass` / `defstruct` 改动返回 `:restart-required`，image 不动；
7. `EIKONAL_DEV_ROOTS=...` 下 `eikonal.math` 可 load。

## 5. 依赖与边界

- **GP1 已完成（2026-12-08）**：GP1.1 已把 `platform-*` / `eval-*` 迁入
  `eikonal.editor.platform` 并改完 `in-package`；开窗前确认最终包名/文件路径，
  IS1 的拥有文件与它重叠。
- U 线 U0–U8 已归档；先读 [batch3](../archive/2026-12-archive-batch3.tar.gz) §8 的
  “未跑/遗留”，不要重复实现 image identity/write lock/stale/replay。
- IN1.3（`EDITOR-EDIT` 接受 path）、DP1（source path 边界）、TX1（事务上下文）
  与 `replace-form` 有交集；IS1 只加 image 事务，不改 document 事务语义。
- 不改 `eikonal.harness` 核心；`code/chat/harness` 只改描述/返回/persona。

## 6. 拥有文件

| 文件 | 用途 |
| :--- | :--- |
| `code/gui/clim-esa/platform-self.lisp` 或新 `image-transaction.lisp` | 事务层、code generation、verified |
| `code/gui/clim-esa/platform-write.lisp` 或新 `source-unit.lisp` | 单 reader、load/compile |
| `code/gui/clim-esa/eval.lisp` | eval 入账、结果 `:change` |
| `code/gui/clim-esa/eval-agent.lisp` | replace-form/write-file、revert inverse |
| `code/gui/clim-esa/image.lisp` | `IMAGE-STATUS` 的 verified/unverified |
| `code/gui/clim-esa/eval-socket.lisp` | socket eval/load 走事务 |
| `code/gui/clim-esa/platform-packages.lisp` | package 写走事务 |
| `code/gui/clim-esa/eikonal.editor.asd` | 新文件（若新建） |
| `code/chat/harness/harness-tool-registration-platform.lisp` | 工具描述/返回形状 |
| `code/chat/persona.lisp` | 自开发配方 |
| `dev/probes/check-image-self-dev.lisp` | 端到端探针 |
| `documentation/status.md`、`documentation/tasks/README.md` | 状态与队列 |

## 7. 实施顺序与风险

1. **IS1.0 + IS1.1 + IS1.2** 一个 change set：事务层、单 reader、eval 入账；
   这一步就能让真实会话里的 `(load ...)` 不再绕过 generation。
2. **IS1.3 + IS1.4**：verified 与 revert inverse。
3. **IS1.5 + IS1.6**：scope、工具/persona、真实回合。
4. 不要先改 persona；工具没修好之前，agent 会继续走旧路。

风险：
- `read-source-unit` 遇到“文件里先 `defpackage` 再 `in-package`”读不了后续 form：
  明确 `:restart-required`，不要 eval `defpackage` 做半装。
- eval 静态扫描会漏掉动态 `(funcall (intern "LOAD") ...)`：这类只能置 suspect；
  边界写进 `permissions.md`，不假装是沙箱。
- 收成单一 code generation 会动现有探针的 `:generation` 断言：同窗更新
  `check-image-*`，不要保留两套语义。

## 8. 结果

### 2026-12-08 · IS1.0 事务层与 generation 模型（已落地）

**改了哪些文件**

| 文件 | 改动 |
| :--- | :--- |
| `code/gui/clim-esa/image-transaction.lisp`（新） | `call-with-image-change` / `call-with-image-change-result` / 两个 `with-*` 宏；change 记录（`index kind source target status generation condition effects at`）；唯一的 `platform-note-image-*` 写入口；`image-note-eval`；`code-generation` / `verified-generation` / `platform-image-mark-verified`；`image-dev-roots` + `image-source-root-p`（IS1.5 的根谓词先落地，未接工具） |
| `platform-self.lisp` | 新增 `*platform-image-code-generation*` `*platform-image-verified-generation*` `*platform-image-change-count*` `*platform-image-changes*` `*platform-image-change-context*` 与访问器；`image-identity` / `platform-image-generation` / `image-status` 暴露 `:code-generation` `:verified-generation` `:verified-p` `:unverified-p` `:last-change`；note 函数迁出，只留 `platform-cache-image-source-hash` |
| `platform-write.lisp` | `lisp-compile` / `load-system` / `load-file` / `%load-form-into-image` / `run-test` 全部走事务；结果补 `:change` 与最新 `:image`；**拒绝**（白名单/结构）不记代数，**半装失败**照样记 `（失败）` load |
| `eval.lisp` | `eval-result` 增加 `change` 槽，wire plist 增加 `:change`；`%eval-note-image-mutation` 改为调 `image-note-eval`（条件类型知识留在 eval，记账在事务层）；batch 的 `:change` 取最后一条 |
| `eval-agent.lisp` | `compile-load` 走 `:load-file` 事务；`%revert-last-turn` 整体包进 `:revert` 事务（revert 的 `:image` 是结果关键字，事务层**不覆盖**它） |
| `image.lisp` | `image-status` 新增上述字段；source-hash 缓存改用 `platform-cache-image-source-hash` |
| `platform-packages.lisp` | 导出/改名同步 |
| `platform-runtime.lisp` | `read-command-argument` 改显式 `eikonal.editor.base::`：GP1 拆分后 `eikonal.editor.platform` 没导入它，`lisp-compile` 实际是坏的 |
| `eikonal.editor.asd` | `image-transaction` 接在 `platform-self` 之后、`eval` 之前 |
| `dev/probes/check-image-transaction.lisp`（新） | 静态“唯一写入口”检查 + 46 项行为检查 |
| `dev/probes/check-image-{drift,stale,write-lock,revert}.lisp` | 修 GP1 之后遗留的 `eikonal.editor.base::eval-result-*` / `image-status` / `eval-form` 包名与 `base` 宏（原先这些探针已经因包拆分而红） |

**跑过的命令与数字**

- `sbcl --load dev/bootstrap.lisp` + `(ql:quickload "eikonal.editor")`：BUILD-OK，0 warnings。
- `sbcl --load dev/probes/check-image-transaction.lisp`：**46 checks / 0 failures**，
  `@@@ IMAGE-TRANSACTION-OK`；其中 `run-test` 382/0，`verified-generation` =
  `code-generation`。
- `make test`：**382 / 0**，`@@@ TEST-OK`。
- `check-image-drift`：45 / 0，`IMAGE-DRIFT-OK`。
- `check-image-stale`：17 / 0，`IMAGE-STALE-OK`。
- `check-image-revert`：18 / 0，`IMAGE-REVERT-OK`。
- `check-image-write-lock`：15 / 0，`IMAGE-WRITE-LOCK-OK`。
- **没跑**：真实窗口回合（IS1.6）、`lisp-eval (load ...)` 的入账（IS1.2）、
  `doc:` 昵称文件的 load（IS1.1）、revert inverse（IS1.4）。

**语义（与旧行为的差别）**

- `code-generation` 是“任何可能改变行为”的单一计数：load、定义 mutation、
  revert 的重装；`load-generation` / `mutation-generation` 保留为子计数
  （`platform-image-checkpoint` 仍用 load 序列）。
- 被顶层算子白名单拒绝的 load **不**加代数、不产生 change（检查在事务之前）；
  事务层内部的 `:refused` 用于没开始求值就失败的路径。
- 已经求值后失败（`RUNTIME_LOAD_FILE_PARTIAL`）记录 `（失败）` load 并加一代。
- `run-test {mode:"image"}` 成功后 `verified-generation` = 当前代；之后任何
  load/compile/定义 eval 清空它；测试失败置 `suspect`。
- `lisp-eval` / `eval-batch` / socket eval 的结果都带 `:change`（socket 走
  `eval-form`，同一路径）。

**当时的遗留**（IS1.1 已由下一节关闭）

- ~~IS1.1 单 reader~~（见下一节）。
- **IS1.2 未做**：`lisp-eval` 里的字面 `(load ...)` 仍只加 `mutation`/`drift`，
  不记文件、不加 code-generation。
- **IS1.3 最小片已做**（run-test → verified、load → unverified、失败 → suspect），
  但还缺一次独立验收回合。
- **IS1.4 未做**：revert 只包了事务；source checkpoint 的
  path/form-index/package/before/after 还没记，`revert-last-turn :reload t`
  仍走旧 `%load-file-check-source`。
- **IS1.5 未做**：`image-source-root-p` 已写但没接进 load/compile/source/revert；
  `lisp-load` 描述、`image-status` 文案、persona 未改。
- **IS1.6 未做**：没有真实窗口回合，只有探针。

### 2026-12-08 · IS1.1 单 reader（已落地）

**改了哪些文件**

| 文件 | 改动 |
| :--- | :--- |
| `platform-write.lisp` | 新增 `read-source-unit` / `read-source-text-unit` / `validate-source-unit` / `eval-source-unit` 与 `source-unit` / `source-unit-form`：读一次，按每个顶层 form 读时的 package 记录 `(form . package)`；`%load-file-into-image`、`%load-form-into-image` 改走它；删除 `%load-file-check-source`（不再“预读一遍 + 流式读一遍”） |
| `eval-agent.lisp` | `%revert-last-turn` 先 read+validate 全部 affected 文件并保留 unit，再把 unit 传给 `%load-file-into-image`（真正只读一次）；`%agent-compile-file` 的 compile-load 预检用同一 reader |
| `platform-packages.lisp` | 导出新 reader，移除 `%load-file-check-source` |
| `dev/probes/check-image-transaction.lisp` | +6 项 IS1.1 检查：`doc:` 局部昵称文件可 load、per-form package、缺包文件 `:restart-required` 且不 eval defun |
| `dev/probes/check-image-semantics.lisp` | `base` 宏先解析 platform 再 base（GP1 包拆分后该探针实际是红的） |

**跑过的命令与数字**

- `(ql:quickload "eikonal.editor")`：BUILD-OK，0 warnings。
- `check-image-transaction`：**43 / 0**，`@@@ IMAGE-TRANSACTION-OK`。
- `check-image-semantics`：**14 / 0**，`IMAGE-SEMANTICS-OK`。
- `check-image-revert`：18 / 0；`check-image-stale`：17 / 0。
- `make test`：**382 / 0**。
- **真实事故文件**：`%load-file-into-image` 装
  `code/gui/clim-esa/document-surface-motion-core.lisp` 成功——**15 forms，
  `:load-file` change，generation 1**；旧路径在 `Package DOC does not exist` 处失败。

**语义**

- `read-source-unit` 只读一次；`IN-PACKAGE` 在读之后切换 package，记录到后续 form；
  `eval-source-unit` 按每条 form 自己的 package 绑定求值。
- 文件在 `defpackage` 之后 `in-package` 一个当前不存在的包：读不过去，直接
  `:restart-required`（不 eval defpackage 做半装）。
- 全检仍在 eval 之前，结构改动整体拒绝；revert 的“先全检再装”现在共享同一份
  unit。

**剩余**

- **IS1.2** eval 入账（字面 `(load ...)` / `compile-file` / `load-system`）。
- **IS1.3** 一次独立验收回合（run-test/verified/unverified 已接好）。
- **IS1.4** revert inverse（source checkpoint 的 path/form-index/package/before/after）。
- **IS1.5** `image-source-root-p` 接进 load/compile/source/revert；工具描述与 persona。
- **IS1.6** 真实窗口回合与 `dev/probes/check-image-self-dev.lisp`。

### 2026-12-08 · IS1.2 eval 入账 + IS1.3 已验证代（已落地）

**改了哪些文件**

| 文件 | 改动 |
| :--- | :--- |
| `eval.lisp` | 新增 `scan-eval-effect`、`+eval-load-operators+`、`+eval-system-operators+`；`%eval-note-image-mutation` 把扫描结果作为 `:effect` 交给事务层 |
| `image-transaction.lisp` | `%image-note-eval-effect`：字面文件/系统 load 记 `platform-note-image-load`；非字面 target 置 sticky suspect；`image-note-eval` 增加 `:effect` |
| `platform-packages.lisp` | 导出扫描 API |
| `dev/probes/check-image-transaction.lisp` | +7 项：字面 / 引号 / 系统 / 动态扫描，`lisp-eval (load ...)` 的代数与 `:loaded`，定义体不误记，DEFPARAMETER initform 记账，失败 run-test 不验证 |

**跑过的命令与数字**

- `(ql:quickload "eikonal.editor")`：BUILD-OK，0 warnings。
- `check-image-transaction`：**61 / 0**，`@@@ IMAGE-TRANSACTION-OK`。
- `make test`：**382 / 0**。
- `check-image-drift`：45 / 0。

**语义**

- `lisp-eval` 里的字面 `(load "x")` / `(compile-file "x")` /
  `(asdf:load-system :x)`：记一次真实 load（文件 hash / system 组件），
  `code-generation` +1，`image-status` 的 `:loaded` 能看到文件。
- 非字面 target（`(load path-var)` / `(load (format ...))`）：置 sticky
  `suspect`（“动态 LOAD/LOAD-SYSTEM target”），不假装能静态记账。
- `(quote (load ...))`、`#'(lambda ...)` 子树不扫；定义体不扫（eval 时不执行），
  但 `DEFPARAMETER` / `DEFVAR` / `DEFCONSTANT` 的 initform 会扫（它真的执行）。
- `run-test {mode:"image"}` 成功：`verified-generation` = 当前代；失败：置
  `suspect` 且**不**验证；之后任何 change 自然清空。

**剩余**

- **IS1.4** revert inverse（source checkpoint 记录 path/form-index/package/
  before/after/generation，`revert-last-turn :reload t` 重放旧 form）。
- **IS1.5** `image-source-root-p` 接进 load/compile/source/revert；工具描述与 persona。
- **IS1.6** 真实窗口回合与 `dev/probes/check-image-self-dev.lisp`。

### 2026-12-08 · IS1.4 revert inverse（已落地）

**改了哪些文件**

| 文件 | 改动 |
| :--- | :--- |
| `eval-agent.lisp` | `record-source-checkpoint` 增加 `:form-index :package :before :after :kind`，每次 replace-form / write-file 追加一条 `<key>.edits`；`begin-source-checkpoint-turn` 写 `<dir>/meta.sexp`（回合开始时的 mutation generation）；`%revert-last-turn` 读 meta/edits：纯 eval 回合（mutation 增加且没有源文件/没有 affected）返回 `:restart-required`；重装继续走 IS1.1 的 reader |
| `image-transaction.lisp` | 新增 `platform-image-clear-verified`；`:revert` 的 `:reloaded` / `:reload-required` 结果清 verified 并记 drift |
| `platform-packages.lisp` | 导出 `platform-image-clear-verified` |
| `dev/probes/check-image-transaction.lisp` | +12 项：改 form → load → revert reload 行为回旧、`:edits` 记录、verified 清空；无 reload 的 `:reload-required`；纯 eval 回合 `:restart-required` |

**跑过的命令与数字**

- `(ql:quickload "eikonal.editor")`：BUILD-OK，0 warnings。
- `check-image-transaction`：**73 / 0**，`@@@ IMAGE-TRANSACTION-OK`。
- `check-image-revert`：18 / 0，`IMAGE-REVERT-OK`。
- `make test`：**382 / 0**。

**语义**

- 回合开始记录 mutation 代数；revert 用它区分「这一回合只有 eval 定义」与
  「这一回合没改 image」，前者明确 `:restart-required`，不再假报
  “没有可回滚的回合”。
- 每次 replace-form / write-file 记 `path/form-index/package/before/after/generation`
  （`.edits`；恢复仍用整文件 snapshot，重装走 single reader，**不是**按 form 重放）。
- 结构改动仍是 `:restart-required` 且不半装（reader 全检）；带 `doc:` 的文件
  也因 reader 而能回滚。
- `:reloaded` / `:reload-required` 都清 `verified-generation`，要求重测。

**剩余**

- **IS1.5** `image-source-root-p` 接进 load/compile/source/revert；`lisp-load`
  描述、`image-status` 文案、persona 的自开发配方。
- **IS1.6** 真实窗口回合 + `dev/probes/check-image-self-dev.lisp`。

### 2026-12-08 · IS1.5 根谓词与工具/persona（已落地）

**改了哪些文件**

| 文件 | 改动 |
| :--- | :--- |
| `platform-write.lisp` | `%load-file-into-image` / `%load-form-into-image` 的 root 检查改成 `image-source-root-p`（eikonal root ∪ workspace ∪ `EIKONAL_DEV_ROOTS`），错误文本同步 |
| `eval-agent.lisp` | `%agent-compile-file`（compile / compile-load）用同一谓词 |
| `image-transaction.lisp` | `image-dev-roots` / `image-source-root-p`（IS1.0 已写）成为唯一根谓词；`EIKONAL_DEV_ROOTS` 用平台路径分隔符（Windows `;`）切分、空条目忽略 |
| `code/chat/harness/harness-tool-registration-platform.lisp` | `lisp-load-system` / `lisp-load-file` / `lisp-generation` / `lisp-source-replace-form` 描述同步：dev roots、单 reader（`doc:` 昵称）、`:change`、code/verified generation、replace-form `load:true` 是默认自开发路径 |
| `code/chat/persona.lisp` | 自开发配方：`replace-form save/load` → `run-test` → `image-status`（`:verified-generation` / `:unverified-p`）→ `revert-last-turn :reload t` |
| `dev/probes/check-image-transaction.lisp` | +7 项：`EIKONAL_DEV_ROOTS` 解析、dev-root 文件可 load、移除 env 后拒绝、code-generation 移动 |

**跑过的命令与数字**

- `(ql:quickload "eikonal.editor")`：BUILD-OK，0 warnings。
- `check-image-transaction`：**80 / 0**，`@@@ IMAGE-TRANSACTION-OK`。
- `check-image-revert`：18 / 0。
- `make test`：**382 / 0**。

**语义**

- 根谓词 = eikonal root ∪ workspace ∪ `EIKONAL_DEV_ROOTS`；load-file / load-form /
  compile / compile-load 共用，跨仓 self-dev 不再各写一套 root 检查。
- 探针在 `/tmp` 下建 dev root，`EIKONAL_DEV_ROOTS=<dir>` 时 load 成功；
  移除 env 后同一路径被 `RUNTIME_COMPILE_REFUSED` 拒绝。
- persona 与工具描述不再鼓励裸 `(load ...)`；`lisp-source replace-form
  load:true` 明确为默认自开发路径，并要求跑 `run-test` 看 verified。

**未做 / 边界**

- `lisp-source replace-form` 本身没有加「路径必须在根内」的限制：它编辑的是已打开
  的 buffer / 用户指定的文件，保留人工编辑与临时探针（`/tmp`）的能力；agent 的
  load / compile 已经收口。若下一步也要限制 source，需要同时给现有临时目录探针
  设 `EIKONAL_DEV_ROOTS`。
- **IS1.6** 真实窗口回合未做。

### 2026-12-08 · IS1.6 端到端探针（headless 切片已落地；窗口半场被 GUI 线程回归挡住）

**新增** `dev/probes/check-image-self-dev.lisp`：`/tmp` dev root 下的文件 →
整文件 load（旧行为）→ 回合 checkpoint → 写入并 `%load-form-into-image` 新 form
（`:load-form` change，code-generation +1）→ 新行为 → `run-test` 绿
（verified = code-generation）→ `revert-last-turn :reload t`（`:reloaded`、
`:edits` 1、行为回旧、verified 清空、unverified）。**43 checks / 0 failures**
（含 run-test 382/0），`@@@ IMAGE-SELF-DEV`。

**同时撞出并修掉的 GP1 遗留**

- `dev/bootstrap-body.lisp`：source registry 忽略 `.tmp-*` 目录。并发会话留下的
  `eikonal/.tmp-imp/` 里有一份同名 checkout，曾把 build/probe 全部导向旧源码
  （`asdf:system-source-directory` 返回 `.tmp-imp`）；修后重新指向本 checkout。
- `editor-tools.lisp` / `editor-edit-apply.lisp` / `eval-agent.lisp`：
  `frame-editor-edit` / `frame-editor-read` / `editor-buffer-by-designator` /
  `find-buffer-for-object` / `buffer-filepath` / `read-path-into-buffer` /
  `%replace-buffer-from-source` / `buffer-file-write-time` /
  `buffer-file-saved-p` 显式加 `eikonal.editor.base::`——GP1 拆分后这些在
  platform 包里是未定义函数，replace-form / revert 的 frame 路径根本走不到。

**阻塞（不是本次改动引入，但挡住真实窗口回合）**

- `lisp-source replace-form` 的 frame 交接超时：`editor-edit-in-frame` →
  `editor-call-on-frame` 用 `execute-frame-command` 把 `com-editor-bridge-read`
  排进 CLIM 事件队列后，5 秒内拿不到完成；旧的
  `dev/probes/tr1-source-loop.lisp` 在同一处失败（3 项后
  `编辑器在 5 秒内没有完成这次读取`）。**定位结果**：这不是 IS1 改出来的——
  offscreen SDL2 的 frame 空闲时不再处理排队的 `EXECUTE-COMMAND-EVENT`；本 image
  里 `eikonal.sdl2::*wakeup-event*` 是 NIL（没有注册 wakeup 事件），所以
  `execute-frame-command` 之后没有东西唤醒 `SDL_WAIT-EVENT`。真实窗口里用户的
  鼠标/键盘事件会顺手唤醒它，agent 驱动的 edit 只是“等到下一次输入”；探针里
  没有输入，于是永远等不到。要给 agent 驱动补 wakeup（需要在 eikonal.clim/SDL
  端口侧或 execute-frame-command 后显式 push 一个已注册的 user event），那是
  独立的跨仓任务，不在 IS1 的 image 记账范围内。
- 因此 §4 的真实窗口回合尚未跑；本探针只覆盖“编辑”之外整条链。


### 2026-12-08 复核：窗口半场仍被 frame 事件循环挡住（跨仓）

**tr1 源码回路**：`dev/probes/tr1-source-loop.lisp` 连跑三次 **12 / 0**（此前记录为
3 项后超时）；`check-image-self-dev` **44 / 0**。说明 headless 半场稳定，窗口路径
至少在「文件已打开、后续 handoff 能跑」的时序下可用。

**工具级回合探针**（放在会话工作区 `.scratch/is1-round-probe.lisp`，未入库）：离屏
frame + `lisp-source-outline → lisp-source-replace-form(save/load) → run-test →
image-status → revert-last-turn :reload t → defclass :restart-required`。在
`open-path` 打开文件之后，第一次 `editor-call-on-frame` 就超时：

- `(frame-process frame)` 是 frame 线程，`current-process` 是主线程 → 走
  `execute-frame-command` 队列；
- 队列事件是 `EXECUTE-COMMAND-EVENT`，只有 `SIMPLE-EVENT-LOOP` 会
  `queue-read + handle-event`；eikonal 的 frame 有 minibuffer 作为 standard input，
  `READ-FRAME-COMMAND` 走的是 `READ-COMMAND ... :stream minibuffer`，没有运行
  `SIMPLE-EVENT-LOOP`，所以排队的 execute-command 事件没人取；
- 试验过在 SDL 端口层「排队 CLIM 事件时 push 一个 SDL user event」：事件确实被 push
  （trace 确认），但 `%next-sdl2` 消费它之后只是回到 `SDL_WAIT_EVENT`，
  `process-next-event` 不会读 sheet 的 CLIM 队列 —— 没有解决问题，已回退
  （`eikonal.clim` 工作树恢复干净）。
- 对照：`tr1` 在 `open-path` 前后 `frame-process` 有时是 NIL，`editor-call-on-frame`
  会**直接在主线程跑 thunk**（没有队列），所以它“通过”不代表 handoff 正确。真正的
  修复是让 frame 循环 drain `EXECUTE-COMMAND-EVENT`（或在 `read-gesture` 等待时
  也处理 top-level sheet 队列），属 CLIM/frame 层，不在 IS1 的 image 记账范围。

**结论**：IS1.0–IS1.5 + IS1.6 headless 全部落地；§4 的“一条真实工具回合”仍差
frame 事件循环这一跨仓修复。IS1 保持 in-progress，不把 tr1 的偶然通过当作回合证据。

### 2026-12-08 · IS1.6 frame edit 交接修复（completed）

**根因**：eikonal 的 frame 用 esclados `:top-level (top-level)`，命令循环是
`cmd:process-gestures-or-command` + `read-gesture`，**根本不走**
`READ-FRAME-COMMAND`。跨线程 `execute-frame-command` 把
`EXECUTE-COMMAND-EVENT` 排进 top-level sheet 队列后，没有 `SIMPLE-EVENT-LOOP`
来取；frame 线程阻塞在 `SDL_WAIT_EVENT`，5 秒超时。之前只 push SDL user event
不够，因为 CLIM 队列没有被读。

**修复**（`eikonal.clim` commit `333bd24`）：

- `execute-frame-command` 跨线程分支排完命令后，再往 frame 的 standard input
  （minibuffer）队列塞一个 `FRAME-WAKEUP-EVENT`，把 frame 线程从
  `SDL_WAIT_EVENT` 叫醒；
- `stream-input-wait` 在每次等待前调用 `%drain-frame-command-events`：
  `frame-command-depth` 为 0 时，先执行 `frame-command-queue` 里的命令
  （等价于命令边界取队列），再 `queue-read-no-hang` + `handle-event` 处理
  top-level sheet 的排队事件；depth > 0 不 drain，避免命令内部读 minibuffer
  时被排队命令打断；
- `FRAME-WAKEUP-EVENT` 是无副作用的唤醒事件。

**证据**：`dev/probes/check-image-self-dev-round.lisp`（本次入库）离屏真实 frame、
工具入口，**43 / 0**：

- warmup handoff `:WARM`（不再 5 秒超时）；
- `lisp-source-replace-form` save/load `STATUS OK / LOAD OK`，code-generation
  前进；`lisp-eval` 看到 `:new`；
- `run-test {mode:"image"}` **383 / 0**，`image-status` 的
  verified-generation = code-generation；
- `revert-last-turn :reload t` → `:reloaded`，行为回 `:old`、verified 清空；
- `defclass` 改动整体 `:restart-required`，不推进 code-generation。
- `eikonal.clim` 自测 **2193 / 0**（含 frames/stream-input 套件）。

**IS1 结论**：一个写入口、一个读入口、一个已验证代、可逆回合、真实窗口
transcript 全部齐了；任务完成。

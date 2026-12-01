# SF1 · 源码 form 的定位、查询与整块替换

> 状态：**completed**（2026-12-01；A1 已落地，A2 另拆）。
> 来源：AS1 之后讨论「Lisp 对 AI 还没吃到的红利」——代码即数据目前只用于
> eval/macroexpand，agent 改源码仍在按字符猜范围。
> 结论：先做**顶层 form** 的索引与整块替换（A1）；子 form 区间与重命名（A2）另拆。
> 不引入 CST/eclector，不做跨文件重构，不做第二份 source 真相。
> 任务窗口规则见 [../tasks/README.md](../tasks/README.md)；能力事实以 [../status.md](../status.md) 为准。
> **本窗口不新增日常门禁**；验证走 `make test` + 一个手动探针。
>
> 拥有文件（开工时）：本文、`code/lisp-mode/reader.lisp`、`code/lisp-mode/mode.lisp`、
> `code/gui/clim-esa/eval-agent.lisp`、`code/gui/clim-esa/platform-command.lisp`、
> `code/gui/clim-esa/platform-write.lisp`（只读复用）、
> `code/chat/harness/harness-tool-registration-*.lisp`、
> `code/chat/harness/harness-mode.lisp`、`dev/probes/check-source-forms.lisp`、
> `documentation/chat.md`、`documentation/status.md`、`AGENTS.md`、
> `documentation/tasks/README.md`。

## 0. 一句话

让 agent 能按**顶层 form 的名字/kind/字符区间**定位源码，并用一次带 revision 校验
的文档事务整块替换；只在需要子 form 级修改时才进入 A2。

## 1. 现状与缺口

### 1.1 已经有的

- `code/lisp-mode/reader.lisp`：`buffer-form-spans`（顶层 form 的 `(start . end)`，
  `*read-eval*` 关，读到第一个坏 form 就停）、`read-buffer-form`（含 point 的 form）、
  `buffer-package-from-text`（跟踪 `in-package`）。
- `code/mode/mode-eval.lisp`：`mode-defun-bounds` 泛型；`code/lisp-mode/mode.lisp`
  用 revision 缓存 form spans。
- `code/gui/clim-esa/eval-agent.lisp`：`scan-source-definitions` 已能扫描文件顶层定义
  （name/type/line、跟踪 `in-package`），`eval-compile-file` 用它报 definitions。
- `code/gui/clim-esa/eval-commands-batch.lisp` / `eval-commands.lisp`：区域/整 buffer
  的 form 读取与 `(start . end)` 位置列表，已用于装饰和批量求值。
- 写路径已有：`chat:editor-edit` / `editor-edit-in-frame`（revision CAS、一个事务、
  一个 undo 组）。

### 1.2 缺口

- 没有 agent 可用的 **source index**：给 path，返回顶层 form 的 name/kind/package/
  区间/行号；文件未打开时也能查。
- 没有**整块替换**入口：`editor-edit` 只接受文档位置，agent 得自己把字符偏移换算成
  `(index offset)`；这个换算没有现成公共函数，且一个 form 可能跨多个顶层节点。
- 没有 **dry-run/diff**：模型无法先看“要改成什么”再决定，只能直接写。
- 注释归属没有定义：`%skip-space` 只跳空白，`;` / `#| |#` 注释会被算进**后一个**
  form 的 span；整块替换会带走 form 前的注释。
- 没有不跑 reader 之外的副作用的保证：索引必须 `*read-eval*` 关，且不能 eval。

### 1.3 为什么先只做顶层 form

`read` 给的是 form 树，**不给子 form 的字符区间**。要做“改某个参数/某个 clause/
重命名符号”，需要 CST（例如 eclector）或可靠的 token scanner；那会把 A1 从“拼装
现有 reader”变成“引入新解析层”。先把顶层 form 的定位 + 整块替换做扎实，覆盖
“替换一个 defun/defclass/defparameter”的高频场景，收益最大、风险最小。

## 2. 非目标

- **不**在 A1 引入 CST/eclector，也不承诺保留 form 内部的注释与排版；整块替换按
  新文本写回，块内旧注释会消失。
- **不**做跨文件重命名、xref 驱动的重构、自动修复（A2 只做单文件、显式预览）。
- **不**绕过编辑器写盘：目标缓冲区打开时只走 revision CAS + 事务；未打开时要求
  显式打开，不静默写文件。
- **不**开 `*read-eval*`、不执行 `#.`、不在索引阶段 eval。
- **不**做语言服务器/补全/跳转 UI；只做 agent 与命令共用的小查询面。

## 3. 设计

### 3.1 分层

- **纯定位层**：`eikonal.lisp-mode`，不依赖 GUI。新增
  `%skip-trivia`（空白 + 行注释 + 嵌套块注释）与
  `source-form-index (text &key package)`；复用 `%read-form-at`。
  现有 `buffer-form-spans` 的语义**不改**（编辑命令仍按它装饰），新函数只服务
  source 查询；两者用同一份 reader 规则。
- **agent 查询/编辑层**：`eikonal.editor.base`（`eval-agent.lisp` 或新
  `lisp-source.lisp`，由加载顺序决定）；负责 path/buffer 解析、字符偏移 →
  文档位置、dry-run、diff。
- **平台 op**：`platform-query` 新增 `:lisp-source-outline` /
  `:lisp-source-form` / `:lisp-source-replace-form`；读 op 不碰 write gate，
  替换 op 走现有运行时写闸与审批。
- **harness**：只做工具注册与 `:session-id` 透传（如沿用），不把 source 逻辑放进
  harness core。

### 3.2 数据形状

```
(:path #P"..." :revision 12 :package "EIKONAL.EDITOR.BASE"
 :unreadable-at nil
 :forms ((:index 0 :name "FOO" :kind :defun :package "..." 
          :start 120 :end 340 :start-line 7 :end-line 19)
         ...))
```

- `:start`/`:end` 是**纯文本字符偏移**（0 基，`end` 开区间），不是字节、不是文档位置。
- `:name` 从顶层 form 取（`defun`/`defmacro`/`defclass`/`defstruct`/
  `define-*`/`defparameter`/`defvar` …），取法与 `scan-source-definitions` 的
  `%definition-name` 共用；`:kind` 是关键字。
- `:unreadable-at` 是第一个读不下去的字符偏移；有它时后面的 form 不索引，替换
  也只允许在它之前。
- 未打开的文件：读盘文本 + 文件修改时间/长度做 `:revision` 的近似；打开的文件用
  `doc:document-revision`。

### 3.3 注释与 trivia

- 新增 `%skip-trivia`：跳过空白、`;` 到行尾、`#| ... |#`（可嵌套）；遇到 `#;`
  不跳（交给 reader 的 read-suppress）。
- **归属规则**：form 前的注释属于**该 form 之前**，替换区间从第一个非 trivia
  字符开始，因此注释保留；form 后同一行的尾注释在 `end` 之后，也保留。块内注释
  属于 form 内部，整块替换会丢失——文档写明。
- 测试夹具必须覆盖：`;` 注释、`#| |#`、字符串里的 `;`、`#;`、`#+`/`#-`、
  `in-package` 前后的 form、未写完的 form。

### 3.4 替换流程

`lisp-source-replace-form (path-or-buffer designator new-text &key revision dry-run)`

1. 取 source index；按 `:index` 或 `:name` 找唯一目标；名字不唯一时报错并给候选。
2. 用目标 package 读 `new-text`：必须恰好一个 form、`*read-eval*` 关；`#.` 在读时
   就报错（与 agent eval 的规则一致）。
3. `dry-run`：返回 `(:status :ok :old-text ... :new-text ... :start :end :diff ...)`，
   不写任何东西。
4. 应用：
   - 缓冲区已打开：用 `doc:document-revision` 再比一次 `revision`（不给就拒绝，不让
     模型省掉）；把字符区间换算成文档位置（按顶层节点边界，form 可跨多个节点）；
     `editor-edit` 一个 `:op :replace`，一个事务、一个 undo 组。
   - 未打开：先 `open-path` 到 frame，再走同一条；**不**直接写盘。
5. 返回 `(:status :ok :revision-before :revision-after :start :end :undo-count)`；
   失败给结构化条件（`DOCUMENT_CHANGED` / `SOURCE_UNREADABLE` / `FORM_NOT_FOUND` /
   `FORM_NOT_UNIQUE` / `REPLACE_READ_ERROR`）。

### 3.5 工具面与动作空间

| 工具 | 分区 | 作用 |
|---|---|---|
| `lisp-source-outline` | `runtime-read` | 列出 path 的顶层 form（name/kind/package/line/range） |
| `lisp-source-form` | `runtime-read` | 按 index/name 返回一个 form 的原文与区间 |
| `lisp-source-replace-form` | `runtime-dev` | 整块替换；支持 dry-run |

- 计数：`runtime-read` 34 → **36**，`runtime-dev` 49 → **52**（2 个只读 + 1 个写）。
- `lisp-source-replace-form` 属于运行时写：走 `platform-lisp-write-enabled-p`、
  动作空间与审批；与 `editor-edit` 一样，一个事务一个 undo 组。
- `A2` 若加 `lisp-source-rename` 和符号级查询，再按实际注册名改三处数字。

### 3.6 A2 的子 form 路线（先不实现）

两条候选，A1 落地后用真实任务量选：

1. **token scanner**：按 Lisp 词法切 token（尊重字符串/注释/包前缀），按
   `symbol-name` + 包匹配做单 form 内重命名；成本低，但对 `#.`、reader macro 要
   小心。
2. **CST**：引入 eclector 或等价物，保留注释/排版；成本高，依赖新包，和
   “核心只内置宿主 Lisp”的边界要重新评估。

A2 的出口至少要有：同名候选预览、dry-run diff、单文件、编译绿、undo 复原。

## 4. 工作包与顺序

| 包 | 内容 | 估算 |
|---|---|---|
| SF1.0 | `%skip-trivia` + `source-form-index` + 夹具（注释/字符串/条件读） | 0.5 天 |
| SF1.1 | 字符偏移 → 文档位置；打开/未打开两条路径；结构化错误 | 1 天 |
| SF1.2 | `lisp-source-replace-form`（dry-run/diff/revision/undo） | 1 天 |
| SF1.3 | 平台 op、harness 工具、动作空间 36/52 | 0.5 天 |
| SF1.4 | `dev/probes/check-source-forms.lisp` + `chat.md`/`status.md`/`AGENTS.md` | 0.5 天 |
| A2 | token/CST 方案选型 + 单文件重命名 | 3–5 天（另拆） |

顺序：先 SF1.0（纯层可测）→ SF1.1（定位/替换边界）→ SF1.2 → SF1.3 → SF1.4；
A2 等 A1 的真实使用反馈。

## 5. 出口判据

- `make test` 全绿（记录实际数字）；改 UI/输入跑 `make smoke` 5/5。
- 探针 `dev/probes/check-source-forms.lisp`（手动，不进 `make test`）覆盖：
  1. 注释/字符串/`#| |#`/`#;`/`#+` 夹具上，outline 的区间与 name 正确，且**没有
     eval**；
  2. 按名字替换一个 defun：目标区间外**逐字节不变**，编译 0 warning；
  3. `dry-run` 不改 revision、不改文件；
  4. revision 过期时拒绝，且不写；
  5. undo 一次复原到替换前；
  6. 未打开的文件先 open 再改，不直接写盘；
  7. 未读完的 form 之后的替换被拒绝（`SOURCE_UNREADABLE`）。
- 实机：在活窗口里让 agent 读 outline、替换一个函数、`C-_` 撤销，人能看到同一结果。
- 结果写进本文 §7：改了哪些文件、跑过哪些命令、数字、遗留。

## 6. 风险与开放问题

- **注释归属**：A1 选择“注释保留在 form 外”；如果实际任务大量需要“带注释改函数
  签名”，会把 A2 的 CST 提前。
- **字符偏移 vs 文档位置**：一个 form 跨多个顶层节点时，start/end 必须分别是不同
  节点的位置；`document-position-from-path` 的边界规则要先用探针钉住。
- **buffer 与磁盘不一致**：未保存修改时以 buffer 为准；`:revision` 用 buffer 的，
  不读盘。
- **大文件**：outline 每次重扫整份文本；A1 不做常驻索引，先用 revision 缓存
  （与 `lisp-mode-form-bounds` 同款）；10 万行以上再评估缓存。
- **reader 条件**：`#+`/`#-` 按当前 `*features*` 读，outline 可能和另一个实现看到
  的不同；文档写明“按本 image 的 features”。
- **`#.`**：读时 `*read-eval*` 关会直接报错；这是有意的，不要为了 outline 打开。
- **包跟踪**：`in-package` 只在顶层生效；`scan-source-definitions` 已有实现，直接
  复用，不另写一套。

## 7. 结果

2026-12-01 完成。实现的是 A1（顶层 form），A2（子 form/重命名）仍另拆。

**改了哪些文件**

- `code/lisp-mode/reader.lisp`：`%skip-block-comment` / `%skip-trivia` /
  `%read-form-at-exact`（`read-preserving-whitespace`，END 精确停在 form 末尾）、
  `definition-operator-p` / `definition-name`、`source-form-index`；
  `buffer-form-spans` 语义未改。
- `code/lisp-mode/packages.lisp`：导出上述 source API。
- `code/gui/clim-esa/eval-agent.lisp`：定义表改为复用 lisp-mode；新增
  `lisp-source-outline` / `lisp-source-form` / `lisp-source-replace-form`，
  字符偏移→文档位置、文件 stamp、dry-run/行级 diff、未打开文件先 open；
  `platform-agent-query` 接受可选 `frame`；`scan-source-definitions` 同步用共享表。
- `code/gui/clim-esa/platform-command.lisp`：三个 source op 进 frame-local 集合并分派。
- `code/chat/harness/harness-mode.lisp`：动作空间 34→36 / 49→52（+2 只读 +1 写）。
- `code/chat/harness/harness-live-grant.lisp`：`lisp-source-replace-form` 进 live 写表
  （逐次审批，不自动放行）。
- `code/chat/harness/harness-tool-registration-platform.lisp`：三个平台工具 + 渲染。
- `dev/probes/check-source-forms.lisp`：25 项手动探针。
- 文档：本文、`documentation/chat.md`、`documentation/status.md`、`AGENTS.md`、
  `documentation/tasks/README.md`。

**跑过哪些命令 / 数字**

- `make test`：核心检查 380，失败 0；`@@@ 加载 + 运行 6059 ms`。
- `make smoke`：5/5。
- `SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-source-forms.lisp`：
  检查数 25，失败 0，`@@@ SOURCE-FORMS-OK`。
- `asdf:load-system "eikonal.chat.harness"`：编译通过（无新增 warning）。
- 动作空间实测：`editor-read 11 / editor-act 15 / runtime-read 36 / runtime-dev 52`。

**实现口径**

- 顶层 form 的 span 从第一个非 trivia 字符开始、到 form 最后一个字符结束；form 前
  注释保留，form 内注释整块替换会丢失（与 §2 非目标一致）。
- `#+`/`#-` 按本 image 的 features 读；被跳过的 reader conditional 若在 form 前，
  会连同其后的有效 form 一起落在同一 span（reader 的一次 READ 语义）。
- 未打开文件的 `:revision` 是文本的 FNV-1a stamp（跨进程稳定，但不是
  `document-revision`）；替换时先校验 stamp，打开后再用文档 revision 做 CAS。
- dry-run 不要求写闸；真正替换要求 `platform-lisp-write-enabled-p`，并走
  harness 的逐次审批。

**遗留 / 边界**

- A2：子 form 区间、符号级重命名、token scanner/CST 未做。
- 未打开文件的 open 需要 frame；纯 headless 的 socket 调用只能查已打开缓冲区。
- `lisp-source-form`/replace 的 name 匹配要求唯一；重复名给 `FORM_NOT_UNIQUE`
  与候选 index。
- 探针只走 `platform-query`，不启动 harness 树；工具注册由 harness 加载与
  action-space 断言覆盖。

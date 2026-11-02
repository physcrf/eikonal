# ED1：agent 直接编辑 document（`editor-edit`）

> 状态：**planned / 待办**；2026-11-02。
> 范围：`code/gui/clim-esa/`（`editor-tools`、`gui-commands`、`gui-frame`、`platform`）、
> `code/chat/`（`editor-bridge`、`harness/harness-tool-registration`）、
> `code/document/`（只使用现有事务协议，不改它）。
> 依赖：无。但与 [AM1（动作空间）](../../../eikonal.harness/docs/action-space-modes-plan.md) 共用
> 工具表与评测指纹，**本任务的工具面改动要先定稿，AM1 再罩模式**。
> 结果：见 §9（待填）。

---

## 0. 一句话

把 `editor-write` 的「字符串搜索替换」升级成 **`editor-edit`**：按 document 位置改、带 revision
校验、一次调用一个事务/一个撤销条目、对象边界外拒绝——agent 改编辑器走的是**和用户按键同一条
事务路径**，只是入口不同。

## 1. 现状与问题

### 1.1 今天的写链路

```
tool `editor-write`
  → chat:editor-replace-text        (code/chat/editor-bridge.lisp:88)
  → editor-replace-text-in-frame    (code/gui/clim-esa/editor-tools.lisp:410)
  → com-editor-apply-edit           (code/gui/clim-esa/editor-tools.lisp:263)
  → apply-editor-text-edit          (code/gui/clim-esa/editor-tools.lisp:244)
```

它有四个硬限制：

1. **只有「第一处 OLD→NEW」**，没有位置。改哪一处取决于文本内容；同一个字符串出现两次就只能
   改第一处，要改第二处没有入口。
2. **没有冲突检测**。agent 读到文本、算好替换、调用工具，这中间用户可能已经改过同一段——
   替换会按旧字符串匹配到别处，或者静默改错。
3. **只能一次一处**。多条修改要多次调用、多个撤销条目；没有批量原子性。
4. **对象缓冲区几乎不可写**：只允许 OLD 落在同一行的纯字符段内，对象本身拒绝（这条是对的），
   但文本范围也不跨对象——agent 想在一个公式前后各改一句，得先知道坐标，而工具不收坐标。

### 1.2 事务边界的现状（关键）

命令边界 `execute-frame-command :around`（[gui-commands.lisp:85](../../code/gui/clim-esa/gui-commands.lisp)）
只对 **当前缓冲区** 开 document 事务，而且是 `:commit-on-error t`——报错前已经改掉的那部分
照样提交（对人类单条命令合理，对 agent 的批量编辑不是）。

后果两条：

- agent 改**非当前**缓冲区时，没有事务包住 → 没有撤销条目、注解不按事务平移；
- 批量编辑中途失败 → 留下半截文档，而且它会被当成一条正常撤销记录。

### 1.3 并发与查询面

- `pending-editor-edit` 槽只允许一个编辑在跑，第二个请求被拒——但报的是一句中文，
  没有稳定错误码（[[editor-tools.lisp:410]](../../code/gui/clim-esa/editor-tools.lisp)）。
- 查询面没有 revision：`editor-buffers` 的行只有 name/path/modified/format/current
  （[gui-frame.lisp:73](../../code/gui/clim-esa/gui-frame.lisp)），`editor-document` 摘要只有
  `:modified`（[platform.lisp:200](../../code/gui/clim-esa/platform.lisp)）。
- document 层其实**已经有** revision：`document-revision` 泛型、buffer 后端每次原始编辑 +1
  （[document-edits.lisp:82](../../code/base/document-edits.lisp)），tree 后端每次编辑 +1
  （[simple-document.lisp:158](../../code/document/simple-document.lisp)）——只是没暴露给 agent。

## 2. 设计

### 2.1 三条分工

| 人做什么 | agent 用什么 | 例子 |
|---|---|---|
| 按键打字 / 选中一段替换 | `editor-edit` | 改一句话、插一行、删一段 |
| 按 M-x 跑命令 | `editor-call-command`（已有，14 条白名单） | 注释行、切模式、分窗、保存 |
| 插入/修改对象 | 命令或对象层（ED3） | 插图片、改公式 |

规则：**人会按键写的东西用 `editor-edit`，人会按 M-x 做的事用命令**。不要让 agent 用
`editor-edit` 去模拟命令（那会绕过命令的语义与撤销分组），也不要让命令去承担文本编辑。

### 2.2 工具面：`editor-edit`（替换 `editor-write`）

```json
{
  "buffer": "eikonal.lisp",
  "expect_revision": 412,
  "ops": [
    {"op": "replace", "start": [12, 4], "end": [12, 9], "text": "handler"},
    {"op": "insert",  "at": [15, 0], "text": ";; note\n"},
    {"op": "delete",  "start": [20, 0], "end": [22, 3]},
    {"op": "replace_text", "old": "foo", "new": "bar", "occurrence": 1}
  ]
}
```

- `buffer`：缓冲区名或路径；省略 = 当前编辑区缓冲区。聊天输入框永远排除（与 `editor-buffers` 同口径）。
- 坐标就是查询工具返回的 `(index . offset)`（`editor-selection` / `editor-node-at-point` /
  `editor-document`），不另造一套。
- **ops 按调用前的快照解释**：实现校验不重叠、不倒序、在界内，然后**从后往前**应用——
  agent 不需要自己追踪前一条 op 造成的位移。
- `replace_text` 是旧 `editor-write` 的便捷路径（内部先算范围、再走同一事务），保留
  「不用坐标也能改一句」的用法，但不再是唯一入口；`occurrence` 缺省 1。

输出（单字符串渲染，结构化数据留在 platform 模块）：

```
eikonal.lisp：3 条 op 已应用（revision 412 → 415）
  replace 12:4-12:9 → "handler"
  insert  15:0      → ";; note\n"
  delete  20:0-22:3
1 个撤销条目（C-_ 一次撤回）
```

### 2.3 五条不变量

**① revision 必填（乐观并发）**

`expect_revision` 是目标缓冲区的 `document-revision`。命令在 **frame 线程上、动手之前**再比一次：
不等就报 `DOCUMENT_CHANGED`，一个字符都不改。agent 从 `editor-buffers` / `editor-document`
拿到 revision，编辑后再拿返回值里的新 revision 继续——不需要为每一步重新读全文。

**② 一次调用 = 一个事务 = 一个撤销条目；出错整批回滚**

`com-editor-apply-edit` 要进命令边界的**例外名单**（和 `undo`/`redo` 同类），由它自己开事务：

```lisp
(call-with-document-command-transaction buffer thunk :commit-on-error nil)
```

默认 `nil` 即回滚（[transaction.lisp:216](../../code/document/transaction.lisp)）。这样：
非当前缓冲区也有撤销条目；批量中途失败不会留半截文档；撤销条目不会和用户的连续打字合并
（`com-editor-apply-edit` 不是三个打字命令之一）。

**③ 对象边界**

- 纯文本缓冲区：范围任意（可跨行）。
- 带对象的缓冲区：范围不得跨对象 item；v1 沿用现有实现的行内限制（同一行纯字符段），
  跨对象/跨行报 `OBJECT_IN_RANGE`。
- tree 文档（`.eikon`）：v1 一条 op 只在**同一个文本节点**内；跨节点报 `OBJECT_IN_RANGE`，
  块级操作留给以后。

**④ 线程与串行**

沿用现有的帧交接（`editor-call-on-frame` + pending 槽 + `com-editor-apply-edit`），
把 pending 结构从 `(designator old new)` 换成 `(designator revision ops)`；
第二次并发请求改为稳定错误码 `PLATFORM_BUSY`，而不是一句中文。

**⑤ 不抢用户的光标**

编辑后按范围映射当前视图的 point/selection/mark（现有 `%map-after-replacement` 泛化成
range 版本），不主动把光标移到编辑处，也不跳屏。

### 2.4 错误码

| 码 | 场景 |
|---|---|
| `DOCUMENT_CHANGED` | `expect_revision` 与当前不一致 |
| `INVALID_RANGE` | 越界、倒序、区间重叠 |
| `OBJECT_IN_RANGE` | 范围跨对象 / 跨 tree 节点（v1） |
| `READ_ONLY_BUFFER` | 缓冲区只读 |
| `BUFFER_NOT_FOUND` | 名字/路径找不到打开的缓冲区 |
| `PLATFORM_BUSY` | 另一条编辑还没完成 |
| `EDIT_TOO_LARGE` | 单次编辑超过大小上限 |
| `NO_FRAME` | 没有可用编辑器窗口 |

### 2.5 接线点（按文件）

| 文件 | 改什么 |
|---|---|
| `code/gui/clim-esa/gui-commands.lisp` | 例外名单加 `com-editor-apply-edit`（不套当前缓冲区事务） |
| `code/gui/clim-esa/editor-tools.lisp` | pending 结构带 revision+ops；`apply-editor-edit` 开目标缓冲区事务、从后往前应用、失败回滚；光标映射 |
| `code/gui/clim-esa/gui-frame.lisp` | `editor-buffer-description` 加 `:revision`；桥加 `edit` 能力槽 |
| `code/gui/clim-esa/platform.lisp` | `platform-document-summary` 加 `:revision` |
| `code/chat/editor-bridge.lisp` | `editor-edit` 入口（替代/包裹 `editor-replace-text`） |
| `code/chat/harness/harness-tool-registration.lisp` | `editor-write` 工具定义换成 `editor-edit`（参数、描述、输出渲染） |
| `eikonal.harness/docs/platform-contract.md` | §3 工具表改名并把 `:revision` 写进查询面约定 |
| `dev/audits/check-agent-eval.lisp` | `*eval-tools*` 换名（指纹随之变化） |
| `dev/audits/check-editor-tools.lisp` / `check-chat-harness.lisp` | 断言按新工具改 |

### 2.6 权限与护栏

- `:write` / **`:never` 审批**（与今天 `editor-write` 一致）。日常改字不弹审批；回退靠撤销。
- 只读缓冲区拒绝；`EDIT_TOO_LARGE` 设单次大小上限（建议 200 KB）——整文件重写应该走 fs 工具。
- 撤销条目**不合并**：一次工具调用就是一步 `C-_`。

## 3. 工作包（待办）

### ED0 查询面与工具表（0.5 天）

- [ ] `editor-buffer-description` 加 `:revision`（`doc:document-revision`），`editor-buffers` 行透出。
- [ ] `platform-document-summary` 加 `:revision`，`editor-document` 工具透出。
- [ ] `platform-contract.md` §3：`editor-write` → `editor-edit`，查询面约定补 `:revision`。
- [ ] `check-agent-eval` 的 `*eval-tools*` 换名；Tier A 任务里 `editor-write` 的引用改掉。

### ED1 编辑原语（1.5 天）

- [ ] pending 结构：`(designator revision ops)`；`editor-edit` 的 JSON → ops 解析。
- [ ] `com-editor-apply-edit` 进例外名单；内部对目标缓冲区开 `:commit-on-error nil` 事务。
- [ ] 快照语义：校验 + 从后往前应用 + `replace_text` 便捷 op；op 文本可含换行（按行拆分/合并）。
- [ ] revision CAS、错误码、`PLATFORM_BUSY`。
- [ ] 新审计 `check-platform-edit`（§4 的十条）。

### ED2 边界与体验（1 天）

- [ ] 对象/节点边界（buffer 行内、tree 单节点）。
- [ ] 只读、大小上限、光标/选区映射。
- [ ] 树文档（`.eikon`）路径走通；跨节点明确拒绝。

### ED3 对象插入（可选，1.5 天）

- [ ] `insert-object` op：用 `insert-document-object` + 包注册的构造器（`insert-image` 现在是
      交互命令，agent 用不了，这条是补口）。
- [ ] 构造器注册进 `register-document-object-kind`（新增 `:make` 字段），缺包时明确拒绝。

## 4. 验收判据（`check-platform-edit`）

1. 正常 replace / insert / delete：文本正确、revision 单调变化。
2. revision 不符 → `DOCUMENT_CHANGED`，文档逐字符未变。
3. 五条 op 中第三条非法（越界/对象）→ **整批回滚**，前两条也不留。
4. 一次调用恰好一个撤销条目；`C-_` 后文档等于调用前。
5. 范围跨对象 → `OBJECT_IN_RANGE`；tree 跨节点同样拒绝。
6. 只读缓冲区 → `READ_ONLY_BUFFER`，无副作用。
7. 并发第二次编辑 → `PLATFORM_BUSY`（不是裸错误）。
8. 编辑**非当前**缓冲区 → 有撤销条目（钉住 §2.3②）。
9. 光标/选区在编辑后仍落在合理位置（编辑范围外的光标不动）。
10. 编辑后缓冲区变脏（modified），`save-buffer` 能落盘。

## 5. 风险

| 风险 | 处置 |
|---|---|
| 边界例外名单改动影响其它命令 | 只按命令符号精确匹配 `com-editor-apply-edit`，并加一条「其它命令仍在边界事务里」的回归 |
| 从后往前应用与坐标快照不一致 | 审计第 3 条专门钉（第三条非法 → 整批回滚） |
| 树文档跨节点编辑被拒后 agent 反复重试 | 错误信息里给出「请按节点拆分 op」的具体指引 |
| 工具改名让旧评测任务失效 | ED0 一起改 `*eval-tools*` 与 Tier A 任务；指纹变化即作废旧基线（与 AM1 同口径） |
| 大文件整段替换导致卡顿 | `EDIT_TOO_LARGE` + 从后往前 + 单事务；必要时按 op 数限流 |

## 6. 与 AM1 的关系

- `editor-edit` 属于 `:editor-act`；按 AM1 的建议，`:runtime-read` / `:runtime-dev` 是它的超集。
- 工具名与工具表在 ED0 定稿，AM1 的 M0（口径、指纹）随后按新表写，避免指纹改两遍。
- 两个任务的审计都跑在 `make audit` 里；`check-platform-query` 的 122 项在 ED0/ED1 后需要
  按新工具名适配一次。

## 7. 不做

- 整文件重写（fs 工具）、`patch`/diff 语义；
- tree 文档的跨节点/块级结构编辑（v2）；
- 移动用户光标、切窗口、打开文件（命令白名单的事）；
- 编辑聊天输入框与聊天记录；
- 用 eval 改文档（绕过 document 事务，等于拆掉撤销体系）。

## 8. 锚点

| 东西 | 位置 |
|---|---|
| 写链路 | `code/chat/editor-bridge.lisp:88`、`code/gui/clim-esa/editor-tools.lisp:410` / `:263` / `:244` |
| 命令边界与事务 | `code/gui/clim-esa/gui-commands.lisp:85`、`code/document/transaction.lisp:216` |
| revision | `code/document/protocol-document.lisp:59`、`code/base/document-adapter.lisp:100`、`code/base/document-edits.lisp:82` |
| 缓冲区描述 | `code/gui/clim-esa/gui-frame.lisp:73` |
| 平台查询 | `code/gui/clim-esa/platform.lisp:123`（selection）、`:200`（document 摘要） |
| 工具定义 | `code/chat/harness/harness-tool-registration.lisp`（`register-editor-tools`） |
| 对象插入原语 | `eikonal.api:insert-document-object`（`eikonal.image` 的 `insert-image` 在用） |

## 9. 结果

（完成后填：改了哪些文件、跑过哪些命令、审计项数、遗留。）

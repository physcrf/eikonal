# SP1 · agent eval session 的持久化与显式重放

> 状态：**completed**（2026-12-01）。
> 来源：AS1 把 package/history/transcript 做进了内存；重启即失，transcript 也还
> 不能跨进程复用。这是「会话即代码」里唯一还缺的持久化。
> 结论：**只持久化 transcript + package**，重启后按需读回；**不自动重放定义**，
> 重放必须显式、可 dry-run、过写闸。
> 任务窗口规则见 [../tasks/README.md](../tasks/README.md)；能力事实以 [../status.md](../status.md) 为准。
> **本窗口不新增日常门禁**；验证走 `make test` + 一个跨进程手动探针。
>
> 拥有文件（开工时）：本文、`code/gui/clim-esa/eval.lisp`、
> `code/gui/clim-esa/eval-socket.lisp`（只加 session 绑定）、
> `code/gui/clim-esa/eval-log.lisp`（复用截断/落盘规则）、
> `code/gui/clim-esa/platform-command.lisp`、`code/chat/harness/harness-mode.lisp`、
> `code/chat/harness/harness-tool-registration-platform.lisp`、
> `dev/probes/check-session-persist.lisp`、`documentation/chat.md`、
> `documentation/status.md`、`AGENTS.md`、`documentation/tasks/README.md`。

## 0. 一句话

session 跨进程保留的是**“这次对话做过什么”**（package + transcript），不是定义；
定义仍然属于 image，重放是显式的、可预览的、有副作用的操作。

## 1. 现状与缺口

### 1.1 已经有的

- AS1 的 `eval-session`：`name/package/history/transcript/lock/created/updated`，
  key `chat:<chat-session-id>` / `default`，64 LRU，transcript 上限 200。
- 每次 eval 记录 `:time/:source/:form/:status/:package/:printed/:output/:condition/
  :approval/:duration-ms`；reset 追加 `:reset` 标记。
- eval-log 已有 append-only 文件、0600、单行截断与轮转（`eval-log.lisp`）。
- `chat:chat-session-id` 是文件名安全的字符串；对话本身按工作区落盘。
- socket 的 `note-eval-session` 在事后记录，但求值期间没有绑定 `*eval-session-id*`。

### 1.2 缺口

- 重启后 session 为空：package 回到 CL-USER，transcript 没有。
- 无法把“这次对话定义了哪些东西”带到新进程/child（见 IM2）。
- eval-log 的 `:session` 对 socket 路径是 NIL，按会话过滤不完整。
- LRU 淘汰只读 `updated`；理论上可能在另一个线程正在 eval 时把 session 摘掉。

## 2. 非目标

- **不**把 session 当 image 回滚：reset/重放都不清定义、不撤销已加载系统。
- **不**自动重放 transcript：`defparameter`/`defclass`/`load` 有副作用，类重定义
  还可能让 image 永久不可 reload（见 `eikonal.harness/docs/platform-introspection-plan.md`
  §1.8）。
- **不**做跨进程共享活 image / 远程 session / 多客户端同步。
- **不**持久化 readtable、`*default-pathname-defaults*`、动态绑定；v1 明确不承诺。
- **不**把 transcript 变成第二份 eval-log；两者用途不同（per-session 审计 vs 全局
  时间线），但共用截断/落盘规则。

## 3. 设计

### 3.1 存储

- 目录：`(merge-pathnames "agent-eval-sessions/" (eikonal.chat:chat-state-directory))`。
- 文件：每个 session 一个 `<key-hash>.sexp`，`key-hash` 用 key 的 FNV-1a 32 位
  十六进制（与工作区锚点同一套），文件内保存原 key 做校验；`default` 用固定名
  `default.sexp`。这样 `chat:<id>` 里的 `:` 不会进文件名。
- 格式：`(:version 1 :key "chat:..." :package "..." :updated N :entries (...))`，
  一次写整份快照（transcript ≤200 条、每条已截断），写时先写临时文件再 rename。
- 权限 0600（与 eval-log 同）；写失败不破坏当前 eval（和 eval-log 一样吞掉 I/O 错，
  但在 `lisp-session` 里给 `:persisted nil`）。
- 写入时机：每次 `%eval-session-record` 之后（同一把 session 锁内，避免并发写坏）；
  以“最多每 N 次或每 M 秒”节流，避免每条 eval 都重写 200 条。先做简单版：每次写，
  量大了再加节流。

### 3.2 读回

- `find-eval-session` 懒创建时尝试读文件：key 匹配、版本认识、条目形状合法才用；
  坏文件改名 `.corrupt`（照 REPL history 的先例）并留旗标，不阻塞新会话。
- 读回的 package **只有在该包仍存在**时采用；否则留 NIL（下次用 CL-USER）。
- `eval-session-plist` 增 `:restored`（读回过）、`:persisted`（上次写成功）、
  `:transcript-count`。
- 读回**不 eval 任何 form**。

### 3.3 显式重放

工具 `lisp-session-replay`（`runtime-dev`）：

```
(lisp-session-replay (:session-id auto) :limit 20 :since N :dry-run t)
```

- 只取 `:status :ok` 的条目（失败/重置默认跳过），按**从旧到新**执行；默认最近 20 条。
- 每条 form 重新走 `platform-write-check-form` 与运行时写闸；只接受单 form 字符串，
  与 `lisp-eval` 同规则。
- 默认 `:dry-run t`？**不**：显式调用重放本身就是动作，默认执行但返回每条结果；
  dry-run 由显式参数打开。文档写清“会执行，不是预览”。
- 结果记录为普通 transcript 条目，带 `:replay-of`（原条目 time/index），并标记
  `:source :replay`；失败可停（默认停）或继续（`:continue-on-error t`，上限 20）。
- 重放**不**恢复 history；`lisp-session` 的 history 仍只记新调用。

### 3.4 socket 的 session 绑定

- 在 `handle-eval-socket-request` 的 `:eval` / `:eval-frame` / `:load-file` /
  `:compile-file` 路径上，按请求的 session 绑定 `*eval-session-id*`，让 eval-log 的
  `:session` 有值；不改变 socket 的既有 eval 行为。
- `request-package` / `note-request-session` 不变；只加绑定。

### 3.5 LRU 淘汰

- 淘汰时跳过“锁被持有”的 session（`bt:try-lock` 或先拿锁再比较）；拿不到锁就跳过，
  下一轮再说。若 `eval-session-lock` 支持 try-lock；不支持就先把 `updated` 在 eval
  开始时刷新（AS1 已做）并在淘汰时只淘汰 `updated` 早于 N 秒的。
- 文档写明：淘汰的是 session 记录，不影响已定义的对象。

### 3.6 工具面与动作空间

| 工具 | 分区 | 作用 |
|---|---|---|
| `lisp-session-replay` | `runtime-dev` | 重放本对话的成功 transcript（默认最近 20 条，停止于首个失败） |

- 计数：`runtime-read` 34 不变，`runtime-dev` 49 → **50**。
- `lisp-session` 的返回增加 restored/persisted，不新增工具。

## 4. 工作包与顺序

| 包 | 内容 | 估算 |
|---|---|---|
| SP1.1 | 文件格式、路径、0600、临时文件 rename、读回与坏文件处理 | 0.5 天 |
| SP1.2 | `lisp-session-replay`（闸/审批、dry-run、`replay-of`、上限） | 0.5 天 |
| SP1.3 | socket 绑定、LRU 淘汰加固 | 0.5 天 |
| SP1.4 | 跨进程探针 + `chat.md`/`status.md`/`AGENTS.md` | 0.5 天 |

顺序：SP1.1 → SP1.4 的最小探针（先证明“写-读-重启”）→ SP1.2 → SP1.3 → 文档。

## 5. 出口判据

- `make test` 全绿（记录实际数字）；改 UI 跑 `make smoke` 5/5。
- 探针 `dev/probes/check-session-persist.lisp`（手动，两个 SBCL 进程）覆盖：
  1. 进程 A：在 `chat:probe` 里 `(in-package :eikonal.editor.base)`、eval 一条、
     reset 一次；进程退出；
  2. 进程 B：读回同一个 key，package 仍是 `EIKONAL.EDITOR.BASE`、transcript 含
     原条目与 `:reset` 标记；
  3. `lisp-session-replay :dry-run t` 不执行（用一个会写文件的 form 验证没写）；
  4. 重放执行后，新条目带 `:replay-of`；
  5. 坏文件被改名 `.corrupt`，新 session 仍可创建；
  6. 文件权限 0600；socket 路径的 eval-log entry 有 `:session`。
- 结果写进本文 §7：改了哪些文件、跑过哪些命令、数字、遗留。

## 6. 风险与开放问题

- **敏感信息**：form/output 可能带路径、环境变量；只落本地、0600，和 eval-log 同一
  先例。是否需要按会话加密/清除，留开放问题。
- **写放大**：每次 eval 重写 200 条；先接受，量大后改 append-only + 定期压缩。
- **重放副作用**：`load`/`defclass` 可能改变 image；默认停在新进程/child 里重放，
  主 image 的显式重放要过审批（与 `lisp-eval` 同档）。
- **文件增长**：transcript 上限 200、每条 1000 字符，单文件上限约 200KB；超了按
  最近 200 条截断。
- **并发**：同一 session 串行（已有递归锁）；不同 session 并行写不同文件。
- **key 冲突**：FNV-1a 32 位可能撞；文件内保存原 key，撞了就报错并换 key，不静默
  串会话。

## 7. 结果

2026-12-01 完成。

**改了哪些文件**

- `code/gui/clim-esa/eval.lisp`：`eval-session` 增 `restored`/`persisted` 槽；
  每会话快照（`agent-eval-sessions/<key>.sexp`，版本 1，0600，临时文件 + rename）；
  懒读回与 `.corrupt` 改名；`eval-session-plist` 增 `:restored`/`:persisted`/
  `:store-path`；`eval-session-replay`（默认最近 20、dry-run、continue-on-error、
  过写闸/符号闸、`:replay-of` 标记）；LRU 改为只淘汰 idle ≥5s 的会话。
- `code/gui/clim-esa/eval-socket.lisp`：`handle-eval-socket-request` 按请求
  `:session` 绑定 `*eval-session-id*`，eval-log 的 `:session` 因此有值。
- `code/gui/clim-esa/platform-command.lisp`：`:lisp-session-replay` 分派。
- `code/chat/harness/*`：`lisp-session-replay` 工具、`:session-id` 透传、动作空间
  `runtime-dev` 52→53、live 写表（逐次审批）。
- `dev/probes/check-session-persist.lisp`：两个 SBCL 进程的跨进程探针。
- 文档：本文、`documentation/chat.md`、`documentation/status.md`、`AGENTS.md`、
  `documentation/tasks/README.md`。

**跑过哪些命令 / 数字**

- `make test`：核心检查 380，失败 0；`@@@ 加载 + 运行 6069 ms`。
- `make smoke`：5/5。
- `sbcl --non-interactive --load dev/probes/check-session-persist.lisp`：
  进程 A 3/3 + 进程 B 14/14，`@@@ SESSION-PERSIST-OK`。
- `asdf:load-system "eikonal.chat.harness"`：编译通过（无新增 warning）。
- 动作空间实测：`editor-read 11 / editor-act 15 / runtime-read 36 / runtime-dev 53`。

**实现口径**

- 快照只保存 package 与 transcript（每条已截断、最多 200），不保存定义、readtable、
  动态绑定；读回**不 eval**。
- 文件 key 用两段 FNV-1a 32 位；`default` 用固定名。文件内保存原 key，读回校验；
  key/版本不匹配时**不改名**（不是本会话的损坏），形状非法才改名 `.corrupt`。
- 每次 `%eval-session-record` 后在同一把 session 锁内重写快照；写失败吞 I/O 错，
  `lisp-session` 给 `:persisted nil`。**没有节流**（先接受写放大）。
- 重放默认执行、不是预览：只取 `:status :ok` 且非 `:source :replay` 的条目，
  从旧到新，默认最近 20；失败默认停。dry-run 只返回选中列表。
- LRU 没有可移植 try-lock，改为只淘汰 `updated` 早于 5 秒的会话；活跃 eval 在开始时
  刷新 `updated`，因此不会被摘掉。

**遗留 / 边界**

- 每次 eval 重写整份快照；量大后改 append-only + 压缩。
- 重放不恢复 history；新条目按普通 eval 记入 history。
- form/output 可能带路径/环境变量；只落本地、0600，未做加密/按会话清除。
- key 哈希碰撞不是零概率；文件内 key 校验会拒绝串会话，但没有自动换 key 的 UI。
- 探针用 `:eval-live` 走 socket 处理函数验证 `:session` 绑定，没有真的开 TCP socket。

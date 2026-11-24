# ER1 · 错误恢复：边界 restart、去掉手写行号、收 ignore-errors

> 状态：completed（2026-11-24；已归档为
> [../archive/2026-11-ER1-error-recovery.md](../archive/2026-11-ER1-error-recovery.md)）。
> 依赖：EF1 的页面加载器（已归档；`:load-provider` / `:open-with-foreign` 是第一个
> restart 样板）。
> 规则：只改本文件「所有权」列出的文件；一次只开这一个窗口。

## 0. 目标

错误在边界可恢复，而不是在深处被吞掉：

1. 每个边界都有**可枚举**的 restart（关键字命名，命令边界能收进 `recoveries`）。
2. 只读查询里的 `ignore-errors` 换成「捕获 + 至少记一次」（`with-noted-errors`），
   teardown 可以保留 `ignore-errors`。
3. 去掉 `with-noted-errors ("函数:行")` 的手写行号，改用 `(definition-source)`。
4. 一条真实失败路径的 `command-outcome` 带 `:recoveries`，agent 侧能读到并重调。

## 1. 出口判据

- 全仓 `ignore-errors` 数量减半（2026-11-24 基线 382；目标 ≤ 191）。
- 五个边界各有 restart：
  - 文件保存冲突（`files.lisp`，已有 `:overwrite` / `:save-as` / `:cancel`）；
  - 包安装（`package/registry-load.lisp`，已有 `:skip`）；
  - 聊天回合（`chat/turn.lisp`，新增 `:retry-turn` / `:abandon-turn`）；
  - eval（`gui/clim-esa/eval*.lisp`，新增 `:eval-in-child` / `:abort-eval`）；
  - `session-edit`（`base/document-session.lisp`，已有 `:allow-once`，补 `:abort-edit`）。
- 全仓没有 `"函数:行"` 形式的 `with-noted-errors` 字面量。
- `command-outcome` 在一个真实命令失败上填满 `:recoveries`；`execute-command` 带
  `:recovery` 重调能成功，并由审计断言。

## 2. 落点

- `code/gui/clim-esa/base/query-errors.lisp`：`with-noted-errors` 接受可选 context，
  缺省用 `definition-source`；出错位置用 `source-location-string` 格式化。
- `code/gui/clim-esa/**/*.lisp`：把非 teardown 的 `ignore-errors` 换成
  `with-noted-errors`；`with-noted-errors ("…")` 全部改成 `with-noted-errors ()`。
- `code/chat/turn.lisp`、`code/gui/clim-esa/eval*.lisp`、`code/base/document-session.lisp`：
  补关键词 restart。
- `dev/audits/check-command-recovery.lisp`：命令边界 `recoveries` 的审计。

## 3. 文件所有权

- `code/base/conditions.lisp`、`code/base/document-session.lisp`
- `code/gui/clim-esa/base/query-errors.lisp`、`code/gui/clim-esa/**/*.lisp`
- `code/chat/turn.lisp`、`code/chat/*`（只动回合边界）
- `code/package/registry-load.lisp`
- `dev/audits/check-command-recovery.lisp`

## 4. 结果

### 4.1 改了哪些文件

- `code/gui/clim-esa/base/query-errors.lisp`：`with-noted-errors` 接受可选 context，
  缺省用 `(base:definition-source)`；`noted-error-context-string` 把源码位置格式化成
  去重键，不再手写 `"函数:行"`。
- `code/gui/clim-esa/**/*.lisp`（38 个文件）：324 处 `with-noted-errors ("…")` 改成
  `with-noted-errors ()`；280 处非 teardown 的 `ignore-errors` 改成
  `with-noted-errors`。
- `code/chat/turn.lisp`、`code/chat/packages.lisp`：新增 `chat-turn-busy` 条件；
  `chat-send` 在会话已 :RUNNING 时提供 `:retry-turn` / `:abandon-turn`。
- `code/gui/clim-esa/eval.lisp`：`eval-form` 边界提供 `:eval-in-child` / `:abort-eval`；
  失败结果仍把边界 restart 收进 `eval-result-restarts`。
- `code/base/document-session-edit.lisp`：`session-edit` 在能力/只读检查外提供
  `:abort-edit`，与已有的 `:allow-once` 并列。
- `dev/audits/check-command-recovery.lisp`（新）、`dev/audits/README.md`：命令边界
  `recoveries` 与五个边界 restart 的审计。

### 4.2 跑过哪些命令/探针

- `sbcl --non-interactive --load dev/audits/check-command-recovery.lisp` → 17/17。
- `dev/check-all.sh --full` → `CHECK-ALL-OK`（8 条核心全绿）。
- `make docs` → 文档链接与退役术语检查绿。
- 静态计数：`ignore-errors` 382 → 103；`with-noted-errors ("…")` 324 → 0；
  `restart-case` 6 → 10。

### 4.3 数字与遗留

- 四个出口判据全部满足：`ignore-errors` 已减半；五个边界各有可枚举 restart；
  全仓无 `"函数:行"` 字面量；`command-outcome` 在真实 `file-save-conflict` 上填满
  `:recoveries`，审计按 agent 的线格式读取并重调成功。
- 剩余 103 处 `ignore-errors` 集中在 base / chat / package / theme / rich-text，
  大多是 teardown 或没有可报位置的底层设施；ER1 只要求减半，未逐条改完。
- `chat-turn-busy` 没有 handler 时仍按旧行为返回 NIL（GUI 据此保留输入框文字），
  restart 只在命令/agent 侧主动选择时触发。
- `eval-form` 的 `:eval-in-child` 是边界恢复项，不会自动切换线程；agent 仍按
  `eval-result` 的 `:restarts` 字段决定是否重调。
- 没有新增门禁；`check-command-recovery` 是手动审计。

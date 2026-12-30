# 用户可见错误契约

> 状态：current；最后核对：2026-12-30。契约与六个已知面已落地；error inbox 已把
> noted/user 两张表合成一页，状态栏只显示用户可见错误数且可点开，`M-x copy-error-inbox` /
> `copy-user-error` 可复制；按 category 过滤 UI 还没做。本文只定义“用户看到什么”。

## 1. 形状

每个用户可见错误有六个字段，代码在 `code/base/user-error.lisp`：

| 字段 | 规则 |
| --- | --- |
| `id` | 稳定关键字，如 `:chat/save`；帮助/错误目录按它查 |
| `summary` | **第一行**中文摘要，不出现 raw condition / Lisp 符号 / OS 原文 |
| `detail` | 第二行，可含原始 condition，供复制进 debug-report |
| `action` | 一个主动作：retry / dismiss / copy / open inbox |
| `time` | universal time；inbox 有界 50 条 |
| `category` | `:optional` / `:bug` / `:unknown`；过滤 UI 还没做 |

`present-user-error` 记录到进程内 inbox，并（在 GUI 里）通过 `display-message` 显示；
headless 时只记录，不报错。`user-error-plist` 是工具/帮助消费的稳定形状。

## 2. 已知面

| id | 第一行 | 接入点 |
| --- | --- | --- |
| `:chat/save` | 聊天记录没能保存 | `code/chat/store.lisp` 落盘失败（经 frame hook 显示） |
| `:autosave` | 自动保存失败 | `code/gui/clim-esa/autosave.lisp` |
| `:package/load` | 扩展包没能加载 | `code/gui/clim-esa/gui-commands.lisp` 的 `run-package-startup`：包启动/自动加载失败在启动边界记录一次 |
| `:theme/load` | 主题没能加载 | `code/gui/clim-esa/theme.lisp` |
| `:eval` | 这段代码没有跑完 | `code/gui/clim-esa/eval-results.lisp` 的 failed result |
| `:image/load` | 图片资源没能加载 | `code/gui/clim-esa/chat/chat-whale-apng.lisp` 解码/资源失败 |

`:package/load` 只在启动边界记录：`package-auto-load` 的失败冒到
`run-package-startup` 的 `handler-case` 后，调 `present-user-error :package/load`
（不再调 `note-error-once`），所以同一次失败在合并内部/用户两张表的 error inbox 里
只有一条。直接调用 `package-auto-load` 的编程入口不呈现用户错误。

## 3. 错误收件箱与剩余项

- `M-x show-error-inbox`（状态栏用户错误数可点）打开 `(:error-inbox)` 帮助页：
  `help-render-error-inbox` 把 `eikonal.conditions:error-inbox` 与 `user-error-inbox`
  合成一张表，逐条显示 id/摘要/详情/动作/分类/时间；`M-x copy-error-inbox` 复制整页
  形状文本，`M-x copy-user-error` 复制单条，`M-x user-error-drill` 给六个 seed 手工演练。
- 状态栏不显示内部 `WITH-NOTED-ERRORS` 记录：那类错误仍进 `eikonal.conditions:error-inbox`
  与 `debug-report`，但用户 2026-12-28 要求「与用户无关就不再显示」，所以底栏只数
  `present-user-error` 的用户可见错误。
- 还没做：按 category 过滤 UI。error inbox 的复制走 M-x 命令，不是每行按钮；没有
  逐条「debug-report」按钮。
- 六个 seed 场景有契约层探针（`check-user-errors`）；headless 真站点探针
  （`dev/probes/check-user-error-sites.lisp`）驱动已接入的站点，包加载失败走
  `run-package-startup` 生产路径并断言只记录一条 `:package/load`。还没有逐个在真窗口里
  制造失败并点按钮。

## 4. 开发期条件（不进用户错误面）

以下条件只在 strict / 开发路径出现，属于 `eikonal-bug`，不写进用户错误面，也不进
`present-user-error`：`thread-ownership-error`（strict 下把 document 事务上下文带到别的
线程编辑；报告含操作名、context 创建线程、当前线程）与 `document-commit-error`
（`COMMIT-ON-ERROR` 路径上提交自己失败；`:original` 与 `:commit-error` 各一行）。两者由
`*STRICT-DOCUMENT-TRANSACTIONS*` / 显式 `COMMIT-ON-ERROR` 触发；默认路径不产生。非 strict
的跨线程编辑只 `warn` 一次，不进错误面。

# 用户可见错误契约（T4）

> 状态：T4 第一批（2026-12-07）。契约与六个已知面已落地；error inbox 的
> 可点击/复制 UI 与按 S1 category 过滤还没做。S1 分类见
> [2026-12-archive-batch3.tar.gz](archive/2026-12-archive-batch3.tar.gz) 里的
> `2026-12-S-review-plan.md`，本文只定义“用户看到什么”。

## 1. 形状

每个用户可见错误有四个字段，代码在 `code/base/user-error.lisp`：

| 字段 | 规则 |
| --- | --- |
| `id` | 稳定关键字，如 `:chat/save`；帮助/错误目录按它查 |
| `summary` | **第一行**中文摘要，不出现 raw condition / Lisp 符号 / OS 原文 |
| `detail` | 第二行，可含原始 condition，供复制进 debug-report |
| `action` | 一个主动作：retry / dismiss / copy / open inbox |
| `time` | universal time；inbox 有界 50 条 |

`present-user-error` 记录到进程内 inbox，并（在 GUI 里）通过
`display-message` 显示；headless 时只记录，不报错。`user-error-plist` 是
工具/帮助消费的稳定形状。

## 2. 六个已知面

| id | 第一行 | 接入点 |
| --- | --- | --- |
| `:chat/save` | 聊天记录没能保存 | `code/chat/store.lisp` 落盘失败（经 frame hook 显示） |
| `:autosave` | 自动保存失败 | `code/gui/clim-esa/autosave.lisp` |
| `:package/load` | 扩展包没能加载 | `code/package/auto-load.lisp` |
| `:theme/load` | 主题没能加载 | `code/gui/clim-esa/theme.lisp` |
| `:eval` | 这段代码没有跑完 | `code/gui/clim-esa/eval-results.lisp` 的 failed result |
| `:image/load` | 图片资源没能加载 | `code/gui/clim-esa/chat/chat-whale-apng.lisp` 解码/资源失败 |

## 3. 还没做

- error inbox 面板（`M-x`/状态栏“错误 N”）还没有把 `user-error-inbox` 与
  `eikonal.conditions:error-inbox` 合成一张表，也没有 copy/debug-report 按钮。
- 没有按 S1 的 `:optional/:bug/:unknown` 过滤 UI；分类结果仍只在
  `dev/error-sites.sexp` 与轨迹收尾报告里。
- 六个 seed 失败场景只有契约层探针（`check-user-errors`），没有逐个在真窗口
  里制造失败并点按钮。

## 4. 开发期条件（不进用户错误面）

下面两个条件只在 strict / 开发路径出现，属于 `eikonal-bug`，不写进用户错误面，
也不进 `present-user-error`：

| 条件 | 何时 | 报告里有什么 |
| --- | --- | --- |
| `thread-ownership-error` | strict 下把 document 事务上下文带到别的线程编辑 | 操作名、context 创建线程、当前线程 |
| `document-commit-error` | `COMMIT-ON-ERROR` 路径上提交自己失败 | `:original`（命令的原始条件）与 `:commit-error`（提交条件）各一行 |

两者都由 `*STRICT-DOCUMENT-TRANSACTIONS*` / 显式 `COMMIT-ON-ERROR` 触发；默认路径
不产生它们。非 strict 的跨线程编辑只 `warn` 一次，不进错误面。

# SBCL 扩展边界清单

> 状态：current；由 `dev/tools/sbcl-boundary-inventory.py --write` 生成。
> 这是实现相关面的清单，不是门禁；数字是当前源码的粗计。

文件数：56；`sb-*` 包引用：281；`#+sbcl` 条件：11。

## 包引用分布

| 包 | 引用数 |
| :--- | ---: |
| `sb-thread` | 100 |
| `sb-mop` | 42 |
| `sb-posix` | 37 |
| `sb-ext` | 36 |
| `sb-introspect` | 22 |
| `sb-di` | 10 |
| `sb-bsd-sockets` | 9 |
| `sb-debug` | 8 |
| `sb-int` | 4 |
| `sb-c` | 4 |
| `sb-gray` | 4 |
| `sb-unicode` | 2 |
| `sb-kernel` | 1 |
| `sb-sys` | 1 |
| `sb-unix` | 1 |

## 文件清单

| 文件 | sb-* 包 | 引用 | `#+sbcl` |
| :--- | :--- | ---: | ---: |
| `code/gui/clim-esa/platform-runtime.lisp` | `sb-introspect`, `sb-kernel`, `sb-mop` | 39 | 0 |
| `code/gui/clim-esa/code-cell-commands.lisp` | `sb-ext`, `sb-gray`, `sb-thread` | 30 | 0 |
| `code/gui/clim-esa/eval-child.lisp` | `sb-ext`, `sb-posix` | 20 | 0 |
| `code/gui/clim-esa/eval.lisp` | `sb-ext`, `sb-posix`, `sb-thread` | 20 | 0 |
| `code/gui/clim-esa/platform-self.lisp` | `sb-thread` | 14 | 0 |
| `code/gui/clim-esa/eval-socket-server.lisp` | `sb-bsd-sockets`, `sb-ext`, `sb-int`, `sb-posix` | 13 | 0 |
| `code/gui/clim-esa/chooser-pane.lisp` | `sb-thread` | 12 | 0 |
| `code/gui/clim-esa/eval-backtrace.lisp` | `sb-di` | 10 | 3 |
| `code/gui/clim-esa/image-transaction.lisp` | `sb-thread` | 9 | 0 |
| `code/gui/clim-esa/dired-ops.lisp` | `sb-posix` | 8 | 0 |
| `code/gui/clim-esa/gui-layout.lisp` | `sb-thread` | 7 | 0 |
| `code/conditions/error-policy.lisp` | `sb-c`, `sb-debug`, `sb-thread` | 6 | 2 |
| `code/gui/clim-esa/eval-agent.lisp` | `sb-introspect` | 6 | 0 |
| `code/base/user-error.lisp` | `sb-thread` | 4 | 0 |
| `code/file-io/file-io-write.lisp` | `sb-posix` | 4 | 0 |
| `code/gui/clim-esa/base/global-command-table.lisp` | `sb-posix` | 4 | 2 |
| `code/gui/clim-esa/gui-events.lisp` | `sb-debug`, `sb-thread` | 4 | 0 |
| `code/gui/clim-esa/help-render.lisp` | `sb-introspect` | 4 | 2 |
| `code/chat/harness/harness-tool-registration-platform.lisp` | `sb-ext`, `sb-posix` | 3 | 0 |
| `code/chat/tests/store-test.lisp` | `sb-posix` | 3 | 0 |
| `code/chat/watchdog.lisp` | `sb-debug`, `sb-ext` | 3 | 1 |
| `code/document/transaction.lisp` | `sb-debug`, `sb-thread` | 3 | 0 |
| `code/gui/clim-esa/document-surface-paint.lisp` | `sb-thread` | 3 | 0 |
| `code/gui/clim-esa/gui-resources.lisp` | `sb-ext`, `sb-thread` | 3 | 0 |
| `code/gui/clim-esa/help-topics.lisp` | `sb-mop` | 3 | 0 |
| `code/selfmod/definition.lisp` | `sb-mop` | 3 | 0 |
| `code/api/surface.lisp` | `sb-int` | 2 | 0 |
| `code/base/document-session.lisp` | `sb-thread` | 2 | 0 |
| `code/base/registry-state.lisp` | `sb-mop` | 2 | 0 |
| `code/chat/store-dirty.lisp` | `sb-posix` | 2 | 0 |
| `code/chat/store.lisp` | `sb-posix` | 2 | 0 |
| `code/document/test/protocol.lisp` | `sb-thread` | 2 | 0 |
| `code/gui/clim-esa/autosave.lisp` | `sb-posix` | 2 | 0 |
| `code/gui/clim-esa/base/word-boundary.lisp` | `sb-unicode` | 2 | 0 |
| `code/gui/clim-esa/debug-report.lisp` | `sb-mop` | 2 | 0 |
| `code/gui/clim-esa/files.lisp` | `sb-posix` | 2 | 0 |
| `code/gui/clim-esa/inspector.lisp` | `sb-mop` | 2 | 0 |
| `code/gui/clim-esa/restart-lifecycle.lisp` | `sb-sys`, `sb-unix` | 2 | 0 |
| `code/math/tests/check-math-constructors.lisp` | `sb-mop` | 2 | 0 |
| `code/mode/source.lisp` | `sb-c` | 2 | 0 |
| `code/chat/harness/harness-document-context.lisp` | `sb-ext` | 1 | 0 |
| `code/chat/harness/harness-runtime-snapshot.lisp` | `sb-ext` | 1 | 0 |
| `code/chat/turn.lisp` | `sb-debug` | 1 | 0 |
| `code/document/invariants.lisp` | `sb-ext` | 1 | 0 |
| `code/eikon/tests/check-eikon-bibliography.lisp` | `sb-ext` | 1 | 0 |
| `code/eikon/tests/check-eikon-surface.lisp` | `sb-ext` | 1 | 0 |
| `code/gui/clim-esa/command-outcome.lisp` | `sb-debug` | 1 | 0 |
| `code/gui/clim-esa/eval-diagnostics.lisp` | `sb-int` | 1 | 0 |
| `code/gui/clim-esa/eval-log.lisp` | `sb-posix` | 1 | 0 |
| `code/gui/clim-esa/eval-socket.lisp` | `sb-posix` | 1 | 0 |
| `code/gui/clim-esa/open-anything.lisp` | `sb-thread` | 1 | 0 |
| `code/gui/clim-esa/platform-ui.lisp` | `sb-posix` | 1 | 0 |
| `code/gui/clim-esa/platform-write.lisp` | `sb-mop` | 1 | 0 |
| `code/markdown/tools/normalize-markdown.lisp` | `sb-ext` | 1 | 0 |
| `code/math/tests/check-formula-cell-invariant.lisp` | `sb-mop` | 1 | 0 |
| `code/project/index.lisp` | - | 0 | 1 |

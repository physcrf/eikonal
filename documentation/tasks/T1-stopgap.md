# T1 止血与基线（P0）

> 任务号：T1；阶段：P0；依赖：无；估计：1 轮；波次：W0（必须先合入）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P0 与 §2 的实测。
> 本任务只做止血与基建，不改架构；它是后续所有窗口的性能基准与并行前提。

## 目标

1. 修三个已确认的缺陷（崩溃、缓存错位、每次按键 O(N²)）。
2. 建性能基准脚本，把数字入库，后续任务用它做"不退化"门禁。
3. 让多个窗口能并行构建：`dev/bootstrap.lisp` 支持 `EIKONAL_FASL_DIR`。
4. （若尚未有别的窗口在做）主聊天 surface 的止血修复。

## 前置条件

- `git status` 干净，或未提交改动都属于别的窗口且已声明。
- 读过 [document-first-plan.md](../document-first-plan.md) §2 与 §4 P0。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/base/document-layout.lisp`
- `code/gui/clim-esa/document-surface.lisp`（只改版面缓存相关函数与 pane 槽）
- `code/gui/clim-esa/view/fundamental/view.lisp`（只改 `invalidate-layout-tops`）
- `code/gui/clim-esa/chat/chat.lisp`（只做 P0-5 主聊天 surface 止血；若已有窗口在做，
  跳过并在「结果」里说明，不要重复改）
- `dev/bench/layout-bench.lisp`（新建）
- `dev/bench/baseline-2026-10-28.sexp`（新建，基线数字）
- `dev/bootstrap.lisp`（只加 `EIKONAL_FASL_DIR`）
- `dev/audits/check-document-layout.lisp`、`dev/audits/check-layout-cache.lisp`（补案例）

## 只读（不要改）

`code/base/document-adapter.lisp`、`cluffer/`、`typesetting/`、`documentation/` 下除本
任务文件外的所有文档、`dev/check-all.sh`（新审计由集成者登记）。

## 步骤

### 1. 只读 surface 点击崩溃

`document-layout-link-at` 把 `render-context` 结构体当 plist 用：

```lisp
(:text (getf (document-layout-box-context box) :link))
```

只读 surface（帮助、document 窗口、聊天）上点击任何文本都会抛
`malformed property list`。改成 `(render-context-link (document-layout-box-context box))`。

在 `check-document-layout.lisp` 加两条：带 `:link` 属性的 text-run、无链接的 text-run，
在只读 session 下点击都返回链接或 NIL，且不报错。

### 2. 版面缓存键

`document-surface-layout` 只比较 revision / 宽度 / 注解数。会话刷新会换一个 revision
仍是 0 的新 document，于是命中旧版面：命中测试与滚动高度按旧几何。

给 `document-surface-pane` 加一个 `layout-document` 槽，命中条件加 `(eq document
slot)`；`document-surface-invalidate-layout` 一并清掉它。补一条回归：两个 revision=0、
宽度与注解数相同但内容不同的 document，第二次必须重排。

### 3. 每次按键 O(N²)

`invalidate-layout-tops` 每次调用都 `maphash` 整个 `metric-table` 清理陈旧行，而
`live` 是缓冲区行数、正常情况一条都删不掉。它被每次 prefix 移动调用（
`push-to-prefix` / `pop-from-prefix`），于是 N 行文件的每次按键是 O(N²)。

修法：只有缓冲区变短（低于上次见过的行数）时才扫表；否则跳过。用一个 `metric-live`
槽（或 record 上的弱表）存上次的缓冲区行数。

预期（审查实测）：20000 行键入 2732 ms → 约 31 ms；5000 行 175 ms → 约 10 ms；
1000 行 9 ms → 约 1.3 ms。把这三个数写进基准。

### 4. 基准脚本

`dev/bench/layout-bench.lisp`：在 `eikonal.clim.raster-image` 的流上建真实 buffer/view，
至少覆盖：

- 20000 / 5000 / 1000 行文件里在行 0 键入一个字符（scavenge + `layout-height`）；
- 5000 行底部 → 顶部的 `adjust-for-rendering`；
- 120 条聊天消息的 `layout-document` 与 `draw-document` 一帧；
- 1000 行文档、每行 3 条注解的 `layout-document`；
- 打开 2000 行文件的首次 `layout-height`。

输出机器可读行（例如 `@@@ BENCH <名字> <毫秒>`），并写一份
`baseline-2026-10-28.sexp` 存数字。不要写死机器相关的绝对阈值；后续任务比较同机数字。

### 5. 并行构建

`dev/bootstrap.lisp` 里 `*fasl*` 改为：

```lisp
(defparameter *fasl*
  (if (uiop:getenv "EIKONAL_FASL_DIR")
      (uiop:ensure-directory-pathname (uiop:getenv "EIKONAL_FASL_DIR"))
      (merge-pathnames "_eikonal-fasl/" *checkout*)))
```

验证 `EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t1 EIKONAL_RUN=0 ./run.sh` 能从头构建，且
`/tmp/eikonal-fasl-t1` 里有产物。把用法写进「结果」，由集成者转写进 `dev/README.md`。

### 6. 主聊天 surface 止血（已先落地一半）

2026-10-28 的提交 `b98704d` 已经把 `*chat-transcript-surface-enabled*` 默认设为 NIL：
自动切换先关，旧自绘窗格继续用（跟底、折叠都在）。**本任务不重复改这段**。

完整的修复（viewport 里换孩子、`compose-space`/`resize-sheet` 钉尺寸、首次与新消息
跟底、再重新默认打开）移到 **T5c**：它专门修聊天 surface 的绘制与滚动路径，放在那里
不会和 T1 的止血/基准抢同一段代码。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t1 make check

# 专项（在 dev/audits 下）
sbcl --non-interactive --load check-document-layout.lisp   # @@@ DOCUMENT-LAYOUT-OK
sbcl --non-interactive --load check-layout-cache.lisp      # @@@ ...
sbcl --non-interactive --load check-document-surface.lisp  # 若环境允许，SDL offscreen

# 基准
sbcl --non-interactive --load dev/bench/layout-bench.lisp
```

退出条件：三个修复 + 基准 + `EIKONAL_FASL_DIR` 合并；专项审计通过；基准数字入库；
`make check` 全绿。主聊天 surface 保持开关默认 NIL，完整修复由 T5c 接手。

## 交付物

- 上述代码修复与回归审计；
- `dev/bench/layout-bench.lisp` + `baseline-2026-10-28.sexp`；
- `EIKONAL_FASL_DIR` 支持；
- 本文件「结果」一节。

## 已知坑

- `document-layout-box-context` 未导出（`::`），修 link-at 时不要顺手改导出面。
- `invalidate-layout-tops` 同时清 `painted-heights`，那部分是按 `from` 扫的、条目很少，
  不要一起改掉。
- 缓存键加文档身份后，聊天每次流式会整篇重排——这是**正确但慢**的过渡态，T3 用文档
  视图与节点缓存解决；T1 只负责正确性，不要试图在这里做增量。
- 主聊天 surface 的修复会与别的窗口冲突；动手前先在「结果」里写明范围。

## 结果

> 完成后由本窗口填写：改了哪些文件、跑过的命令与数字、遗留/阻塞、给 T3/T5a 的建议。

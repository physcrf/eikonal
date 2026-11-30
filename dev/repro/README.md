# dev/repro — 每个 bug 的最小复现

GT1（2026-11-30）拆掉批处理门禁后，修 bug 的入口从「加一条审计」改成「先留一个能红的
最小脚本」；LD1（2026-11-30）加了场景 DSL 与 runner。规则不变：

1. 修之前把复现写成 `dev/repro/<日期>-<短名>.lisp`，跑一次确认它红；
2. 修完再跑，确认它绿；脚本留在仓库里，`git log` 与后来的读者都能顺着它回到现场；
3. 能收敛成长期断言的，再挑 `dev/checks/` 里最接近的一条加 `check`；不要为一个 bug
   新建一个门禁。

## 新场景（LD1 起）

用 `scenario.lisp` 的 DSL，无窗口、无锁、in-process：

```lisp
;;; 2026-11-30-undo-after-insert.lisp
;;; 现象：插入后撤销不还原正文；期望 ""，实际 "abc"；修复后通过。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))

(eikonal.repro:with-editor-scenario (:name "undo-after-insert")
  (eikonal.repro:insert "abc")
  (eikonal.repro:undo)
  (eikonal.repro:assert-document-text "")
  (eikonal.repro:assert-undo-depth 0))
```

可用操作：`insert` / `delete` / `undo` / `redo` / `goto` / `select` /
`call-command`；断言：`assert-document-text` / `assert-node-count` /
`assert-undo-depth` / `assert-no-condition`；快照：`snapshot` /
`compare-snapshot`。完整清单见 `documentation/debugging.md` §5。

文件头写：**现象 / 复现 / 期望 / 修复**（`fixed-by` 可后填）。

跑法：

```sh
make repro FILE=2026-11-30-undo-after-insert   # 一个
make repro-all                                 # 全部日期命名的场景
```

失败时 runner 打印 `@@@ 失败 [文件名] 检查名` 并非零退出。场景不是门禁：
`make test` 不跑它们。

## 旧独立脚本

`edit-context.lisp` / `transaction-nesting.lisp` 是 GT1 的独立脚本：自己 load
bootstrap、自己 `uiop:quit`，不进 runner。保留为历史现场，仍可单跑：

```sh
sbcl --non-interactive --load dev/repro/edit-context.lisp
```

新 bug 不要再写成这种形式；用上面的 DSL，runner 才能汇总 `make repro-all`。
需要窗口栈的场景自己设 `SDL_VIDEODRIVER=offscreen` 与 `EIKONAL_AUTOSAVE=0`。

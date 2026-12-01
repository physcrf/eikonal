# dev/agent-eval — 工具面任务级评测（AE1）

这不是 `make test` 的一部分，也不阻断日常提交：它是**手动/按需**的 tool-level
suite，用离屏 frame 调 agent 工具真正走的 `PLATFORM-QUERY` op，断言任务是否做成。

```sh
make agent-eval
# 或
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/agent-eval/run.lisp
```

- 一个 offscreen frame；`EIKONAL_AGENT_RUNTIME_WRITE=1`、`EIKONAL_EVAL_LOG=0`、
  `EIKONAL_CORE=0`、独立的 `EIKONAL_STATE_DIR`。
- 任务按组：`query` / `edit` / `recovery` / `session` / `image`，覆盖查询、整块替换、
  失败 restart、会话 package/transcript、checkpoint 与 child replay。
- 断言的是工具面结果（状态、字段、缓冲区文本、磁盘字节、revision、undo、transcript、
  权限/文件形状），不比对完整 plist，也不锁实现细节。
- 每次运行打印 `@@@ 通过/失败 <task> [group] calls=N ms=M`；失败退出码非 0。
- 没有 model 数据：不调用模型，不给 success@1 之类的假数字；最后的「对比」只给
  tool-level 的调用次数/耗时（source replace vs `editor-edit` replace_text）。

任务定义在 `tasks/*.lisp`，DSL 是 `eikonal.agent-eval:make-task` 的 plist；
失败时先看 `@@@ 失败` 行，再单独跑探针或 `dev/repl.sh` 取现场。

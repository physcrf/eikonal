# Agent eval：工具级 AE1 与模型级 EM1

> 手动评测，不进 `make test`。AE1 量工具面；EM1 量真实模型在 eikonal 自开发任务上的
> 行为。两套分开跑，不混在一起。

## AE1（工具级，36 项）

```sh
make agent-eval
# 或
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
  --load dev/agent-eval/run.lisp
```

离屏 frame，不联网、不调模型；调用与 agent 工具相同的 `PLATFORM-QUERY` 操作并断言
结果。任务在 `dev/agent-eval/suite.lisp` / `tasks/`，没有 model 数据。

## EM1（模型级自开发 suite）

```sh
make agent-eval-model          # python3 dev/agent-eval/bugfix/run.py --all
make agent-eval-preflight      # 只检查 fixture 前置（父提交红 / HEAD·working tree 绿 / 答案）
make agent-eval-model-nightly  # 固定 fixture 集（不含耗时的 document 六个）走真实模型
```

需要 `DEEPSEEK_API_KEY`（环境或 `~/.eikonal.d/config.lisp`）；key 只传给子进程，不写结果。
每个 fixture 一个 disposable workspace，`run-turn.lisp` 启一个离屏 eikonal frame，经真实
chat backend 发 prompt，记录工具调用、工具错误、步骤、tokens、墙钟与答案；runner 再跑
fixture 的 `check.sh`。结果 JSON 在 `.scratch/em1/results-*.json`（未入库）。

### Fixture

- 目录：`dev/agent-eval/bugfix/fixtures/<id>/`（control、repo 回归、restart）与
  `dev/agent-eval/document/<id>/`（document 模式）。
- `meta.json`：`id`、`mode`（`repair` / `document`）、`check`、可选 `page`、
  `answer_contains`、`timeout`、`kind`、`note`。
- `prompt.txt`（单回合）；要跨 image 重启时用 `turns.json`（JSON 字符串数组，每个
  元素在**新的 image** 里跑，`EM1_RESUME=1` 续同一条 chat session）。
- `check.sh`：成功退出 0 即通过；可用 `check_args` 的 `{result}` 传结果 JSON。
- repo 回归：`requires_repo: true` + `base_commit` + `probe`，`probe.lisp` 是探针正文。
  runner 在 `base_commit` 建 git worktree、把探针拷到 `probe` 路径；check 在 worktree
  里跑探针。preflight 断言 base 红；当前 checkout 带未发布修改时同时记录 pristine HEAD
  与 working tree 两个 green 参考（`head_green` / `current_green`）。
- 可选断言：`require_probe_ran`（模型的工具调用参数里必须出现探针名）、
  `require_tool_error`（这一回合必须真的记到工具错误）。

已覆盖：control-add / control-edit / control-answer（基础修复、只读回答），
probe-recovery（run-probe 失败恢复），tool-error-recover（工具错误后恢复），
restart-resume（每轮新 image + 续会话），real-caret-blank-width（真实 caret 回归 worktree：父提交 2a31c307 红，当前工作树绿），real-editor-act-schema（真实 editor-act 回归 worktree：父提交 c03fa56a 红，当前工作树绿），
以及 document 模式的六个 fixture（paragraph-edit、cross-block-replace、formula-append、
read-image、reorder-list、write-rewrite）。

### 指标

每行记录：`passed`、`false_fixed`（未通过却声称修好的比例）、`probe_ran`、`steps`、
`tool_errors`、`tool_count`、`tools`、`tokens`（uncached+output）与拆开的
`uncached_tokens` / `output_tokens` / `cache_read_tokens` / `cache_write_tokens` /
`total_tokens`、`elapsed_ms`、`driver_elapsed_ms`、`answer`、`run_dir`。

### 报告

```sh
python3 dev/agent-eval/bugfix/report.py \
  --results .scratch/em1/results-*.json --out .scratch/em1/report.md
```

按 fixture 汇总重复运行：通过数、false-fixed、probe 是否真的跑过、步数/tokens
（uncached+output）/cache read/墙钟中位数；只是报告，不是门禁。

### 基线

2026-12-16：14/14、false-fixed 0、probe-ran 3/3，逐 fixture 表与 control 三次重复
在 [`baseline-2026-12-16.md`](baseline-2026-12-16.md)；原始 JSON 在
`.scratch/em1/results-2026-12-16-baseline.json`（未入库）。记录模型快照与日期，
不设合并门禁。

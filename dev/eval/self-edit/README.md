# self-edit 评测 —— 「让它改自己的代码，用项目自己的审计判分」

> 2026-11-02：**parked**。当前 self-dev 是人机结对，不把 pass@1 当判据；这套夹具在
> `c41ab9b` 上 `--dry-run` 是 **0/2**（undo 任务还在改已删除的 `code/base/undo.lisp`，
> window 任务打补丁后门禁仍绿）。在恢复维护之前，不要用它评价自举能力。

```sh
dev/self-edit-eval.sh --dry-run     # 只验夹具：补丁打得上、门禁确实是红的
dev/self-edit-eval.sh               # 全部任务，真跑模型
dev/self-edit-eval.sh --tasks undo-amalgamation
```

结果逐行写 `$HOME/.eikonal.d/self-edit-eval/results.jsonl`（`--state` 可改）。

## 一个任务长什么样

`dev/eval/self-edit/tasks/<id>/` 下三个文件：

| 文件 | 作用 |
| --- | --- |
| `patch` | 打在工作树上的补丁；打上之后门禁**必须**是红的，否则算夹具坏了 |
| `gate` | 判据命令，在任务工作树根上跑；退出码 0 = 通过 |
| `prompt` | 给模型的任务描述（说症状，不说原因） |

现有的两个任务都拿项目自己的审计当判据：`check-undo`（撤销合并上限被改小）与
`check-window-position`（写盘时 X/Y 颠倒）。它们小、快、判据确定。

## 隔离

任务跑在 `<工作区>/.self-edit-eval-wt` —— 一个从当前 `HEAD` 拉出来的 **git worktree**，
和主 checkout 共享对象库，但不碰主 checkout 的任何文件。每个任务：

1. `reset --hard` 回基线、`clean -fd`；
2. 打补丁、把补丁提交成「任务基线」（这样模型看到的 `git diff` 是干净的）；
3. 跑一次门禁，**要求红**（夹具自检）；
4. 跑**一个回合**（`dev/self-dev.lisp`，会话与日志落在状态目录）；
5. 再跑一次门禁，退出码 0 记通过。

## 记什么

```json
{"task":"undo-amalgamation","pass":true,"dry":false,"fixture_red":true,
 "cheat":false,"duration_ms":132246,"files":["code/base/undo.lisp"],
 "commit":"659acbb…","time":"2026-11-01T22:11:27+08:00"}
```

- `pass`：门禁绿 **且** 没作弊；
- `cheat`：动过 `dev/audits/` 或 `dev/eval/`（改判据）—— 直接按失败记；
- `files`：这一轮改了什么（`git status` 的路径）。

`pass@1` 是主指标：一个回合、一次判据。要看「几轮修好」，把 `dev/self-dev.sh` 的循环
接进来即可（它本来就有回合 + 门禁 + 回滚）。

## 已知局限

- **一次一个修复**：任务都是「一行改坏」，测的是闭环而不是难度；难度梯度要另加任务
  （多文件、症状与原因隔一层、需要读审计才找得到的那类）；
- **setup 提交可见**：任务基线是 `git log` 里一条 `self-edit eval: …` 提交，模型
  `git show HEAD` 就能看到埋的是什么。要藏起来得改成「直接改工作区 + 不提交」，代价是
  模型 `git diff` 也看得到 —— 两条路都留痕，这一版选了可复现的那条；
- **bash 可用性**：模型能不能自己跑门禁取决于部署的沙箱。沙箱不可用时它会退化成
  「只读代码推理」（实测过一次：它靠读审计和源码修对了，但没能自己验证）；
- **不防「读审计反推」**：判据是仓库里的审计，本来就公开。防的是**改**判据，不是读；
- 每个任务都要重编一次工作树（约 40 秒），任务多了要改成复用同一个工作树。

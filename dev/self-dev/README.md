# self-dev — 自举循环（用 eikonal 改 eikonal）

一轮 = 一个回合 + 一道门禁 + 一代。跑法：

```sh
dev/self-dev.sh --prompt dev/self-dev/prompt.example.md --iterations 3
dev/self-dev.sh --list-generations
dev/self-dev.sh --rollback-to 3
```

## 为什么一进程一回合

结构性改动（类、命令表、宏）不能装进活 image：同一个 image 里整系统
`asdf:load-system` 会因为命令重复注册报 `COMMAND-ALREADY-PRESENT`（见
`dev/audits/check-self-hosting.lisp` 与 `documentation/platform-roadmap.md` 的 P4）。
所以每一轮起一个全新的 SBCL 进程，等于换了一代 image；会话是落盘的，下一轮按
`session-id` 续上同一段对话。**「必须重启」在这里不是绕过去的，而是循环本身。**

这不是热更新：改完的代码不会进当前进程，只有下一轮的新进程才看得见。

## 一轮里发生什么

1. `dev/self-dev.lisp` 起 standard 档的树（fs / bash / 检索 / todo / goal /
   subagent / workflow），按 `state/session-id` 续聊，跑一个回合；
2. 会话 id 一拿到就落盘（回合中途崩了，下一轮接得上）；
3. `dev/self-dev.sh` 跑门禁（默认 `make check`）；
4. **过了**：把这一轮的改动提交成**一代**，下一轮的回滚落点就是它——先前通过的轮次
   不会被后面的失败连带回滚。提交走 `git add -A`（含新文件、不含 `.gitignore` 的）：
   仓库里别人未跟踪的改动也会进这一代，所以要在干净的树上跑；
5. **没过**：先把这一轮的改动提交到旁支 `refs/self-dev/failed/<轮次>`（留档，可
   `git show` 看），再 `reset --hard` 回本轮基线，并在 `state/last-rollback` 写下
   基线——下一轮开头会告诉模型「你上一轮的改动不在了」；
6. 下一轮。

循环要求工作树干净（脏树直接拒绝），因为它会替你提交与回滚。`--allow-dirty` 可以
跳过检查，同时放弃提交与回滚；`--no-commit` 只关提交（回滚落点因此退化成循环开始
时的提交）。

「代」是 `(提交, 门禁结论)`，不是二进制快照：eikonal 没有保存的 image，进程每次都
从源码重建，所以一代就是一次通过门禁的提交。

## 状态目录

默认 `~/.eikonal.d/self-dev/<仓库名>/`：

| 文件 | 是什么 |
| --- | --- |
| `session-id` | 跨轮续聊的会话 id；删掉就是开新对话 |
| `iter-N.log` | 第 N 轮的回合输出 + 门禁输出 |
| `generations.log` | 每代一行：代号、轮次、结果、提交、基线、保留的失败尝试、时间 |
| `current` | 当前落在哪一代（提交哈希） |
| `last-rollback` | 一次性提醒：上一轮回滚到了哪个提交 |
| `dsh-home/` | harness 的会话与日志，和日常的 `~/.dsh` 隔开（`SELF_DEV_DSH_HOME` 可换） |
| `lock` | `flock`：同一个状态目录同时只允许一个循环 |

## 已验证（2026-11-01）

- 单回合：工作区里落了 `ok.txt`，`SELF-DEV-OK`，退出码 0；
- 跨进程续聊：新进程里按 id 续上，答出上一轮创建的文件名；
- 门禁通过的一轮：改动被提交成一代，`generations.log` 记「通过」；
- 门禁失败的一轮：改动进 `refs/self-dev/failed/1`，工作树回到基线，`last-rollback`
  生效，模型下一轮能看到回滚说明；
- 每轮各提交一次、基线逐轮前移；`--list-generations` 与 `--rollback-to 1` 都能用；
- 审计 `check-self-dev` 21 项全过（不调用模型，纯 dry-run 验循环）。

## 还没做

- **image 代际与文件级装载**：已在 **GUI 侧**落地（`lisp-generation` / `lisp-load-file`，
  见 `eikonal.harness/docs/platform-contract.md`），但都不属于这个循环：循环每一轮都是
  新进程（代际恒为 0），它换代的单位是 git 提交；
- **循环里的 `lisp-*` 工具**：standard 树不装 eikonal 的 `lisp-*`/`editor-*` 工具，所以
  循环里没有「装载进活 image」这条路（它本来就靠换进程）；GUI 侧的审批桥已经接上
  （见 `documentation/chat.md` §3.2），循环不需要它；
- **自改评测**：`dev/eval/` 的 Tier B 测的是自省问答，不是「改代码」。

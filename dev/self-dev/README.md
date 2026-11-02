# self-dev — 人机结对自修改循环（用 eikonal 改 eikonal）

一轮 = 一个回合 + 一道门禁。**默认不自动提交**：agent 只改工作树，门禁通过也只是
候选；人看过 diff、确认接受后，再用 `--commit` 或自己 `git commit`。

```sh
dev/self-dev.sh --prompt dev/self-dev/prompt.example.md          # 改一轮，等 review
dev/self-dev.sh --prompt ... --commit                           # 通过后自动提交成一代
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
4. **过了**：默认只把这一轮记成「通过（未提交）」，**不提交**——等人看 diff；加
   `--commit` 才会把这一轮的改动提交成**一代**，下一轮的回滚落点就是它。提交走
   `git add -A`（含新文件、不含 `.gitignore` 的），所以要在干净的树上跑；
5. **没过**：先把这一轮的改动提交到旁支 `refs/self-dev/failed/<轮次>`（留档，可
   `git show` 看），再 `reset --hard` 回本轮基线，并在 `state/last-rollback` 写下
   基线——下一轮开头会告诉模型「你上一轮的改动不在了」；
6. 不提交模式下一轮一跑；`--iterations` 大于 1 必须加 `--commit`，否则上一轮未提交的
   通过改动会被后面的失败回滚连带丢掉。

循环要求工作树干净（脏树直接拒绝），因为失败时它会 reset 与 clean。`--allow-dirty`
可以跳过检查，同时放弃提交与回滚。

「代」是 `(提交, 门禁结论)`，不是二进制快照：eikonal 没有保存的 image，进程每次都
从源码重建，所以一代就是一次通过门禁的提交；默认模式下「通过但未提交」也是一条代记录，
但它的提交字段还是基线，review 后应当自己提交或重跑 `--commit`。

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

## 已验证（2026-11-01，2026-11-02 补默认不提交）

- 单回合：工作区里落了 `ok.txt`，`SELF-DEV-OK`，退出码 0；
- 跨进程续聊：新进程里按 id 续上，答出上一轮创建的文件名；
- 门禁通过的一轮（`--commit`）：改动被提交成一代，`generations.log` 记「通过」；
- 门禁失败的一轮：改动进 `refs/self-dev/failed/1`，工作树回到基线，`last-rollback`
  生效，模型下一轮能看到回滚说明；
- 每轮各提交一次、基线逐轮前移；`--list-generations` 与 `--rollback-to 1` 都能用；
- 审计 `check-self-dev` 26 项全过（不调用模型，纯 dry-run 验循环；默认不提交——见下）。

## 还没做 / 明确不做

- **完全无人值守**：不做。人始终是 review 的终点；以后最多对包、主题、文档、测试等
  叶子模块做受限自治，核心模块永远人审。
- **自改评测（pass@1）**：暂时 parked。`dev/eval/self-edit/` 的夹具在当前 HEAD 已经
  失效（`--dry-run` 0/2：undo 任务还在改已删除的 `code/base/undo.lisp`，
  window 任务打补丁后门禁仍然是绿的），不要把它当 P4 判据，也不要继续维护。
- **image 代际与文件级装载**：已在 **GUI 侧**落地（`lisp-generation` / `lisp-load-file`，
  见 `eikonal.harness/docs/platform-contract.md`），但都不属于这个循环：循环每一轮都是
  新进程（代际恒为 0），它换代的单位是 git 提交；
- **循环里的 `lisp-*` 工具**：standard 树不装 eikonal 的 `lisp-*`/`editor-*` 工具，所以
  循环里没有「装载进活 image」这条路（它本来就靠换进程）；GUI 侧的审批桥已经接上
  （见 `documentation/chat.md` §3.2），循环不需要它。

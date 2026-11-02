# self-dev — 人机结对自修改循环（用 eikonal 改 eikonal）

一轮 = 一个回合 + 一道门禁。**不自动提交**：agent 只改工作树，门禁通过也只是候选；
人看过 diff、确认接受后自己 `git commit`。

```sh
dev/self-dev.sh --prompt dev/self-dev/prompt.example.md          # 改一轮，等 review
dev/self-dev.sh --prompt ... --dry-run                          # 不跑模型，验门禁/回滚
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
4. **过了**：**不提交**——改动留在工作树，等人看 diff、自己 `git commit`；
5. **没过**：先把这一轮的改动提交到旁支 `refs/self-dev/failed/<时间>-<pid>`（留档，
   可 `git show` 看），再 `reset --hard` 回本轮基线，并在 `state/last-rollback` 写下
   基线——下一轮开头会告诉模型「你上一轮的改动不在了」；
6. 一轮就是一轮：没有 `--iterations`、没有代、没有自动回代；下一次跑是新的一轮。

循环要求工作树干净（脏树直接拒绝），因为失败时它会 reset 与 clean。`--allow-dirty`
可以跳过检查，同时放弃回滚。

通过但未提交是常态：门禁只是候选判据，人 review 才是接受。

## 状态目录

默认 `~/.eikonal.d/self-dev/<仓库名>/`：

| 文件 | 是什么 |
| --- | --- |
| `session-id` | 跨轮续聊的会话 id；删掉就是开新对话 |
| `round-<时间>-<pid>.log` | 这一轮的回合输出 + 门禁输出 |
| `last-rollback` | 一次性提醒：上一轮门禁失败回滚到了哪个提交 |
| `dsh-home/` | harness 的会话与日志，和日常的 `~/.dsh` 隔开（`SELF_DEV_DSH_HOME` 可换） |
| `lock` | `flock`：同一个状态目录同时只允许一轮 |

## 已验证（2026-11-01，2026-11-02 收缩为一轮）

- 单回合：工作区里落了 `ok.txt`，`SELF-DEV-OK`，退出码 0；
- 跨进程续聊：新进程里按 id 续上，答出上一轮创建的文件名；
- 门禁通过：改动留在工作树，HEAD 不动，不自动提交；
- 门禁失败：改动提交到 `refs/self-dev/failed/<时间>-<pid>` 留档，工作树 reset 回基线，
  `last-rollback` 生效，模型下一轮能看到回滚说明；
- 脏树拒绝、缺 prompt 拒绝、空 gate 跳过；
- 审计 `check-self-dev` 17 项全过（不调用模型，纯 dry-run 验一轮）。

## 还没做 / 明确不做

- **完全无人值守**：不做。人始终是 review 的终点；以后最多对包、主题、文档、测试等
  叶子模块做受限自治，核心模块永远人审。
- **自改评测（pass@1）**：已删。原来的 `dev/eval/self-edit/` 夹具在 HEAD 上已经失效，
  留着只会给出假信号；等真的要做叶子模块受限自治时再按 git 历史里的真实 bug 重建。
- **image 代际与文件级装载**：已在 **GUI 侧**落地（`lisp-generation` / `lisp-load-file`，
  见 `eikonal.harness/docs/platform-contract.md`），但都不属于这个循环：循环每一轮都是
  新进程（代际恒为 0），循环本身不保存 image 代际；
- **循环里的 `lisp-*` 工具**：standard 树不装 eikonal 的 `lisp-*`/`editor-*` 工具，所以
  循环里没有「装载进活 image」这条路（它本来就靠换进程）；GUI 侧的审批桥已经接上
  （见 `documentation/chat.md` §3.2），循环不需要它。

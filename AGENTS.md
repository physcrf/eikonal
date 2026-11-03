# AGENTS.md

给在这个仓库里干活的 agent 的约定。人类向的排查手册在 `dev/README.md`，
这里只写「会浪费时间的坑」和对应的正确姿势。

## 门禁（dev/check-all.sh）

### 1. 永远不要把门禁接进 `| tail`

门禁要跑十几分钟，`./dev/check-all.sh --full 2>&1 | tail -40` 会把输出**全部
缓冲**，跑到一半一个字节都不吐。后台 job 的 `job_output` 于是只会反复返回
`(no new output) / [status: running]`——在 GUI 上和"卡死"没有区别。

2026-11-03 就是这么白等的：一个会话的 `--full` 在编译，另一个会话的
`check-all.sh` 卡在 flock 上，两边的输出都被 `| tail` 吞了，看起来像两个都挂了。

正确姿势：

```sh
# 后台起；门禁自己会把整条输出追加进 dev/.gate.log，不要接管道
./dev/check-all.sh --full

# 轮询进度（任何会话都能看）
dev/gate-status.sh              # 锁 / 进度 i/N / 日志尾巴 / 编译活跃度
tail -n 20 dev/.gate.log
```

### 2. `job_output` 的 wait 不要超过 60 秒

`job_output(wait=true, timeout_ms=600000)` 会把整个 turn 堵死 10 分钟，期间界
面上什么都不会动。用 ≤60s 轮询；等待期间先做不依赖门禁的事（读代码、写文档）。

### 3. 起门禁前先看锁

```sh
dev/gate-status.sh              # 或在脚本里：flock -n .eikonal-gate.lock true
```

锁被占就别起第二个门禁：它会阻塞等待（默认 300s，超时失败退出
`=== 等待门禁锁超时 ===`）。同一工作区里多个会话同时改 eikonal 时门禁是全局串
行的——要排队就排在人身上，不要让两个会话互相盲等。

### 4. 按改动范围选 scope

| 改动 | 命令 | 量级 |
|---|---|---|
| 日常小改 | `./dev/check-all.sh` | 结构 + 构建，几分钟 |
| 只跑相关审计 | `./dev/check-all.sh --only 'chat-*,layout-*'` | 每个审计 20–40 秒 |
| 合并 / 发版前 | `./dev/check-all.sh --full` | 全部审计（上百个），15–25 分钟 |
| 跨仓集成 | `./dev/check-all.sh --workspace` | 更久，另加载 harness 全量伞 |

`./dev/check-all.sh --list` 列出所有审计名，`--list --only 'chat-*'` 预览筛选
结果。改了聊天气泡就去跑 `chat-*`，别拿 `--full` 当"更保险"——它只是更慢。

### 5. 门禁结果怎么读

- 全绿的最后一行：`=== CHECK-ALL-OK ===`
- 有失败：`=== AUDIT-FAILURES: <名字列表> ===`
- 单个审计的完整输出：`dev/audits/_failure-<name>.log`
- 每次运行的完整日志：`dev/.gate.log`（追加，每次开头有 `=== gate start ... args:... ===`）

## 改完想立刻看到效果：热加载，不要每次重启

```sh
./dev/reload.sh up                    # 常驻镜像 + 一个 eikonal 窗口
./dev/reload.sh --changed             # 把 git status 里改过的 .lisp 都 load 进去
./dev/reload.sh <file.lisp>           # 或者只 load 一个
./dev/reload.sh down
```

- 窗口在自己的进程里跑，REPL 主线程空闲 —— 镜像忙/掉进调试器不会冻住窗口。
- 发进去之前会做括号配平检查（不配对时 reader 会把后续 form 全吞掉，看起来像卡死）。
- **只有 load 过的文件生效**：改了宏/包定义、或者改了 ASDF 依赖，还是要重启。

## 并发

- 多个会话同时改这个仓库时，同一时间只让一个会话跑门禁；别人的门禁在跑时，
  你只做不碰 `_eikonal-fasl` 的事。
- 长任务（门禁、批量重编译、批量抓图）一律后台跑 + 落日志文件，不要用管道喂
  `tail`，也不要用长 `job_output` 阻塞等待。

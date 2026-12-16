# 自举重启配方：改 harness / 桥 / 标准树之后

> 状态：current（2026-12-15，SD1.4）。适用：改动 `eikonal.harness`、标准树、编辑
> 器桥，或任何 package / 宏 / 类槽 / `.asd` 结构改动。普通函数级改动继续用
> `lisp-source {load:true}` / `run-probe` 热载，不走本文。

## 哪些不能热载

运行中的 agent 依赖这些代码；在回合中途重载会把当前 turn 自己脚下的东西换掉：

- `eikonal.harness/` 的标准树与 boot（`boot/standard-driver/`、`boot/turn/`）；
- `eikonal/code/chat/harness/`（模式 prompt、工具注册、后端、流式/轮询）；
- 编辑器桥接层（`eikonal.chat:*editor-bridge*` 相关实现）；
- package / 宏 / `.asd` / 类槽布局改动（`lisp-source` 对它们直接返回
  `:restart-required`，不要绕过）。

其余文件改完用 `run-probe` / `run-test {mode:"image"}` 验收；上面这些走重启。

## 配方

1. **checkpoint**：把假设、复现、探针名写进 bug ledger；源码侧已有每回合
   source checkpoint 和 `revert-last-turn :reload t` 回退路径。先提交或 stash
   正在进行、不想混入的工作。
2. **记下续跑锚点**：会话 id 与 workspace 目录；harness 会话的
   `backend-session` id 会随 chat store 落盘在
   `EIKONAL_STATE_DIR/chats/<workspace>/<session>.sexp`。
3. **安全退出旧 image**：让运行中的回合结束（或 `C-c C-c` 打断）；不要直接
   kill 后期待内存状态还在。
4. **重启并重新加载**：重新起 eikonal 进程（`./run.sh`，测试用离屏 child），新
   image 从源码加载改动；chat store 会把上一条会话重新登记为当前会话。
5. **resume**：在该会话里发一句「继续」，或自动路径用
   `dev/tools/restart-resume.sh` 以同一 `EIKONAL_STATE_DIR` 起 child、发续跑
   prompt（`EM1_RESUME=1`，chat backend 按 `backend-session` 续同一条 harness
   会话）。消息历史与已做的源码修改都在，不重发整条请求。
6. **probe / test**：在新 image 里跑验收探针（`run-probe`）或
   `run-test {mode:"image"}`；探针父提交红 / 新代码绿，仍按原口径留证据。

## 自动路径（child image）

```sh
# 先有状态：某个会话已经跑过一轮，state 指向它的 EIKONAL_STATE_DIR
EM1_STATE=.scratch/em1/restart/state \
EM1_WORKSPACE=.scratch/em1/restart/workspace \
dev/tools/restart-resume.sh \
  "$PWD/.scratch/em1/restart/state" \
  "$PWD/.scratch/em1/restart/workspace" \
  continuation.txt result.json
# 可选：EM1_PROBE='bash dev/probes/check-xxx.lisp' 在续跑后直接验收
```

`EM1_PROBE` 会在续跑结束后以同一 workspace 为 cwd 执行；失败则脚本非零退出。
脚本只传 key 给 child，不打印 key。实跑与 fixture 证据见
[`../dev/agent-eval/README.md`](../dev/agent-eval/README.md) 的 `restart-resume`
与 `real-caret-trap`。

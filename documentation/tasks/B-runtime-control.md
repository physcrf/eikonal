# B · 运行时安全与控制（P0）

> 状态：**design**（2026-12-03；未开工）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§B。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

HTTP 没有取消模型（[`http.lisp`](../../../eikonal.harness/native/llm-deepseek/src/http.lisp)
自认）；`agent-cancel` 只在推进点检查；`:worker` eval 可裸 `eval`；`run.sh` 默认
dev + `runtime-dev` + 免审批 `lisp-eval`；GUI 约 657 处 `with-noted-errors` 把失败
变成 stderr 一行字；当前页整份无上限注入。

## 2. 目标

停得住、退得回、看得见、炸得小。

## 3. 任务

- [ ] B1 全局 Stop：abort HTTP/SSE、关 socket、杀 subprocess 进程组、中断 eval；
      用挂起请求和 `(loop)` 各测一次。
- [ ] B2 HTTP 取消模型：transport abort hook、socket shutdown、每请求 deadline、
      超时线程必须回收。
- [ ] B3 工具超时：每次 dispatch 默认预算；每工具可声明 `timeout-ms`；超时杀
      body/进程组；并行池取消真正停子任务。
- [ ] B4 eval 硬超时：`:worker` 不裸 `eval`；watchdog / `sb-thread:interrupt`；
      `:frame` 交接超时后取消 thunk，不是只让调用方放弃。
- [ ] B5 supervisor：回合在可 kill 的线程组/子进程；崩溃不拖垮 frame；有 restart。
- [ ] B6 每回合 checkpoint + 撤回：源码改前存旧 form/文件快照；包安装/配置修改
      同一套回滚；`M-x revert-last-turn`。
- [ ] B7 权限模型收口：源码写入、shell、包安装、eval 分开授权；`lisp-eval` 默认
      child；符号闸删除或换成白名单/child 隔离。
- [ ] B8 注入防护：当前页正文标「不可信数据」；token 上限；不从页面文本自动触发
      工具；聊天上下文带 taint 标记。
- [ ] B9 错误可见：GUI 的 `with-noted-errors` 从「默认吞」改成「记到 error inbox」；
      状态栏显示降级错误数；点开有 backtrace。
- [ ] B10 仪表盘：输入延迟 p95、frame 时间、内存、fd、线程数、错误数；按需看。

## 4. 完成判据

挂起请求和死循环都能停；停完编辑器还活着；改坏能一键撤回；
错误能在 UI 里看到。

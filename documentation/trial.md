# 第一次试用

> 状态：current；最后核对：2026-12-27。目标：用 10 分钟走一遍最常用的路。发现问题
> 带「文件、按键、期望/实际」三样即可，不需要先读架构文档。

## 1. 启动

```sh
./run.sh                 # 开窗（默认 EIKONAL_RUN=1，harness 标准档）
EIKONAL_RUN=0 ./run.sh   # 只构建/加载检查，不开窗
```

启动会从源码构建；第一次较慢，之后走 `_eikonal-fasl/` 缓存。无显示器或只想确认启动
链：`timeout 45 env SDL_VIDEODRIVER=offscreen ./run.sh`；日志出现 `Window shown` 即
frame 起来了，`timeout` 退出码 124 是预期的。

## 2. 十分钟检查

1. **打开文本**：`C-x C-f` 打开 `.txt` 或 `.md`，改几行，`C-x C-s` 保存，重开确认。
2. **打开页面**：`C-x C-f` 打开 `.eikon` 页面；它按 tree document 打开，不是纯文本。
3. **标签页**：`C-M-N` 开新 scratch、`C-x b` 按标题/路径切换、`C-TAB` / `C-S-TAB`
   轮转、`C-M-W` 关闭；`C-x C-f` 总是开新标签（文件已打开则切回），`C-x C-b` 列出全部
   标签。编辑区打开时顶部就有标签条，一张标签也显示：点标签切、悬停点 `×` 关、中键关、
   点 `+` 新建；`M-x cycle-tab-bar-visibility` 可切始终显示 / 自动（≥2 张）/ 始终隐藏。
   关最后一个标签会得到新 scratch。
4. **关闭确认**：改一张标签（buffer 或 tree 页面），`C-M-W` 关闭：Cancel 留下、Discard
   丢弃、Save 先写盘再关；只读/未修改页面不问。
5. **自动保存**：改一个**有文件路径**的 `.md`/`.eikon`，等约 30 秒，再正常关闭；快照
   在 `$XDG_CACHE_HOME/eikonal/autosave/`（通常 `~/.cache/eikonal/autosave/`）。
6. **恢复**：`M-x recover-autosave`：文本快照装成 `<文件名> [autosave]` 缓冲区；tree
   快照写成 `autosave/recovered/…` sidecar，再开独立 document frame；原文件不动。

## 3. 已知边界

- `.eikon` 是可执行页面：只打开**可信来源**的文件。
- 自动保存只覆盖有文件路径的 text buffer 和 `.md`/`.eikon` tree document；无文件
  草稿不写快照。
- 没有 CI，也没有门禁；验证靠真实使用与按需探针，见 [no-gates.md](no-gates.md) 与
  ../Makefile。

## 4. 出问题怎么报

带上：哪个文件（后缀、是否 tree document）；按键序列/命令名；期望与实际；如果检查
相关，附 `make test` 的失败项与输出。日志：`make test` 输出、`dev/.restore-drill.log`；
复现脚本放 `dev/repro/`。

# 第一次试用

> 状态：current；最后核对：2026-11-16（文档对齐；流程/命令未改）。

> 目标：用 10 分钟走一遍最常用的路，看看哪里不顺手。发现问题时带上「文件、按键、
> 期望/实际」三样即可；不需要先读架构文档。

## 1. 启动

```sh
./run.sh                 # 开窗（默认 EIKONAL_RUN=1，harness 标准档）
EIKONAL_RUN=0 ./run.sh   # 只构建/加载检查，不开窗
```

启动会从源码构建；第一次较慢，之后走 `_eikonal-fasl/` 缓存。

无显示器或只想确认启动链：

```sh
timeout 45 env SDL_VIDEODRIVER=offscreen ./run.sh
```

日志里出现 `Window shown` 就说明 frame 起来了；`timeout` 的退出码 124 是预期的。

## 2. 十分钟检查

1. **打开文本**：`C-x C-f` 打开一个 `.txt` 或 `.md`，改几行，`C-s` 保存，重开确认。
2. **打开页面**：`C-x C-f` 打开 `.eikon` 页面；它按 tree document 打开，不是纯文本。
3. **关闭确认**：改一块缓冲区，`C-M-W` 关闭：
   - Cancel 应该留下、Discard 应该丢弃、Save 应该先写盘再关；
   - 只读缓冲区/未修改缓冲区不应该问。
4. **自动保存**：改一个**有文件路径**的 `.md` / `.eikon`，等约 30 秒，再正常关闭；
   快照在 `$XDG_CACHE_HOME/eikonal/autosave/`（通常是 `~/.cache/eikonal/autosave/`）。
5. **恢复**：`M-x recover-autosave`：
   - 文本快照装成 `<文件名> [autosave]` 缓冲区；
   - tree 快照写成 `autosave/recovered/…` sidecar，再开独立 document frame；
   - 原文件不动。
6. **旧 `.eik`**：打开一个 `.eik` 文件，它按纯文本打开，不解析；要恢复成页面请改名 `.eikon`。

## 3. 已知边界

- `.eikon` 是可执行页面：只打开**可信来源**的文件，信任模型与之前一致。
- 自动保存只覆盖有文件路径的 text buffer 和 `.md`/`.eikon` tree document；
  没有文件路径的草稿不写快照。
- 没有 CI；验证靠本地门禁，见 [../dev/README.md](../dev/README.md)。

## 4. 出问题怎么报

带上：

- 哪个文件（后缀、是否 tree document）；
- 按键序列 / 命令名；
- 期望与实际；
- 如果门禁相关，附 `./dev/check-all.sh --full` 的失败项，或 `make foundation-status` 输出。

日志：`dev/.gate.log`、`dev/.restore-drill.log`、`dev/audits/_failure-<name>.log`。

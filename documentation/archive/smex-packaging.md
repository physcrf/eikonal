# smex 抽包与 M-x 回落

> 状态：archive；归档于 2026-10-28。
> 归档原因：P2.4 的 smex 抽包已完成。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 状态：P2.4 已落地（2026-10-27）；本文保留设计与验收。
> 本文是 [package-split-plan.md](package-split-plan.md) 的 P2.4 子规划。

## 0. 一句话

M-x 的增强选择器（smex）已从核心 UI 抽成普通包 `eikonal.smex`；核心保留一个可用的
minibuffer 回落。装 smex 才有 fuzzy、历史排序和加高浮层，卸载后自动回到回落。

## 1. 迁移前状态

- `code/gui/clim-esa/smex.lisp` 直接定义在 `eikonal.editor.base` 包里；
- `extended-command.lisp` 直接调用 `smex-read-command`；
- `help.lisp` 调用 `smex-command-name`；
- 浮层用 CLIM 直接设 ink/text-style；
- 历史/计数落在 chat state 目录的 `smex.sexp`；
- `check-smex` 是核心审计。

## 2. 目标包（已落地）

仓库 `../eikonal.smex/`，系统名 `eikonal.smex`，包名 `eikonal.smex`：

```lisp
(:name "smex"
 :version "0.1.0"
 :api-version 5
 :kind :runtime
 :summary "M-x 增强选择器"
 :systems ("eikonal.smex")
 :entry-system "eikonal.smex"
 :requires ()
 :provides (:modes () :file-types ())
 :commands (...))
```

- ASDF 依赖 `eikonal.api`、核心 `eikonal.rich-text`、`eikonal.clim`；
- 源码：`packages.lisp`、`smex.lisp`；测试：`tests/check-smex-core.lisp`、
  `tests/check-smex-provider.lisp`；
- 现有 fuzzy/最近使用/次数排序/历史落盘/浮层/按键列/选中高亮整体迁入；
- 浮层文字统一走核心 rich-text 的 text-run / `render-node`（`:ink` /
  `:text-style` 属性）；边框、底色、光标这些 chrome 仍用 CLIM；
- 状态文件 **`~/.eikonal.d/smex.sexp`**（`EIKONAL_STATE_DIR` 非空时改用它），路径由
  API 的 `editor-state-directory` 拼出，不借用 `chat-state-directory`；
- provider 在包加载时注册、卸载时摘除；直接 `asdf:load-system` 也会接管。

清单里的命令：`smex-read-command`、`smex-reset`、`smex-save`、`smex-load`、
`smex-record-invocation`、`smex-candidates`、`smex-rank`、`smex-command-key-string`、
`smex-overlay-show`、`smex-overlay-hide`。

## 3. 核心 M-x 回落（已落地）

核心 `extended-command.lisp` 保留：

- `execute-extended-command` 命令与 M-x 键绑定；
- 命令元数据：`command-line-entries-of-table` / `command-line-names-of-table` /
  `command-name` / `find-command-by-name` / `command-key-sequences` /
  `command-key-string`；
- minibuffer 回落 `read-extended-command-fallback`：按显示名/函数名查命令、
  TAB 前缀补全（函数名）、RET 执行、Escape/C-g 取消、空查询 RET 执行最近一条；
- 运行时 provider 注册表：`extended-command-provider` /
  `register-extended-command-provider` / `unregister-extended-command-provider`；
- 共享的最近使用列表 `*extended-command-history*`（只是跨会话列表，不承载窗口状态）。

没有 smex 时：

- M-x 仍可用；没有 fuzzy、历史排序、加高浮层；
- 命令执行、参数读取、取消行为不变；
- 这是功能降级，不是报错或空白。

## 4. API v5（本窗口只落 M-x 部分）

smex 现在只通过 `eikonal.api` 的窄面工作：

- 命令元数据：`command-line-entries-of-table`、`command-line-names-of-table`、
  `command-name`、`find-command-by-name`、`command-visible-p`、
  `command-key-sequences`、`command-key-string`；
- M-x 选择器：`extended-command-provider`、`register-extended-command-provider`、
  `unregister-extended-command-provider`；
- 浮层宿主：`extended-command-overlay-parent`；
- 状态目录：`editor-state-directory`。

包不直接引用 `eikonal.editor.base::`；富文本绘制用 API 已有的
`make-text-run` / `make-render-context` / `node-metrics` / `render-node`。
`command-visible-p` 是 v4 已有的导出；其余 M-x 符号是 v5 新增。

## 5. 帮助解耦

`smex-command-name` 已移入核心（`extended-command.lisp`，同时提供更直白的
`command-name`）。`help.lisp` 改调 `command-name`，不再依赖 smex 包；命令名
规范化仍只有一份实现。

## 6. 测试

- `check-smex` 迁到 `../eikonal.smex/tests/`，并拆成 core / provider 两份，
  显式 `asdf:load-asd` 本仓系统；`make test` 每个文件独立 SBCL 进程；
- 核心新增 `dev/audits/check-extended-command-fallback.lisp`（`make audit` 跑）：
  没有 smex 时命令名/按键、TAB、RET、C-g、provider 注册/摘除；
- smex 侧覆盖：查询、fuzzy/前缀匹配、TAB、RET、C-g、持久化/坏文件恢复、
  provider 加载/摘除、卸载后核心回落、两 frame 状态独立、包 load/unload 生命周期；
- 浮层样式走 rich-text，无第二套 ink 分支。

## 7. 风险与结论

| 风险 | 缓解 |
| --- | --- |
| smex 深耦合 editor.base/浮层 | API v5 只放命令元数据/provider/浮层宿主/状态目录 |
| 抽包后 API 面过大 | 窄接口 + 可选 fallback；不暴露整个 editor |
| M-x 两套行为不一致 | provider 注册/摘除；两条路径都跑审计 |
| 历史文件路径变化 | 新路径 `~/.eikonal.d/smex.sexp`，坏文件当空历史 |

状态与能力矩阵见 [status.md](../status.md)；包测试在 `../eikonal.smex/`。

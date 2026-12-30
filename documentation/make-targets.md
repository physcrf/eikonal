# 手动 / 内部 Make 目标速查

> 状态：current；最后核对：2026-12-30。只列**不进 `make test`**、根 README 与
> [runbook.md](runbook.md) 又没有展开的手动入口；日常目标（`test`、`test-fast`、
> `smoke`、`doc-refs`、`packages`、`archive` 等）见 runbook 与 Makefile。是否补文档随
> 目标变化调整；定义与注释以 `Makefile` 为准。

## 核心 / API / 导入

| 目标 | 用途 |
| :--- | :--- |
| `api-only` | G7/E3：API 分层与导出的唯一数字出口（`dev/probes/check-api-only.py`） |
| `context-providers` | 运行 context provider 检查（`dev/checks/check-context-providers.lisp`） |
| `import-audit` | GP1.1：移动/新增 GUI 文件后查漏 import；可用 `FILE=`/`PACKAGE=` 指定 |
| `chrome-icons` | 界面 chrome 小图标的尺寸/共用数/线稿检查 |

## 焦点、光标与写点棘轮

| 目标 | 用途 |
| :--- | :--- |
| `focus-writes` / `focus-writes-check` | D5：焦点/可见性直接写点的静态审计与棘轮（只降不升） |
| `focus-port-writes` / `focus-port-writes-check` | FM1.6 前置：键盘焦点直接写点清单与棘轮 |
| `focus-rederive` / `focus-rederive-check` | FM1.6 前置：窗口二次推导清单与棘轮 |
| `cursor-writes` / `cursor-writes-check` | FM1.5：`view-state-caret` / `edit:point` 直写清单与棘轮 |
| `focus-acceptance` | FM1.6 验收组：纯层 + 离屏 transition + caret/IME 探针 |

## 自修改、恢复与审计

| 目标 | 用途 |
| :--- | :--- |
| `package-checkpoint` | B6：包安装/配置的回合快照与回滚 |
| `source-checkpoint-buffer` | B6：回滚后刷新打开的缓冲区（离屏） |
| `source-checkpoint-buffer-unsaved` | B6：回合前未保存 buffer 文本的回滚（离屏） |
| `thread-sites` | B5：线程/进程创建点清单（报告） |
| `smex-test` | SM1：smex 并入 core 后的手动审计 |
| `supervise` | SE1：在外部 supervisor 下启动/重启应用（手工入口） |
| `red-team` | G4：headless 红队（坏页面/坏输入） |
| `red-team-live` | G4：离屏活 frame 红队（坏页面/5MB 文本/正常编辑） |

## 导出、启动与语料

| 目标 | 用途 |
| :--- | :--- |
| `test-export` | EX5：输出层（`code/export/`）按需测试 |
| `test-export-latex` | EX5：输出层 LaTeX 测试 |
| `export-goldens` | 生成输出层 goldens |
| `export-example` | 运行输出层示例 |
| `startup-budget` | F3：包自动加载三档的启动预算（每档独立进程） |
| `wiki-frame` | A6：离屏 frame 打开 20 个 knowledge 页面 |
| `wiki-backlinks-frame` | N5：离屏 frame 打开 backlinks 面板 |
| `font-scopes` | R 线：profile 注册/视图与 buffer 解析/样式钩子/回退链探针 |

## 视觉与性能

| 目标 | 用途 |
| :--- | :--- |
| `visuals` | T0：固定视觉场景截图到 `dev/snapshots/current` |
| `visuals-diff` | 逐图调用 `snap-diff`（用法 `make visuals-diff BEFORE=<dir> AFTER=<dir>`） |
| `visuals-baseline` | 显式更新视觉基线；打印 git 状态，不自动在提交/CI 中跑 |
| `visual-belt` | T5：60–90s 视觉安全带（差异只报告） |

其余目标（长期基准、soak、一次性任务等）在 [runbook.md](runbook.md) 与 `Makefile`
注释里；新增目标后请同步此表或确认它仍属于“非日常、未在 runbook 展开”。

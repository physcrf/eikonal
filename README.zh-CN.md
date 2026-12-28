<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="documentation/assets/brand/eikonal-empty-on-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="documentation/assets/brand/eikonal-empty-on-light.png">
    <img alt="eikonal — resolved into view — Common Lisp · CLIM · Harness" src="documentation/assets/brand/eikonal-empty-on-light.png" width="360">
  </picture>
</p>

<p align="center"><strong>一个用 Common Lisp 写的、以 document 为中心的类 Emacs 编辑器<br>—— 也是一个由 eikonal.harness 驱动的自开发工作台。</strong></p>

<p align="center"><a href="README.md">English</a> | 简体中文</p>

> **v1.0.0 — 不稳定 / 破坏性开发中。**  
> 这个版本号只是发布标记，不构成稳定性承诺。API、文件格式、依赖组合和界面行为
> 都可能随时发生不兼容变化。

## eikonal 是什么？

eikonal 是一个以 document 为中心的编辑器：document 是一串 Lisp 节点（文本、富文本、
图片、公式、链接和块），GUI 是这份 document 的投影。`.eikon` 文件与 Markdown
共用同一套底层 document 模型。

编辑器包含富文本与 Markdown 渲染、表格、行内数学、图片、链接、可折叠块，以及覆盖缓冲区与
文档页面的 frame 级标签页。聊天/agent
界面由独立的 `eikonal.harness` checkout 提供。eikonal 也被设计成能够开发自身：默认
运行时，它会在同一个 Lisp 镜像里托管来自该 checkout 的 agent，agent 可以在受保护的
自开发回路中检查、编辑、编译、加载并测试编辑器自己的源码。因此 `eikonal.harness`
是默认的聊天/agent 后端，而不是可选附加项。Markdown、数学、图片和 sketch 支持都随
本仓库分发。

GUI 建立在裁剪过的 CLIM/Silex fork 和 SDL3 后端之上（`eikonal.clim`）。项目目前面向
Linux 上的 64 位 SBCL。

## 截图

![eikonal 编辑器的数学公式文档与聊天面板](documentation/assets/screenshots/editor-chat.png)

编辑器展示数学公式文档与聊天面板。

## 自开发与 harness

默认模式是一个**自开发工作台**：

- `./run.sh` 加载 `eikonal.harness` 并启动自开发回路。agent 运行在编辑器自己的 SBCL
  镜像里，使用 `runtime-dev` 工具面（镜像检查、编辑、求值、编译、探针和重启请求）。
  `./run.sh --lite` 使用 `runtime-dev-lite`。
- `eikonal.harness` 是一个独立的 Common Lisp 项目，提供 agent loop、工具注册、会话
  持久化、LLM 适配器、沙箱/权限，以及 standard/minimal 启动树。agent 运行时本身的
  入口见 [eikonal.harness README](https://github.com/physcrf/eikonal.harness/blob/master/README.md)。
- 自修改有边界：边界和审计记录在 `eikonal.selfmod`；结构性修改可以请求重启，并在
  镜像重启后验证。默认开窗会通过 `dev/self-supervisor.sh` 管理重启：agent 回合结束后
  才停 worker，worker 先落盘 autosave/续验记录再退出，新镜像可用
  `M-x resume-restart-verification` 继续验证。见
  [self-modification.md](documentation/self-modification.md)。
- 不要自开发回路时用 `./run.sh --no-dev`；完全不加载 harness/聊天后端时用
  `EIKONAL_CHAT=0 ./run.sh --no-dev`。

默认模式是开发工具，不是沙箱。打开不可信文档或在不可信环境中运行前，请先阅读下面的
安全说明。

## 环境要求

- 64 位 SBCL
- Quicklisp
- SDL3 运行库，3.4.2 或更新
- Linux（当前首个测试环境）
- `eikonal.clim` checkout（必需的 GUI）
- `eikonal.harness` checkout（默认聊天与自开发 agent 运行时）

Fontconfig/FreeType 字体与 SDL3 所需系统库见 [runbook](documentation/runbook.md)。

## 快速开始

公开仓库需要放在同一父目录下。Quicklisp 默认的 `local-projects` 目录是方便的父目录：

```sh
mkdir -p ~/quicklisp/local-projects
cd ~/quicklisp/local-projects
git clone https://github.com/physcrf/eikonal.git
git clone https://github.com/physcrf/eikonal.clim.git
git clone https://github.com/physcrf/eikonal.harness.git
cd eikonal
./run.sh
```

`eikonal.clim` 是必需的 GUI/CLIM checkout。`eikonal.harness` 是聊天和默认自开发回路
背后的 agent 运行时；要使用默认工作流就 clone 它。Markdown 与图片支持已经在 `eikonal`
内，不需要额外 clone。

如果使用其他父目录，请让 Quicklisp 找到它，或者把三个 checkout 放在那里。同级布局
是必需的：默认 `./run.sh` 需要 `../eikonal.clim` 和 `../eikonal.harness`；只有
`EIKONAL_CHAT=0 ./run.sh --no-dev` 不带 harness 运行。

默认的 `./run.sh` 会启动自开发回路（`EIKONAL_DEV=1`，harness profile `standard`，
chat mode `runtime-dev`）；见 [安全与实验特性](#安全与实验特性)。精简自开发工具面用：

```sh
./run.sh --lite
```

只想要普通编辑时使用：

```sh
./run.sh --no-dev
```

不加载 harness/聊天后端：

```sh
EIKONAL_CHAT=0 ./run.sh --no-dev
```

## 运行模式与配置

| 命令 | 用途 |
| :--- | :--- |
| `./run.sh` | 编辑器 + harness 聊天 + 自开发回路（`runtime-dev`） |
| `./run.sh --lite` | 使用 `runtime-dev-lite` 工具面的自开发回路 |
| `./run.sh --no-dev` | 编辑器 + harness 聊天，不开启自开发回路 |
| `./run.sh --no-supervise` | 开窗但不套重启 supervisor（结构改动需手动重启） |
| `EIKONAL_CHAT=0 ./run.sh --no-dev` | 只有编辑器，不加载 harness/聊天后端 |
| `EIKONAL_HIDPI=1 ./run.sh` | 使用 SDL3 原生 HiDPI 缩放 |
| `EIKONAL_RUN=0 ./run.sh` | 只构建和加载校验，不开窗 |

状态保存在 `~/.eikonal.d/`。该目录可能包含窗口状态、页面位置和配置，以及聊天后端
使用的凭据；请把它当作私有用户数据。更多环境变量和系统细节见
[runbook](documentation/runbook.md)。

## 安全与实验特性

默认的 `./run.sh` 是**开发工作台**，不是加固过的沙箱。它会启用自开发回路，包括
REPL socket、运行时 live write 和 agent 运行时写闸，并加载 `eikonal.harness` 及其
工具。

不要用默认自开发模式打开不可信的文档，也不要在不可信环境中运行它。普通编辑请用
`./run.sh --no-dev`；不需要聊天后端时再加上 `EIKONAL_CHAT=0`。API 凭据和其他秘密
应放在环境变量或本地配置中，不要写进仓库。

eikonal 仍处于破坏性开发中。项目没有生产支持承诺，默认开发模式也不是安全边界。

## 文档

- [文档索引](documentation/README.md)
- [Runbook：系统要求、字体与运行说明](documentation/runbook.md)
- [聊天与 harness 后端](documentation/chat.md)
- [自修改与自开发边界](documentation/self-modification.md)
- [eikonal.clim README](https://github.com/physcrf/eikonal.clim/blob/master/README.md)
- [eikonal.harness README](https://github.com/physcrf/eikonal.harness/blob/master/README.md)

设计和使用文档目前以中文为主。本 README 是英文读者的入口；文档索引会指向当前
有效的页面。

## 开发

在干净 checkout 且同级仓库齐全时：

```sh
make test        # 核心检查、纯层套件和文档链接检查
make test-fast   # 快速纯层套件
make smoke       # 离屏 frame：打开、编辑、撤销、存盘
make test-markdown
(cd ../eikonal.harness && ./run-tests.sh)   # harness 套件
make self-modification                     # 自修改边界与重启探针
```

这些是本地检查，不保证覆盖所有视觉或交互路径。GUI 改动仍应在真实窗口中验证，
同时配合离屏检查。完整环境和验证工具见 runbook。

## 许可证与第三方声明

eikonal 及其文档使用 BSD 许可证，见 [LICENSE-BSD](LICENSE-BSD)。仓库内附带的
上游组件保留各自许可证，见 [NOTICE](NOTICE)：

- `text-editing/` 与 `utilities/print-items/`：LGPL-3.0
- `code/eikon/`、`code/markdown/`、`code/math/`：BSD
- `code/math/typesetting/`：MIT

图片和 Markdown 支持是 core 树的一部分，遵循各自目录的许可证。`eikonal.clim` 使用
LGPL-2.1+；`eikonal.harness` 使用 MIT。具体文本见各仓库中的许可证文件。

致谢包括 McCLIM 贡献者、ESA 应用框架、SBCL、SDL3 和 Quicklisp。

## 贡献与支持

欢迎提交 issue 和 pull request，但这是个人项目：不保证回复或合并。项目仍在破坏性
开发中，不承诺与早期版本的兼容性。

本项目使用 **DeepSeek-V41-Flash** 开发。

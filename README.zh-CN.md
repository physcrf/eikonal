<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="documentation/assets/brand/eikonal-logo-on-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="documentation/assets/brand/eikonal-logo-on-light.png">
    <img alt="eikonal" src="documentation/assets/brand/eikonal-logo-on-light.png" width="360">
  </picture>
</p>

<p align="center"><strong>resolved into view</strong></p>
<p align="center"><strong>一个用 Common Lisp 写的、以 document 为中心的类 Emacs 编辑器。</strong></p>

<p align="center"><a href="README.md">English</a> | 简体中文</p>

> **v1.0.0 — 不稳定 / 破坏性开发中。**  
> 这个版本号只是发布标记，不构成稳定性承诺。API、文件格式、依赖组合和界面行为
> 都可能随时发生不兼容变化。

## eikonal 是什么？

eikonal 是一个以 document 为中心的编辑器：document 是一串 Lisp 节点（文本、富文本、
图片、公式、链接和块），GUI 是这份 document 的投影。`.eikon` 文件与 Markdown
共用同一套底层 document 模型。

编辑器包含富文本与 Markdown 渲染、表格、行内数学、图片、链接和可折叠块。可选的
聊天/agent 界面由独立的 `eikonal.harness` checkout 提供。Markdown、数学、图片和
sketch 支持都随本仓库分发。

GUI 建立在裁剪过的 CLIM/Silex fork 和 SDL3 后端之上（`eikonal.clim`）。项目目前面向
Linux 上的 64 位 SBCL。

## 截图

![eikonal 聊天面板中的 Markdown 表格与代码卡片](documentation/assets/screenshots/editor-chat.png)

编辑器聊天面板在 document 旁渲染 Markdown 表格和代码。

## 环境要求

- 64 位 SBCL
- Quicklisp
- SDL3 运行库，3.4.2 或更新
- Linux（当前首个测试环境）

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

`eikonal.clim` 是必需的 GUI/CLIM checkout。`eikonal.harness` 是聊天与 agent 后端；
启用聊天时需要它。Markdown 与图片支持已经在 `eikonal` 内，不需要额外 clone。

如果使用其他父目录，请让 Quicklisp 找到它，或者把三个 checkout 放在那里。同级布局
是必需的：`./run.sh` 需要 `../eikonal.clim`，启用聊天时还需要 `../eikonal.harness`。

默认的 `./run.sh` 会启动自开发回路（`EIKONAL_DEV=1`）；见
[安全与实验特性](#安全与实验特性)。只想要普通编辑时使用：

```sh
./run.sh --no-dev
```

不加载聊天后端：

```sh
EIKONAL_CHAT=0 ./run.sh --no-dev
```

## 运行模式与配置

| 命令 | 用途 |
| :--- | :--- |
| `./run.sh` | 启动编辑器，默认开启自开发回路和聊天 |
| `./run.sh --no-dev` | 不开启自开发回路 |
| `EIKONAL_CHAT=0 ./run.sh --no-dev` | 不加载聊天后端 |
| `EIKONAL_HIDPI=1 ./run.sh` | 使用 SDL3 原生 HiDPI 缩放 |
| `EIKONAL_RUN=0 ./run.sh` | 只构建和加载校验，不开窗 |

状态保存在 `~/.eikonal.d/`。该目录可能包含窗口状态、页面位置和配置，以及聊天后端
使用的凭据；请把它当作私有用户数据。更多环境变量和系统细节见
[runbook](documentation/runbook.md)。

## 安全与实验特性

默认的 `./run.sh` 是**开发工作台**，不是加固过的沙箱。它会启用自开发回路，包括
REPL socket、运行时 live write 和 agent 运行时写闸。默认聊天配置也会加载 harness
及其工具。

不要用默认自开发模式打开不可信的文档，也不要在不可信环境中运行它。普通编辑请用
`./run.sh --no-dev`；不需要聊天后端时再加上 `EIKONAL_CHAT=0`。API 凭据和其他秘密
应放在环境变量或本地配置中，不要写进仓库。

eikonal 仍处于破坏性开发中。项目没有生产支持承诺，默认开发模式也不是安全边界。

## 文档

- [文档索引](documentation/README.md)
- [Runbook：系统要求、字体与运行说明](documentation/runbook.md)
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

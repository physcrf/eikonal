# eikonal

eikonal 是一个用 Common Lisp 写的、类 Emacs 的编辑器，跑在本地维护的
[eikonal.clim](https://github.com/physcrf/eikonal.clim)（CLIM fork）上，渲染后端是 SDL2。

设计目标：**document 是连续的 Lisp 节点序列**（文本、富文本、图片、公式、链接），GUI 只是
它的投影；语言支持以包的形式接入；每个目录/文件对象挂一条 AI 会话。编辑区仍按 Cluffer 行布局，
是 document 迁移的最后一层过渡。细节见 [architecture.md](documentation/architecture.md)
与 [document-model.md](documentation/document-model.md)。

长期定位是**类 Emacs 的平台**：编辑只是第一个应用，命令、文档、自省与包构成可编程
底座；判断标准、与 Emacs 的异同见
[architecture.md §1.0](documentation/architecture.md)。

开发模型是**作者 = 唯一用户 = 唯一维护者**：不承诺第三方兼容、不追上游合并、
按作者自己的工作流排功能；边界与取舍见
[architecture.md §1.4](documentation/architecture.md)。

![聊天面板（默认 document 视图）](dev/snapshots/panel-real.png)

## 快速开始

前提：

- 64 位 SBCL + Quicklisp；
- 与本仓并列的 `../eikonal.clim`（SDL2 绑定在它的 `sdl2/` 里，没有独立 `sdl2/` checkout）；
- 默认聊天后端还需要 `../eikonal.harness`（`EIKONAL_CHAT=0` 时可缺席）；
- SDL2 运行库（Debian：`sudo apt-get install libsdl2-dev`）。

```sh
./run.sh                          # 开窗 + harness 标准档 + 本目录包（默认）
EIKONAL_RUN=0 ./run.sh            # 只构建与加载校验，不开窗（仍按默认加载包）
EIKONAL_PACKAGES=0 ./run.sh       # 完全不加载包系统/任何包
EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh
EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh
EIKONAL_CHAT=0 ./run.sh           # 不加载聊天后端
EIKONAL_CHAT_PROFILE=minimal ./run.sh
EIKONAL_DIRECTORY=/tmp ./run.sh   # 换默认目录（默认是工作区根）
```

`EIKONAL_RUN` / `EIKONAL_CHAT` / `EIKONAL_CHAT_PROFILE` 的默认值在 `run.sh` 顶部。
编译产物写到 `_eikonal-fasl/`，不写 `~/.cache/common-lisp`。

配置放 `~/.eikonal.d/config.lisp`（像 `.emacs`），开窗时读：

```lisp
(setf (uiop:getenv "DEEPSEEK_API_KEY") "…")
(eikonal.theme:load-theme 'eikonal-dark)   ; 或启动时 EIKONAL_THEME=eikonal-dark
```

凭据也可用环境变量；harness 的查找顺序是「进程环境 > `~/.dsh/.credentials.json` >
`<cwd>/.env` > `~/.dsh/.env`」。状态目录由 `EIKONAL_STATE_DIR` 指定（默认 `~/.eikonal.d/`）。后端与 harness 细节见 [chat.md](documentation/chat.md)。

## 键位速查

| 场景 | 按键 |
| --- | --- |
| 文件 / 缓冲区 | `C-x C-f` 打开、`C-x C-s` 保存、`C-x C-w` 另存、`C-x b` 切换（TAB 补全）、`C-M-O` 打开路径、`C-M-N` 新建、`C-M-W` 关闭 |
| 编辑 | `C-w` 剪切、`M-w` 复制、`C-y` 粘贴、`M-y` 往回翻、`C-_` / `C-?` 撤销/重做、`C-c C-y` kill-ring 查看器 |
| 搜索 / 替换 | `C-s` / `C-r` 增量搜索、`M-r` 字面量替换、`M-q` 正则替换 |
| 窗口 / 布局 | `C-x e` 开关编辑区、`C-M-2` 上下分窗、`C-M-3` 左右分窗、`C-M-0` 关窗、`C-M-1` 只留当前窗格 |
| 聊天 | `C-M-R` 聚焦输入框、`C-c C-p` 聚焦对话区、`C-c C-w` 复制、`C-c C-c` 打断、`C-x t` 全部折叠/展开 |
| 帮助 | `C-h f/v/o/k/c/w/b/m/a/l`、`C-h C-h` 总览 |
| 键盘宏 | `C-x (` 开始录制、`C-x )` 结束、`C-x C-k` 重放（`C-u N` 重复） |
| 剪贴板 | `C-M-y` 从系统剪贴板粘回纯文本 |
| 命令 | `M-x`（ido / Emacs 风格选择器） |

对话区里：`↑`/`↓`/`←`/`→` 移动，`C-SPC` / `Shift+方向键` / 鼠标拖选，`C-x h` 全选，
`Tab` 翻当前折叠，`C-c C-u/n/e` 翻页，`Escape` 取消选区再回输入框。完整按键见
[chat.md](documentation/chat.md) 与 [help-system.md](documentation/help-system.md)。

## 包

按 Emacs 的分法，**package 是分发单位**：名字、版本、依赖、归档、安装目录。运行时
那一层（模式、命令、钩子、初始化/清理）是包的激活；一个包可以只提供主题，也可以带
多个 ASDF 系统。安装与加载是两步。

- 归档只支持本地目录：内置归档只含 `code/themes/`，另有用户归档与
  `EIKONAL_PACKAGE_ARCHIVE_PATH`；
- 核心内容样式：`eikonal.rich-text` 随 editor 加载，不是可安装包；
- 核心折叠机制：`eikonal.fold` 随 editor 加载，只做展开状态与相邻分组，不是可安装包；
  聊天策略仍在 `eikonal.chat`；
- 包仓库与 `eikonal/` 并列：markdown/math/image/link/smex/eikon（六个都已迁移；
  link 行为仍在后续阶段）；`code/builtin-packages/` 已删除，核心不再随树带语言包；
- 包管理器安装：`~/.eikonal.d/packages/<名字>-<版本>/`；
- 清单固定为 `eikonal-package.sexp`；
- `EIKONAL_PACKAGE_PATH` 可追加包目录；
- 文档默认写 `.eikon`（eikon 包提供 `eikon-mode`/页面 v3）；旧 `.eik` 只读 legacy，
  打开后提示另存，不静默改名。

默认启动就加载包运行时与包管理器（`EIKONAL_PACKAGES=1`），并按
`EIKONAL_PACKAGE_AUTO_LOAD=all` 从 `EIKONAL_DIRECTORY`（默认工作区根）发现带
`eikonal-package.sexp` 的 `eikonal.*` 运行时包，递归满足依赖（eikon → link/math/image）。
本机默认会加载 markdown/math/image/link/smex/eikon，以及同目录的 latex/ebib/pdf。
不扫任意 `.asd` 或 tests。

退出开关：

```sh
EIKONAL_PACKAGES=0 ./run.sh                 # 包系统都不加载
EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh     # 加载包系统，但不自动加载包
EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh # 只加载 selected.sexp
EIKONAL_PACKAGE_PATH=/some/dir ./run.sh     # 换包发现目录（默认 EIKONAL_DIRECTORY）
```

只验证构建时建议 `EIKONAL_PACKAGES=0 EIKONAL_RUN=0 ./run.sh`；`make check` 已显式这样跑。

REPL 里：

```lisp
(asdf:load-system "eikonal.package")
(eikonal.package:package-refresh-contents)
(eikonal.package:package-load "markdown")     ; 同级 checkout 可加载
(eikonal.package:package-load "markdown")     ; 安装/加载分开
```

开发时：

```sh
make packages                            # 逐个跑同级包仓库的测试
./dev/build-package-archive.sh           # dist/archive/ + archive-contents.sexp
```

推荐包集是 markdown/math/image/link/smex/eikon：`M-x install-recommended-packages`。
加载会先递归满足 `:requires`（eikon → link/math/image）；卸载被依赖的包时拒绝，需显式
`:force`。

`M-x list-packages` 打开可标记包菜单：`i` 安装、`d` 删除、`U` 标记全部可升级、
`u` 取消标记、`x` 执行、`g` 刷新、`RET` 描述、`q` 退出。启动自动加载用
`M-x set-package-auto-load-mode` 设为 `none` / `selected` / `all`。

开窗后 `M-x install-package` / `load-package` / `unload-package` / `delete-package` /
`upgrade-package` / `describe-package` 仍可按名字操作。

`eikonal.package` 同时管分发与运行时激活，不替代 ASDF；归档格式、依赖事务、自动加载与
版本约束见 [package-system.md](documentation/package-system.md)，写新包见
[extending.md](documentation/extending.md)。

## 主题

主题系统（`eikonal.theme`）把颜色与字体做成命名 face，主题可以叠加、停用，不用重载
包。内置三个主题：

```sh
EIKONAL_THEME=eikonal-dark ./run.sh
```

开窗后 `M-x list-themes` / `load-theme` / `disable-theme` / `describe-theme`。主题文件放
`~/.eikonal.d/themes/<名字>-theme.lisp`，也随包分发；`EIKONAL_THEME_PATH` 可追加目录。
写法与接线范围见 [theme.md](documentation/theme.md)。

## 仓库地图

| 路径 | 系统前缀 | 作用 | 必需 |
| --- | --- | --- | --- |
| [`code/`](code) | `eikonal.*` | 编辑器本体、包运行时、公共 API、包/主题系统 | 是 |
| [`code/theme/`](code/theme) | `eikonal.theme` | 命名 face、主题加载/叠加 | 是（编辑器依赖） |
| [`code/themes/`](code/themes) | — | 内置主题（light/dark/contrast） | 主题用 |
| [`code/package/`](code/package) | `eikonal.package` | 包归档/依赖/安装 + 运行时发现/加载/生命周期 | 按需 |
| [`code/package/`](code/package) | `eikonal.package` | 归档、依赖、安装事务 | 按需 |
| `../eikonal.*/` | `eikonal.math` 等 | 同级 checkout 的可选包 | 按需 |
| [`cluffer/`](cluffer) | `eikonal.cluffer.*` | 缓冲区协议（收编） | 是 |
| [`code/typesetting/`](code/typesetting) | `eikonal.typesetting` | 文本排版内核：盒、度量、断行、索引、查询 | 是（T5 接线） |
| [`esclados/`](esclados) | `eikonal.esclados.*` | ESA 应用框架（收编） | 是 |
| [`text-editing/`](text-editing) | `eikonal.text.editing*` | 文本编辑操作协议（收编） | 是 |
| [`stealth-mixin/`](stealth-mixin) | `eikonal.stealth-mixin` | mixin 工具（收编） | 是 |
| [`utilities/print-items/`](utilities/print-items) | `eikonal.utilities.print-items` | 对象摘要打印（收编） | 是 |
| [`dev/`](dev) | — | 审计、REPL 探针、截图、构建脚本 | 开发用 |
| [`documentation/`](documentation) | — | 设计与状态文档 | — |
| [`documentation/reference/README.md`](documentation/reference/README.md) | — | 增量解析论文（历史参考） | 否 |
| [`tools/`](tools) | — | 风格检查器 | 开发用 |

另外两份 checkout 不在本仓：`../eikonal.clim/`（CLIM fork + `sdl2/`）与
`../eikonal.harness/`（默认聊天后端）。收编来源与改名规则见 [MIGRATION.md](MIGRATION.md)，
命名规范见 [STYLE.md](STYLE.md)，版本组合见 [COMPATIBILITY.md](COMPATIBILITY.md)。

## 验证

```sh
make check                         # style + typesetting 测试 + 闭包/无窗构建
make audit                         # 另跑全部 headless 审计（数量以输出为准）
make workspace                     # 另跑 harness 全量伞（跨仓集成）
make packages                      # 同级包仓库逐个测试 + 自动加载
make archive                       # 打六包归档并安装到临时 prefix
make release-check                 # 以上全部（发布前一条命令）
make typesetting-test              # 单独跑排版内核 fiveam
```

等价的脚本入口是 `./dev/check-all.sh` / `--full` / `--workspace`；ASDF 用户可以
`(asdf:test-system "eikonal.editor")`（它转到 `eikonal.test`，跑 `--full`）。

三个 scope 的分工与当前结果见 [status.md](documentation/status.md)；审计清单见
[dev/audits/README.md](dev/audits/README.md)。审计结论以脚本的 `@@@` 行为准。

## 文档

先看 [documentation/README.md](documentation/README.md) 的索引。常用：

- [architecture.md](documentation/architecture.md)：定位（§1.0）、分层、核心设计、包与运行时
- [platform-roadmap.md](documentation/platform-roadmap.md)：平台分层（L0–L3）与 P0–P4 阶段
- [status.md](documentation/status.md)：能力矩阵、已知缺口、验证结果
- [extending.md](documentation/extending.md)：加语言 / 加对象 / 打包 / 主题
- [theme.md](documentation/theme.md)：face、主题文件、叠加与绘制接线
- [package-system.md](documentation/package-system.md)：归档、依赖、安装/升级/删除
- [document-model.md](documentation/document-model.md)：节点、位置、注解、事务与迁移
- [chat.md](documentation/chat.md)：聊天模型、窗格、后端与按键
- [CHANGELOG.md](CHANGELOG.md)：里程碑

历史资料：[history/2026-11-history-logs.tar.gz](documentation/history/2026-11-history-logs.tar.gz)、
[documentation/archive/2026-10-document-migration.md](documentation/archive/2026-10-document-migration.md)（含 Second Climacs 手册）。

## 许可

各部件保留自己的许可。编辑器主体与文档是 BSD，见 [LICENSE-BSD](LICENSE-BSD)；
收编部件的清单见 [NOTICE](NOTICE)。typesetting 是 MIT，esclados、cluffer、stealth-mixin
是 BSD 系，text-editing 与 print-items 是 LGPL-3.0，CLIM（eikonal.clim）是 LGPL。

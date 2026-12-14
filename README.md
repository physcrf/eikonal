# eikonal

eikonal 是一个用 Common Lisp 写的、类 Emacs 的编辑器，跑在本地维护的
[eikonal.clim](https://github.com/physcrf/eikonal.clim)（CLIM fork）上，渲染后端是 SDL2。

核心设计：**document 是连续的 Lisp 节点序列**（文本、富文本、图片、公式、链接、块），
GUI 只是它的投影；设计目标上，`.md` / `.eikon` 是同一套 document 模型的 mode/codec，文件格式只是序列化；
宿主 Lisp 模式随核心内置，其他语言以包的形式接入；每个目录/文件对象挂一条 AI 会话。定位是
**个人工作室**：作者 = 唯一用户 = 唯一维护者，编辑、聊天、agent 与包系统都是同一个
工作台的部件，不承诺第三方生态或对外平台。定位、取舍与开发模型见
[architecture.md](documentation/architecture.md) §1.0 / §1.4。

![聊天面板（默认 document 视图）](dev/snapshots/panel-real.png)

## 快速开始

前提：64 位 SBCL + Quicklisp；与本仓并列的 `../eikonal.clim`（SDL2 绑定在它的
`sdl2/` 里）；默认聊天后端还需要 `../eikonal.harness`（`EIKONAL_CHAT=0` 时可缺席）；
SDL2 运行库（Debian：`sudo apt-get install libsdl2-dev`）。

```sh
./run.sh                          # 默认：自开发回路 + 完整 runtime-dev（24 个工具；含委派管理、workflow-plan 与工单/验收）
./run.sh --lite                   # 自开发回路 + runtime-dev-lite（7 个常用工具）
./run.sh --no-dev                 # 关自开发回路（eval socket / live 提升 / 运行时写；档回 editor-act）
EIKONAL_RUN=0 ./run.sh            # 只构建与加载校验，不开窗
EIKONAL_PACKAGES=0 ./run.sh       # 完全不加载包系统/任何包
EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh  # 只加载 selected.sexp（更快）
EIKONAL_CHAT=0 ./run.sh           # 不加载聊天后端
EIKONAL_CHAT_PROFILE=minimal ./run.sh
EIKONAL_DIRECTORY=/tmp ./run.sh   # 换默认目录（默认是启动时所在的目录；在工作区根里启动时
                                  # 取工作区根，于是 ./run.sh 开箱就是「整个工作区」）
./run.sh --core                   # 只给 EIKONAL_RUN=0；开窗会直接报错退出（用 --source）
                                  # 先跑 sbcl --non-interactive --load dev/make-core.lisp
                                  # 会先预检；core 过期/损坏则打印原因并回退源码
./run.sh --source                 # 强制源码（selected 档 warm 约 7–10s；显式 all 更久）
eikonal FILE                      # 打开后只显示编辑面板（像 emacs FILE）；Esc 才挂聊天
```

`eikonal` 是 `run.sh` 的符号链接（`ln -sfn "$PWD/eikonal/run.sh" ~/.local/bin/eikonal`），
`eikonal FILE` 等价 `./run.sh FILE`；相对路径按调用者当前目录解析。带 FILE 启动时
聊天列不挂载，先只显示编辑面板；按 Esc 才把聊天放回来并关联当前页的锚点（文件不存在
时先开一个未保存缓冲区，`C-x C-s` 才创建）。

`EIKONAL_RUN` / `EIKONAL_CHAT` / `EIKONAL_CHAT_PROFILE` / `EIKONAL_PACKAGE_AUTO_LOAD`
的默认值在 `run.sh` 顶部；编译产物写到 `_eikonal-fasl/`。`EIKONAL_RUN=0` 默认
AUTO core（core 新鲜才用），**开窗一律源码**（显式 `--core` 开窗会报错退出）——core 与 SDL/CLIM frame 的 foreign
指针不兼容，恢复后开窗会 MEMORY-FAULT；改了 `code/` 或
`../eikonal.clim` 后要重新 `make-core`，否则会自动走源码。启动矩阵见
`./dev/startup-matrix.sh`，细节见 [ST1](documentation/archive/2026-11-archive-batch3.tar.gz)。

配置放 `~/.eikonal.d/config.lisp`（像 `.emacs`），开窗时读：

```lisp
(setf (uiop:getenv "DEEPSEEK_API_KEY") "…")
(eikonal.theme:load-theme 'eikonal-dark)   ; 或启动时 EIKONAL_THEME=eikonal-dark
```

凭据也可用环境变量；状态目录由 `EIKONAL_STATE_DIR` 指定（默认 `~/.eikonal.d/`）。
后端、凭据查找顺序与 harness 细节见 [chat.md](documentation/chat.md)。

## 键位速查

| 场景 | 按键 |
| --- | --- |
| 文件 / 缓冲区 | `C-x C-f` 打开、`C-x C-s` 保存、`C-x C-w` 另存、`C-x b` 切换（TAB 补全）、`C-x C-b` 列出全部缓冲区、`C-x ←/→` 上一个/下一个（聊天焦点时切对话）、`C-M-O` 打开路径、`C-M-N` 新建、`C-M-W` 关闭 |
| 编辑 | `C-w` 剪切、`M-w` 复制、`C-y` 粘贴、`M-y` 往回翻、`C-_` / `C-?` 撤销/重做、`C-c C-y` kill-ring 查看器 |
| 搜索 / 替换 | `C-s` / `C-r` 增量搜索、`M-r` 字面量替换、`M-q` 正则替换 |
| 源码导航 | `M-.` 跳定义、`M-?` 找引用、`M-,` 回跳 |
| 窗口 / 布局 | `C-x e` 开关编辑区、`C-M-2` 上下分窗、`C-M-3` 左右分窗、`C-M-0` 关窗、`C-M-1` 只留当前窗格 |
| 聊天 | `C-M-R` 聚焦输入框、`C-c C-p` 聚焦对话区、`C-c C-w` 复制、`C-c C-c` 打断、`C-x t` 全部折叠/展开、`C-x l` 对话清单；`C-.` 把编辑区光标/选区引用到输入框；`C-c a` 前缀管理目标 / 计划 / 待办（`C-c a g` goal、`C-c a m` plan、`C-c a t` todos） |
| 链接 / 跟随 | `M-n` / `M-p` 在每窗的 hyperlink / cross-reference 历史里前后翻 |
| 帮助 | `C-h f/v/o/k/c/w/b/m/a/l`、`C-h C-h` 总览 |
| 键盘宏 / 剪贴板 | `C-x (` 录制、`C-x )` 结束、`C-x C-k` 重放；`C-M-y` 从系统剪贴板粘回 |
| 命令 | `M-x`（ido / Emacs 风格选择器） |

对话区里：方向键移动，`C-SPC` / `Shift+方向键` / 鼠标拖选，`C-x h` 全选，`Tab` 翻折叠，
`C-c C-u/n/e` 翻页，`Escape` 取消选区再回输入框。完整按键见
[chat.md](documentation/chat.md) 与 [help-system.md](documentation/help-system.md)。

## 包与主题

**package 是分发单位**：名字、版本、依赖、归档、安装目录；运行时激活（模式、命令、钩子、
初始化/清理）是另一层。归档只支持本地目录（内置归档只含 `code/themes/`，另有用户归档与
`EIKONAL_PACKAGE_ARCHIVE_PATH`）；安装目录是 `~/.eikonal.d/packages/<名字>-<版本>/`。

包系统内置缺省 `:selected`（H2 Q2.1 A：核心可用、四包按需）：启动只加载
`selected.sexp` 里显式选择/安装的包；`:all` 才会按 `EIKONAL_DIRECTORY` /
`EIKONAL_PACKAGE_PATH` 发现所有带 `eikonal-package.sexp` 的 `eikonal.*` 包并全部
加载。`auto-load.sexp` 里存过 `:selected` / `:none` 就以文件为准（`run.sh` 不再
写死环境变量）。`:all` 在开窗启动时
会执行这些包的系统代码，工作区里的包必须可信；`EIKONAL_RUN=0` 的 headless 构建不跑包
自动加载。冷启动会多几十秒；
只想要 selected 或完全不加载时显式覆盖：

```sh
EIKONAL_PACKAGES=0 ./run.sh                 # 包系统都不加载
EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh     # 加载包系统，但不自动加载包
EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh # 只加载 selected.sexp（更快）
EIKONAL_PACKAGE_AUTO_LOAD=all ./run.sh      # 显式覆盖 auto-load.sexp：本目录所有运行时包
EIKONAL_PACKAGE_PATH=/some/dir ./run.sh     # 换包发现目录
```

`M-x list-packages` 打开包菜单（`i` 安装、`d` 删除、`U` 全部可升级、`x` 执行、`g` 刷新、
`RET` 描述、`q` 退出）；`M-x install-recommended-packages` 安装推荐包集
markdown/math/image/eikon。`eikonal.hyperlink` 与 `eikonal.smex` 是 core 组件，
不再是可安装包；核心样式 `eikonal.rich-text` 与折叠 `eikonal.fold` 随 editor
加载，也不是可安装包。
归档格式、依赖事务与版本约束见
[package-system.md](documentation/package-system.md)，写新包见
[extending.md](documentation/extending.md)。

主题系统（`eikonal.theme`）把颜色与字体做成命名 face，可叠加、停用。内置
light/dark/contrast，启动时 `EIKONAL_THEME=eikonal-dark ./run.sh`，开窗后用
`M-x list-themes` / `load-theme` / `disable-theme` / `describe-theme`；主题文件放
`~/.eikonal.d/themes/`，`EIKONAL_THEME_PATH` 可追加目录。写法见
[theme.md](documentation/theme.md)。

## 导出

`eikonal.export` 是 core 的输出层（源码在 `code/export/`）：把已经排好版的
document 写成 PNG/SVG/LaTeX，不重新排版。`(asdf:load-system "eikonal.export")`
后可用 `eikonal.export:export-page` / `export-document`，窗格里用
`M-x export-pane-svg`。它不是可安装包，细节见
[code/export/README.md](code/export/README.md)。

## 仓库地图

| 路径 | 作用 |
| --- | --- |
| [`code/`](code) | 编辑器本体、包运行时、公共 API、包/主题系统 |
| [`code/conditions/`](code/conditions) | 条件根与错误策略（系统图最底层，无内部依赖） |
| [`code/themes/`](code/themes) | 内置主题（light/dark/contrast） |
| [`code/typesetting/`](code/typesetting) | 文本排版内核（收编） |
| [`../eikonal.clim/esa/`](../eikonal.clim/esa) | ESA 应用框架（已迁入 CLIM 仓） |
| [`text-editing/`](text-editing) | 文本编辑操作协议（收编） |
| [`utilities/print-items/`](utilities/print-items) | 对象摘要打印（收编） |
| [`dev/`](dev) | 核心检查、REPL 探针、冒烟、构建脚本 |
| [`documentation/`](documentation) | 设计与状态文档 |
| [`tools/`](tools) | 文档/API/风格/发布事实等可选手动检查 |

同级 checkout 不在本仓：`../eikonal.clim/`（CLIM fork + `sdl2/`）与
`../eikonal.harness/`（默认聊天后端）；包仓库见 [package-index.md](documentation/package-index.md)。
收编来源、命名与版本组合见 [MIGRATION.md](MIGRATION.md)、[STYLE.md](STYLE.md)、
[COMPATIBILITY.md](COMPATIBILITY.md)。

## 验证（按需探针，不是门禁）

本仓不设门禁：不接 CI、不装 pre-commit、不要求绿灯才能提交。下面的命令都是
**按需探针**；验收靠 `./run.sh` 里的真实使用（见
[`documentation/no-gates.md`](documentation/no-gates.md)）。

```sh
make test                          # 4 条核心检查 + document/typesetting 纯层套件（约 6s）
make test-fast                     # 只跑纯层（秒级）
make smoke                         # 可选：offscreen frame 开/编辑/撤销/存盘
make index                         # 可选：重写 documentation/project-index.sexp
```

**数据层改动**可以跑 `make test`：一个 SBCL 进程里跑完 `eikonal.document/tests`、
`eikonal.typesetting/tests` 与 `dev/checks/` 的 4 条核心断言（document model /
transaction / paths / api-surface），无锁、无 fresh-process 编排。**UI/输入/版面**
直接开窗用一次，或按需跑 `make smoke`。探针绿不说明功能对，红也不阻塞提交——
修、记账、或删掉那条探针，别把它藏起来（见 [`AGENTS.md`](AGENTS.md)「按需探针」）。

ASDF 用户可以用 `(asdf:test-system "eikonal.test")`（同一套）或
`(asdf:test-system "eikonal.editor")`（只跑 4 条核心检查）。当前结果见
[status.md](documentation/status.md)，检查清单见
[dev/checks/README.md](dev/checks/README.md)；手动探针在 [dev/probes/](dev/probes)。

## 文档

先看 [documentation/README.md](documentation/README.md) 的索引。常用：
[architecture.md](documentation/architecture.md)、
[status.md](documentation/status.md)、
[tasks/README.md](documentation/tasks/README.md)、
[extending.md](documentation/extending.md)、
[document-model.md](documentation/document-model.md)、
[chat.md](documentation/chat.md)、
[autosave.md](documentation/autosave.md)、[CHANGELOG.md](CHANGELOG.md)。
历史资料在 [documentation/history/](documentation/history/README.md) 与
[documentation/archive/](documentation/archive/README.md)。

## 许可

各部件保留自己的许可。编辑器主体与文档是 BSD，见 [LICENSE-BSD](LICENSE-BSD)；
收编部件清单见 [NOTICE](NOTICE)。typesetting 是 MIT，esclados 是 BSD 系，
text-editing 与 print-items 是 LGPL-3.0，CLIM（eikonal.clim）是 LGPL。
Cluffer 与 stealth-mixin 已在 DS1 P4 删除（见 [MIGRATION.md](MIGRATION.md)）。

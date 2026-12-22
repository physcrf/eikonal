# eikonal

eikonal 是一个用 Common Lisp 写的类 Emacs 编辑器：document 是连续的 Lisp 节点序列（文本、
富文本、图片、公式、链接、块），GUI 是 document 的投影；`.md` 与 `.eikon` 共用同一套
document 模型。

## 当前状态

- `eikonal.eikon`、`eikonal.markdown`、`eikonal.math`、`eikonal.image`、
  `eikonal.sketch` 已随 core 分发（`code/eikon/`、`code/markdown/`、`code/math/`）。
  `eikonal.eikon` 是默认启动闭包加载的文档栈（见 `run.lisp`），不是 core 系统的
  ASDF 必需依赖；Markdown、公式、图片、sketch 是内容子系统，默认由内容闭包加载。
- 四个同级可安装包：`eikonal.latex`、`eikonal.pdf`、`eikonal.ebib`、`eikonal.loom`。
  `eikonal.pdf` 另提供原生 PDF 导出（`write-pdf` / `M-x pdf-export`）。
- Markdown 文档统一到 core 的唯一 `eikonal-document`；表格操作统一走 core 的 `table-*`。
  聊天过程组是 `:chat-process-group` 可折叠块，折叠走通用 block-fold 适配器。
- 当前设计/使用文档在 `documentation/`，入口是
  [`documentation/README.md`](documentation/README.md)；归档/历史、任务日志、变更记录与
  迁移说明查 git 历史。事实以源码、包清单与实际探针输出为准。
- 页面位置按文件保存：离开或退出页面时记下光标（优先）与滚动，重新打开时直接回到
  上次位置；最多保留最近 200 个页面。
- 窗口位置、窗口大小和聊天列宽在退出时写到 `~/.eikonal.d/config.lisp` 的
  `;;; eikonal-window-position:` 注释行，下次启动恢复；读不到就由窗口管理器摆放。

## 运行

前提：64 位 SBCL、Quicklisp、同级 `../eikonal.clim`（必需）、`../eikonal.harness`（默认
聊天后端）。SDL3 运行库（>= 3.4.2）见 `documentation/runbook.md`。

```sh
./run.sh                         # 默认应用：核心 + 内容子系统 + 开发回路
./run.sh --no-dev                # 关闭自开发回路
EIKONAL_RUN=0 ./run.sh           # 只构建和加载校验，不开窗
EIKONAL_CONTENT=0 ./run.sh       # core 必载闭包，不加载 Markdown/公式/图片/sketch/样式
EIKONAL_PACKAGES=0 ./run.sh      # 关闭启动自动加载同级包
EIKONAL_CHAT=0 ./run.sh          # 不加载聊天后端
EIKONAL_HIDPI=1 ./run.sh         # SDL3 原生 HiDPI（2x 显示器）
EIKONAL_HIDPI_SCALE=2.0 ./run.sh # 1x 显示器上强制 2x 图像（测试/调试）
EIKONAL_DYNAMIC_SPACE_MB=12288 ./run.sh # 源码模式 SBCL 堆（默认 8192；长会话可再调大）
```

默认状态目录 `~/.eikonal.d/`；测试或临时开发用
`EIKONAL_STATE_DIR="$PWD/.scratch/state-..."` 隔离。

## 构建与验证

```sh
make test          # 纯层套件 + 4 个核心检查文件 + 文档引用检查；条数以输出为准
make test-fast     # 只跑纯层，秒级
make test-markdown # Markdown 内容子系统的逐文件检查
make doc-refs      # 只查文档/注释里的失效路径（也随 make test 跑）
make smoke         # 离屏 frame：打开/编辑/撤销/存盘
make normal-check  # 一条按需回归：三仓 pin/工作树 + make test + markdown + tool-surface-check + smoke + 关键离屏探针
make core          # 重建 headless core 镜像
```

这些是按需探针，不是提交门禁。图形界面验收仍以真实窗口或离屏 frame 为准；`dev/probes/`
下有按主题手动运行的探针。

## 目录

- `code/`：core 系统源码；`code/eikon/`、`code/markdown/`、`code/math/`、`code/export/`、
  `code/document/`、`code/gui/clim-esa/`、`code/chat/` 等。
- `dev/`：启动/构建脚本、手工检查与探针；`dev/deps.sexp` 记录三个 checkout 的 pin。
- `documentation/`：当前有效的设计/使用文档，索引见其中 README。
- `run.sh` / `run.lisp`：应用入口与启动闭包。
- 同级目录：`eikonal.clim/`、`eikonal.harness/`，以及四个可安装包仓库
  （latex / pdf / ebib / loom）。
- 另有 `eikonal.knowledge/`（真实语料仓，`make real-corpus` 使用）。
- 包清单与构建：各系统 `.asd`、`Makefile`、包仓库的 `eikonal-package.sexp`；core 没有
  单独的 `eikonal-package.sexp`。

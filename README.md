# eikonal

eikonal 是一个用 Common Lisp 写的类 Emacs 编辑器：document 是连续的 Lisp 节点序列
（文本、富文本、图片、公式、链接、块），GUI 是 document 的投影；`.md` 与 `.eikon`
共用同一套 document 模型。

## 当前状态（2026-12-14）

- UD3 已完成：`eikonal.eikon`、`eikonal.math`、`eikonal.image`、`eikonal.sketch`
  都已并入 core。`eikonal.eikon` 是 core 必载文档栈；公式/图片/sketch 是可选内容
  子系统，由应用默认加载。
- 同级可安装包只剩四个：`eikonal.markdown`、`eikonal.latex`、`eikonal.pdf`、
  `eikonal.ebib`。旧 `eikonal.eikon` / `eikonal.math` checkout 已删除。
- Markdown 文档统一到 core 的唯一 `eikonal-document`；markdown 包的专属文档类与
  重复表格/块结构命令已删除，表格操作统一走 core 的 `table-*`。
- 聊天过程组是 eikonal 文档里的 `:chat-process-group` 可折叠块，折叠走通用
  block-fold 适配器；markdown 负责解析、lisp-mode 负责代码着色，chat 只保留消息
  语义与呈现。
- 每个仓库只保留本 README 一页简报；旧设计文档、任务日志、归档/历史、变更记录与
  迁移说明已清理。事实以源码、包清单和实际探针输出为准。

## 运行

前提：64 位 SBCL、Quicklisp、同级 `../eikonal.clim`（必需）、
`../eikonal.harness`（默认聊天后端）。SDL2 运行库见 `run.sh` 顶部注释。

```sh
./run.sh                         # 默认应用：核心 + 内容子系统 + 开发回路
./run.sh --no-dev                # 关闭自开发回路
EIKONAL_RUN=0 ./run.sh           # 只构建和加载校验，不开窗
EIKONAL_CONTENT=0 ./run.sh       # core 必载闭包，不加载公式/图片/sketch/样式
EIKONAL_PACKAGES=0 ./run.sh      # 关闭启动自动加载同级包
EIKONAL_CHAT=0 ./run.sh          # 不加载聊天后端
```

默认状态目录是 `~/.eikonal.d/`；测试或临时开发用
`EIKONAL_STATE_DIR="$PWD/.scratch/state-..."` 隔离。

## 构建与验证

```sh
make test         # 4 条核心检查 + document/typesetting/chat/focus 纯层套件
make test-fast    # 只跑纯层，秒级
make smoke        # 离屏 frame：打开/编辑/撤销/存盘
make core         # 重建 headless core 镜像
```

这些是按需探针，不是提交门禁。图形界面验收仍以真实窗口或离屏 frame 为准；
`dev/probes/` 下有按主题手动运行的探针。

## 目录

- `code/`：core 系统源码；`code/eikon/`、`code/math/`、`code/export/`、
  `code/document/`、`code/gui/clim-esa/`、`code/chat/` 等。
- `dev/`：启动/构建脚本、手工检查与探针；`dev/deps.sexp` 记录三个 checkout 的 pin。
- `run.sh` / `run.lisp`：应用入口与启动闭包。
- 同级目录：`eikonal.clim/`、`eikonal.harness/`，以及四个可安装包仓库。
- 包清单与构建：各系统 `.asd`、`Makefile`、包仓库的 `eikonal-package.sexp`；
  core 没有单独的 `eikonal-package.sexp`。

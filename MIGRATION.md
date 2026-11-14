# eikonal 收编与改名记录

这份文件记录 eikonal 是怎么来的。原来的 Second-Climacs 依赖一批分散在
`~/quicklisp/local-projects/` 下的独立仓库，本次把这些仓库合并进同一个仓库 eikonal，
代码直接铺开，命名统一加 `eikonal.` 前缀。合并之后不再保留子仓库的独立备份；
各上游历史用 `git fetch` 抓进本仓库，打上 `import/<名字>` 标签。
2026-10-25 两个相邻 checkout 也按系统名改了目录：`mcclim/` → `eikonal.clim/`，
`cl-deepseek-harness/` → `eikonal.harness/`；ASDF 系统名不变。版本组合见
[COMPATIBILITY.md](COMPATIBILITY.md)。

## 1. 来源与去处

| 上游仓库 | 现在位置 | 是什么 |
| --- | --- | --- |
| Second-Climacs | 仓库根 | 编辑器主体 |
| CLIM | [`../eikonal.clim/`](../eikonal.clim)（独立仓） | CLIM 实现、SDL2 后端与 SDL2 绑定（`sdl2/`） |
| cl-sdl2 | [`../eikonal.clim/sdl2/`](../eikonal.clim/sdl2) | SDL2 的 Lisp 绑定（2026-10-25 并回 CLIM 仓） |
| esclados | [`esclados/`](esclados) | ESA 应用框架 |
| text.editing | [`text-editing/`](text-editing) | 文本编辑操作协议 |
| typesetting | [`../eikonal.math/typesetting/`](../eikonal.math/typesetting/) | 数学排版引擎（已并入 math） |
| utilities.print-items | [`utilities/print-items/`](utilities/print-items) | 对象摘要打印库 |

TeXmacs 只在生成数学符号表时作只读参考，不入库、不参与构建。

2026-10-29（历史；DS1 P4 已整体删除，见 §2）：Cluffer 只**新增** `cluffer/document/` 与独立系统
`eikonal.cluffer.document`（按行缓存的 document 视图）；`cluffer/base/`、
`standard-line/`、`standard-buffer/` 等 upstream 文件未改，保持可合并。该系统的
依赖由 `eikonal.base` 指向它，不反向修改 `eikonal.cluffer.asd`。

## 2. 已删除的部件

收编时还带进过一批只服务于 Common Lisp 语言支持的仓库。语言支持在 2026-09-23
整体从树里删除，这些仓库随之删除：`eclector`、`incrementalist`、
`concrete-syntax-tree`、`trucler`、`spell`、`bitfield`、`utilities/print-tree`、
`cluffer-emacs-compatibility`。它们的历史仍在 `import/*` 标签里（`git tag -l 'import/*'`）。

2026-11-10（DS1 P4）：`cluffer/`（缓冲区协议库）与 `stealth-mixin/`（MOP mixin 工具）
随单一存储重构从 eikonal 删除；文件元数据成为 `base:buffer` 的槽，正文存储统一到
document 节点树。历史仍在 `import/*` 标签里。

同日曾把 Cluffer 拆成同级 checkout `../cluffer/`（内容取自 eikonal 的 `2a48c89^`），
供 `eikonal.clim` 的 Edward input editor 使用。2026-11-10 的 CL1 之后，
eikonal.clim 改用树内 `eikonal.clim.line-buffer`，同级 `../cluffer` 已删除；
两棵树都不再依赖 Cluffer。

## 3. 改名规则

- **系统名**一律加 `eikonal.` 前缀，原来的 `-` 与 `/` 分层改成 `.`；ASDF 次级系统保留
  `/`（例如 `eikonal.clim.sdl2/base`）。
- **包名**一律加 `eikonal.` 前缀；`climi`、`climb`、`base`、`frame`、`utils` 等短别名
  是刻意保留的。
- **目录名**小写、词间用连字符（`text-editing/`）；`TeXmacs/` 是唯一例外。

细节与踩过的坑见 [STYLE.md](STYLE.md)。

## 3b. 文档后缀：`.eik` → `.eikon`

> 2026-11-14：`.eik` 后缀已退役，不再注册为文档格式；旧文件按纯文本打开，
> 改名为 `.eikon` 后可按对象结构读取。下面是当时的迁移记录。

P2.6 起新文档写 `.eikon`；旧 `.eik` 仍可打开，但只读 legacy，打开时提示另存，
不静默改名：

1. 打开旧 `.eik`，确认内容；
2. `M-x eikon-save-as`，默认文件名把后缀换成 `.eikon`；
3. 需要继续编辑时，另存后 session 会解除 legacy 只读；
4. 旧 `.eik` 文件保持原样，是否删除由用户决定。

`.eikon` 是大小写不敏感后缀；格式与页面版本只由 eikon 包/页面 codec 决定，
math/link/image 包不判断后缀。

## 4. 状态

收编与改名已经完成，全树统一为 eikonal 命名（含 2026-10-25 的 checkout 目录改名）。
执行顺序（建目录搬文件、改系统名、改包名、
统一风格、修文档与路径）记录在 git 历史里。仓库工具只剩 [tools/check-style.py](tools/check-style.py)，
一次性迁移脚本与生成的名字映射表已删除（`git log` 可取回）。

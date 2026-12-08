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
| esclados | [`../eikonal.clim/esa/`](../eikonal.clim/esa) | ESA 应用框架（已迁入 CLIM 仓） |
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

## 3c. 页面操作符：`make-…` → 短名（2026-12-03）

`.eikon` 是页面，不是任意 Lisp：只有 `DEFINE-PAGE-OPERATOR` 登记过的函数会被求值。
2026-12-03 起页面操作符只登记短名（`block-page`、`math-formula`、`image`…）；
`make-…` 仍是 Lisp 构造器，但**不再是页面操作符**。

- 旧页面：`eikonal.knowledge` 的 888 个页面已迁移；读入旧写法时给占位。
  （2026-12-07 起退役告警已删，见下面的「窗口」。）
- 迁移命令（在目标 checkout 里，`../eikonal` 换成你的路径）：

  ```sh
  python3 ../eikonal/tools/migrate-page-dialect.py --root . --dry-run
  python3 ../eikonal/tools/migrate-page-dialect.py --root . --write --backup /tmp/pages
  grep -rn 'eikonal-use\|make-page-package' .   # 旧方言人工扫（2026-12-07 起没有扫描器）
  ```

- 回滚：页面语料在 git 里，`git revert` 迁移提交即可；迁移窗口内 wiki reader 仍认
  旧名，`make-…` 函数本身也没有删除，回滚不会丢构造器。
- 窗口：读入告警与 `*RETIRED-PAGE-OPERATORS*` / `RETIRED-PAGE-OPERATOR` 已于
  2026-12-07 删除（本项目当期不考虑历史兼容）；`tools/check-page-dialect.py`
  也随同日检查器清理删除。

## 3b. 文档后缀：`.eik` → `.eikon`（已退役）

> 2026-11-14：`.eik` 后缀已退役，不再注册为文档格式；旧文件按普通纯文本打开。
> 改名为 `.eikon` 后重新打开，才会按对象结构读取。

当前行为：

1. 打开旧 `.eik`：纯文本，不解析、不提示另存；
2. 文件保持原样，是否改名/删除由用户决定；
3. 需要继续编辑对象结构：把文件改名为 `.eikon`，重新打开；
4. `M-x eikon-save-as` 仍可另存，但它不再是打开旧文件的必需步骤。

`.eikon` 是大小写不敏感后缀；格式与页面版本只由 eikon 包/页面 codec 决定，
math/link/image 包不判断后缀。

## 3d. 聊天会话文件：`.lisp` → `.sexp`（2026-12-08）

> 只改后缀，格式不变：仍是 `(:version 2 :session …)` 的 Lisp 可读数据。

- `chats/<工作区>/<id>.lisp` → `<id>.sexp`；`workspace.sexp` 挂载记录不变。
- 旧 `.lisp` 会话文件不再被扫描；需要保留就手动改名。
- 扫描 `*.sexp` 时按文件名排除 `workspace.sexp`；`workspace` 这个会话 id 保留给记录。

## 4. 状态

收编与改名已经完成，全树统一为 eikonal 命名（含 2026-10-25 的 checkout 目录改名）。
执行顺序（建目录搬文件、改系统名、改包名、
统一风格、修文档与路径）记录在 git 历史里。一次性迁移脚本与生成的名字映射表
已删除（`git log` 可取回）；2026-12-07 起仓库不再带检查器。

## 5. HX1：`eikonal.link` 并入 core（2026-11-27）

`eikonal.link` 不再是对等 checkout：它的数据、CLIM 渲染、查询与每窗命令合并进
`eikonal/code/gui/clim-esa/base/hyperlink-*.lisp`，由 `eikonal.editor.base` 默认构建，
包名 `eikonal.hyperlink`。`eikonal.link` 仓库已删除（工作树 + 历史快照在
`documentation/archive/2026-11-HX1-eikonal-link-repo.tar.gz`），
`eikonal-package.sexp`、安装清单、运行时包登记与 `check-package-repos.sh` 里的条目一并
删除。旧类/构造器/命令不再存在，`.eikon` v1 页面写新构造名；旧名字页面按 EF1 的缺
provider 路径落占位，不做迁移。

同一批把 `document-reference` 全链改名 `cross-reference`（`make-cross-reference`、
`cross-reference-entry`、`cross-reference-index`、`eikon-insert-cross-reference` …），
`C-c C-x` 等键位不变。

## 6. SM1：`eikonal.smex` 并入 core（2026-12-01）

`eikonal.smex` 不再是对等 checkout：M-x 增强选择器移到 `eikonal/code/smex/`，
系统名与包名保留 `eikonal.smex`，由 `eikonal.editor` 伞系统默认加载。它没有
`eikonal-package.sexp`、不做运行时包登记，也不参与 `package-install` /
`package-load` / 推荐包集。历史与次数仍落 `~/.eikonal.d/smex.sexp`，状态文件格式
不变，用户配置无需迁移。

`eikonal.smex` 仓库已删除（工作树 + git 历史快照在
`documentation/archive/2026-12-SM1-eikonal-smex-repo.tar.gz`），
`dev/probes/check-package-repos.sh`、`dev/package-workspace.lisp`、xref 同级目录表
与包索引里的条目一并删除（八个同级 checkout 变七个）。M-x 的 provider 协议本身
不变，仍可用 `uninstall-smex-provider` 摘掉并回落到核心迷你缓冲选择器。

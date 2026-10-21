# eikonal 收编与改名记录

这份文件记录 eikonal 是怎么来的。原来的 Second-Climacs 依赖一批分散在
`~/quicklisp/local-projects/` 下的独立仓库，本次把这些仓库合并进同一个仓库 eikonal，
代码直接铺开，命名统一加 `eikonal.` 前缀。合并之后不再保留子仓库的独立备份。
各上游的历史用 `git fetch` 抓进本仓库，打上 `import/<名字>` 标签。

## 1. 来源与去处

| 上游仓库 | 现在位置 | 是什么 | 处理 |
| --- | --- | --- | --- |
| Second-Climacs | 仓库根 | 编辑器主体 | 内容直接铺在根下 |
| CLIM | [`../clim/`](../clim) | CLIM 实现与 SDL2 后端（由 McCLIM 修改而来） | 先挪入，2026-10-07 又移出为独立仓 |
| cl-sdl2 | [`sdl2/`](sdl2) | SDL2 的 Lisp 绑定 | 自 Quicklisp 分发复制，无 git 历史 |
| esclados | [`esclados/`](esclados) | ESA 应用框架 | 挪入，本地有改动 |
| cluffer | [`cluffer/`](cluffer) | 缓冲区协议库 | 挪入 |
| text.editing | [`text-editing/`](text-editing) | 文本编辑操作协议 | 挪入 |
| stealth-mixin | [`stealth-mixin/`](stealth-mixin) | stealth mixin 类工具 | 挪入 |
| typesetting | [`typesetting/`](typesetting) | 数学排版引擎 | 挪入 |
| utilities.print-items | [`utilities/print-items/`](utilities/print-items) | 对象摘要打印库 | 挪入 |
| TeXmacs | [`TeXmacs/`](TeXmacs) | 参考实现 | 只读，不改名 |

上游地址可参考 `sdl2/README.md`、`get-dependencies.sh` 与各项目的 `.asd`。编辑器本体是
原 Second-Climacs 的直接延续，本地改动快照在
[documentation/local-changes/](documentation/local-changes)。

## 2. 已删除的部件

收编时还带进过一批只服务于 Common Lisp 语言支持的仓库。语言支持在 2026-09-23
整体从树里删除，这些仓库随之删除。

```
eclector                    incrementalist              concrete-syntax-tree
trucler                     spell                       bitfield
utilities/print-tree        cluffer-emacs-compatibility
```

它们的历史仍在 `import/*` 标签里，可以随时取回。

```sh
git tag -l 'import/*'
git show import/eclector
```

## 3. 改名规则

**系统名** 一律加 `eikonal.` 前缀，原来的 `-` 与 `/` 分层改成 `.`。ASDF 次级系统
必须保留 `/`，只有 `.asd` 里定义的「主系统名/xxx」形式才有效，例如
`eikonal.clim.sdl2/base`。

**包名** 一律加 `eikonal.` 前缀。短别名（`climi`、`climb`、`base`、`frame`、
`utils` 等）是刻意保留的。

**目录名** 一律小写，词间用连字符，例如 `text-editing/`。唯一例外是 `TeXmacs/`，
它保持上游原样。

**环境变量与缓存** 用 `EIKONAL_EXTENSIONS`、`EIKONAL_RUN` 与 `_eikonal-fasl/`。

细节与踩过的坑见 [STYLE.md](STYLE.md) 第 3 节与第 5 节。

## 4. 工具链

| 脚本 | 作用 |
| --- | --- |
| `tools/import-history.sh` | 把各子仓库的历史 fetch 进本仓库，打 `import/<名字>` 标签 |
| `tools/move-in.sh` | 把各项目搬进 eikonal 并清掉子仓库的 `.git` |
| `tools/inventory.py` | 扫描全树，生成 `inventory.txt`（系统、包、昵称清单） |
| `tools/make-migration.py` | 依据 `inventory.txt` 生成完整的名字映射表 |
| `tools/rename-systems.py` | 改系统名 |
| `tools/rename-packages.py` | 改包名 |
| `tools/lowercase-dirs.py` | 目录名小写化 |
| `tools/drop-eikonal-prefix.py` | 目录名去掉 `eikonal.` 前缀 |
| `tools/rewrite-package-refs.py`、`rewrite-package-designators.py` | 改包前缀引用与包指示符 |
| `tools/drop-compat-nicknames.py` | 删兼容用昵称 |
| `tools/find-stale-package-refs.py` | 查漏网的旧包名 |
| `tools/check-style.py` | 风格检查，见 `STYLE.md` |

完整的名字映射表由 `tools/make-migration.py` 生成到
[documentation/rename-map.md](documentation/rename-map.md)，列出每个旧系统名与旧包名
对应改成了什么。

## 5. 状态

收编与改名已经完成，全树统一为 eikonal 命名，是一个仓库。执行顺序是建目录搬文件、
改系统名、改包名、统一风格、再修文档与路径，每一步单独提交，出问题可单独回退，
记录在 git 历史里。
# MG1 · eikonal.image 并入 eikonal.eikon

> 状态：**completed**（2026-12-03）。
> 目标：把同级 checkout `../eikonal.image/`（独立可安装运行时包）并入
> `eikonal.eikon`，让图片子系统随 `eikon` 包分发。
> 非目标：不改 `image-object` 的类/接口、不改 `.eikon` 里的图片形式、不把 Lisp 包名
> 或 ASDF 系统名改成 `eikonal.eikon.*`。

## 0. 一句话

图片对象不再需要单独 checkout、清单或 `M-x load-package image`：源码在
`eikonal.eikon/image/`，系统定义 `eikonal.image.asd` 在包目录顶层，`eikon` 清单的
`:systems` 含 `eikonal.image`；`M-x load-package eikon` 就带上图片与绘图。系统名和
Lisp 包名仍是 `eikonal.image`，`eikonal.pdf`、`eikonal.markdown` 和 core 聊天的
可选 APNG 都按这个名字加载，接口不变。

## 1. 决策

1. **保留包名与系统名**：`eikonal.image` 既是 Lisp 包名也是 ASDF 系统名；合并的只是
   "独立可安装包"这一层。`.eikon` 页头的 `;;; eikonal-requires: eikonal.image`
   仍然有效（page whitelist 按包名判断 provider）。
2. **一个可安装包、两个 ASDF 系统文件**：`eikonal.eikon/eikonal.image.asd` 是顶层
   `.asd`（包管理器只登记包目录顶层的系统定义），组件在 `image/` 子目录；
   `eikonal.eikon.asd` 继续 `:depends-on ("eikonal.image")`。
3. **清单合并**：删除 `image` 清单；`eikon` 清单去掉 `("image" ">=0.1")` 依赖，
   `:systems` 增加 `eikonal.image`，并吸收原 image 清单的 14 条命令
   （`edit-image-*`、`insert-image`、`image-open`、`reload-image`、
   `*animation-at-point`、`insert-drawing` 等）。
4. **运行时登记合并**：删除 `image.lisp` 里的
   `define-runtime-package "image"` 与 `register-package-lifecycle "image"`；
   命令清单并进 `commands.lisp` 的 `define-runtime-package "eikon"`，
   teardown 追加 `:image` kind、Markdown 图片 resolver 与两种缓存的清理。
   这样 `package-unload "eikon"` 会一并摘干净；不再存在名为 `image` 的运行时包。
5. **测试随源码走**：`tests/check-image*.lisp` 与 `tests/fixtures/` 移入
   `eikonal.eikon/tests/`；新增 `tests/check-eikon-package.lisp` 验证清单/运行时
   登记一致、没有独立 image 包、kind 归属仍是 `eikonal.image`。
6. **仓库归档**：`eikonal.image` 完整工作树（含 git 历史，HEAD `c7c2b16`）归档为
   `2026-12-MG1-eikonal-image-repo.tar.gz`，原 checkout 删除。

## 2. 落地

- 源码：`eikonal.image/{packages,provider,svg,animation,apng,image,dsl}.lisp` →
  `eikonal.eikon/image/`；新增顶层 `eikonal.image.asd`（系统版本 1.0.0）。
- 测试：6 个 `check-image*.lisp` + `fixtures/` → `eikonal.eikon/tests/`；
  `check-image.lisp` 里针对独立清单的断言改为 eikon 清单断言
  （`:systems` 含 `eikonal.image`、不再 require image、14 条命令仍定义）。
- 清单/登记：`eikonal-package.sexp` 与 `commands.lisp` 同步成 46 + 14 = 60 条命令；
  `:requires` 只剩 math。
- Makefile：`dist` 复制 `image/`；测试仍由 `TESTS := tests/check-*.lisp` 自动纳入。
- 跨包引用：`eikonal.pdf` 的 `.asd` 仍依赖 `eikonal.image`；`eikonal.markdown`
  测试的显式 `load-asd` 路径改到 `eikonal.eikon/eikonal.image.asd`。
- 文档：包索引 7 → 6；`documentation/image.md` 的加载/落点/依赖、`status.md`、
  `architecture.md`、`api-stability.md`、`extending.md`、`help-system.md`、
  `restore-drill.md`、`COMPATIBILITY.md`、`eikon-mode.md` 与
  `dev/checks/check-api-surface.lisp`（扫描 7 → 6 个包）同步；包列表脚本
  （`dev/package-workspace.lisp`、`check-package-repos.sh`、`build-package-archive.sh`、
  `check-package-archive.lisp`、`code/package/report.lisp`、`xref-data.lisp`）去掉 image。

## 3. 出口判据与结果

1. `eikonal.image` 不再是独立可安装包/清单/运行时包 —— **满足**（`find-runtime-package
   "image"` 为 NIL；`eikonal.eikon` 是唯一带 image 命令的清单）。
2. 系统名/包名不变，pdf/markdown/core 的加载点不改接口 —— **满足**。
3. `M-x load-package eikon` 带上图片；`package-unload "eikon"` 撤 `:image` kind、
   Markdown resolver 与缓存 —— **满足**（`check-eikon-package`）。
4. 包索引七 → 六，后续同级包脚本不再找 `eikonal.image` —— **满足**。

## 4. 验证

- `eikonal make test`：核心 380/0（`check-api-surface` 改为扫描六个包后重新绿）。
- `eikonal.eikon make test`：book 67/0、cross-reference 23/0、figure 20/0、
  format 39/0、image-formats 9/0、mode 95/0、**package 11/0（新增）**、
  page-package 16/0、style 26/0、surface 28/0；`check-eikon-include` 仍是合并前
  既有的 document-boundary 红（2026-12-01 AT1 记录过），与本次无关。
- 图片测试：`check-image-cache` 16/0；`check-image-provider` 跑到 38 项、其中
  2 项因本机缺可选后端 `eikonal.clim.bitmaps`（opticl 不在 Quicklisp dist 里）失败，
  与合并前的 checkout 同因同数；`check-image` / `check-image-apng` /
  `check-image-async` / `check-image-render` 在本机同样因缺 bitmaps 提前退出
  （依赖真实 PNG 解码），未在本次环境内验证；有 opticl 的机器上应恢复原状。
- `EIKONAL_RUN=0 ./run.sh`：BUILD-OK + CORE-IS-LANGUAGE-NEUTRAL（核心仍不加载
  eikonal.image）；`make smoke` 5/0（offscreen 开/编辑/撤销/存盘）。
- `dev/package-workspace` 探针：`load-package "eikon"` 后 `eikonal.image` 已加载、
  运行时描述符有 60 条命令、`find-runtime-package "image"` 为 NIL；
  `package-unload "eikon" :force t` 后 `:image` document kind 已撤销。
- `eikonal.pdf` 的 `check-pdf-image-provider`：8/0（`:PDF` provider 仍登记在同一个
  `eikonal.image:image-object` 上）。
- `eikonal.markdown` 的 `check-markdown`：61/0（显式 `load-asd` 改到
  `eikonal.eikon/eikonal.image.asd`；image resolver 仍由图片子系统注册）。

## 5. 回滚

解开 [2026-12-MG1-eikonal-image-repo.tar.gz](2026-12-MG1-eikonal-image-repo.tar.gz)，
把 `eikonal.image/` 放回工作区父目录；它自带的 `.asd`/清单仍是原来的独立包形态。
`eikonal.eikon/` 里需要删除 `image/`、`eikonal.image.asd`、移回
`tests/check-image*`，并把清单/`commands.lisp` 的 image 命令与 teardown 拆回，
否则同名 ASDF 系统会冲突。

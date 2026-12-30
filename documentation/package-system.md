# 包系统（eikonal.package）

> 状态：current；最后核对：2026-12-30。实现：`code/package/`（系统
> `eikonal.package`）；界面在 `code/gui/clim-esa/` 的 `packages*.lisp`。包测试用
> `make packages`（六个运行时包，含 knowledge 子包）与
> `make -C ../eikonal.knowledge test`（knowledge 子包）。清单版本见
> [package-index.md](package-index.md)；主题见
> [theme.md](theme.md)，运行时扩展见 [extending.md](extending.md)。

## 0. 一句话

**ASDF 负责构建，`eikonal.package` 负责已安装包的运行时清单/加载，以及 Emacs
`package.el` 式的「归档 → 版本约束 → 依赖事务 → 安装目录 → 升级/删除」。** 一个
`package-desc` 同时描述分发与运行时字段；安装（install）与激活（load）是两步。

不做：HTTP 归档、tar/el 包（只支持本地目录归档）；签名校验；ASDF unload（删除只摘运行时
注册与安装目录）；autoload 生成；`package-vc`/从 git 安装；锁文件只做「已安装快照 + 漂移
报告」，不参与依赖求解、不钉版本；不做 tabulated-list 完整 package-menu（包菜单是文本
缓冲区 + 标记）。

## 1. 分层与清单

```
归档（目录 / archive-contents.sexp）
        │  读清单，只登记元数据
        ▼
eikonal.package：版本、约束、依赖图、事务、安装目录、selected
        │  装完后
        ├─ ASDF: 注册安装目录里的 .asd（load-asd / central-registry）
        └─ 运行时表: 发现 eikonal-package.sexp，但不加载代码
                    │
                    ▼
           package-load → ASDF:load-system
```

ASDF 管编译与系统依赖；`eikonal.package` 管哪些版本存在、装哪个、依赖怎么排、装到哪、
怎么删，以及运行时清单、API 版本、生命周期与加载；`eikonal.theme` 管 face 与主题（主题
包是带主题文件、没有运行时系统的包）。安装不自动激活：装完仍是 `:declared`，要
`M-x load-package` 或启动自动加载。与 Emacs 的对应大致同名（`package-desc`、
`package-archives`、`package-install`、`package-load`、`package-delete`、
`package-upgrade`、`list-packages`、`describe-package` 等）。

包目录里找 `eikonal-package.sexp`；没有 `:systems` 的清单是主题/数据包：

```lisp
(:name "my-lang" :version "1.0.0" :api-version 15
 :description "My language mode"
 :systems ("eikonal.my-lang") :entry-system "eikonal.my-lang"
 :requires ()
 :provides (:modes ("my-mode") :file-types ("mylang")))
```

核心内容子系统（例如 `code/markdown/` 的 `eikonal.markdown`）不走包系统，没有清单、
不进入归档。

包管理器关心的键：

| 键 | 必填 | 说明 |
| :--- | :--- | :--- |
| `:name` / `:version` | 是 | 小写包名；点分数字，可带 `alpha`/`beta`/`pre`/`rc`/`snapshot` |
| `:requires` | 否 | `(("base" ">=1.0") ...)`；字符串或符号表示任意版本 |
| `:systems` / `:themes` | 否 | 包带来的 ASDF 系统 / 主题名 |
| `:kind` | 否 | `:runtime` / `:theme` / `:bundle` / `:data`，不写按内容推断 |
| `:summary` / `:description` | 否 | 列表和 describe 用 |
| `:modes` / `:file-types` | 否 | 诊断用；实际注册仍由包自己 `define-mode` |
| `:commands` | 否 | **不是诊断**：卸载时按它摘命令；由 `dev/tools/gen-package-manifest-commands.py` 生成/核对 |
| `:api-version` | 否 | 运行时由 `eikonal.package` 加载器校验 |

主题包示例见 `code/themes/eikonal-dark/eikonal-package.sexp`（`:kind :theme` +
`:themes`）；也可带运行时系统（`:kind :bundle`）。

## 2. 归档

无 `archive-contents.sexp` 时扫描归档根的**直接子目录**，带清单的子目录就是一个包；归档
根自己就是包目录也认。索引格式 `(:format 1 :packages ((:name ... :directory "app-1.0.0")))`；
`package-refresh-contents` 读索引，若 `:directory` 里有清单则以清单为准（索引只是目录
指针）。索引和清单都按数据读：`*read-eval*` 绑 `NIL`，`*package*` 绑 `KEYWORD`。

默认归档：`builtin` = `code/themes/`（优先级 0），用户归档
`~/.eikonal.d/archives/<name>/`（10），环境 `EIKONAL_PACKAGE_ARCHIVE_PATH`（冒号分隔，20）。
内置归档只扫 `code/themes/`，不维护第二份索引；内置主题在列表里标 `builtin`，不会安装到
用户目录。运行时包来自同级 checkout、`eikonal.knowledge` 子包、安装目录或
`EIKONAL_PACKAGE_PATH`。`code/fold/` 是
核心系统源码目录，不是归档：没有 `eikonal-package.sexp`，不注册到包系统。

## 3. 版本与依赖

`1.2 < 1.10`；`1.2.0 == 1.2`；`1.0.0-rc1 < 1.0.0`。约束写在依赖里（如
`:requires (("base" ">=1.0") ("theme-base" "1.2.0") ("util" "<2.0"))`）。规则：已安装且
满足约束的依赖优先复用；否则取归档里满足约束的最高版本；内置主题随时可用，不复制到用户
目录；同名依赖再次出现时检查已选版本，不满足就回溯其他版本，全部失败才报冲突；成环报
`package-cycle-error`（拓扑排序阶段，不留半成品）；缺依赖报 `package-dependency-error`。
`package-compute-transaction` 的列表**依赖在前**，显式请求的包在后。

## 4. 安装事务、锁与启动

安装复制目录时跳过 `.git/`、`_eikonal-fasl/`、`dist/`。目录默认
`~/.eikonal.d/packages/<name>-<version>/`，同处放 `selected.sexp` 与
`package-lock.sexp`。事务：解析整笔事务 → 复制到 `.staging-<时间>-<随机>/` → 在暂存目录
重读清单校验名字/版本 → 同版本存在时先备份旧目录再移入新目录 → 登记 ASDF（`load-asd` +
central registry）与扩展清单 → 重扫安装目录 → 成功后才删旧版本与备份。任一步失败：删除
已移入的新目录、恢复备份、删暂存、恢复内存已装表与 selected，最后抛
`package-install-error`。

`selected.sexp`（`(:format 1 :selected ("app"))`）：只有用户显式安装的包进入 selected，
依赖不自动进入；删除包会从中移除。

`package-lock.sexp` 是已安装表的**快照**，不是第二个数据库：安装状态仍以
`<package-directory>/<name>-<version>/` 为准。用于发现版本/依赖漂移、缺包和禁用包；不参与
依赖求解、不钉版本。字段：`:format 1`、`:generated`（本地时间 + 时区）、`:packages`（每项
至少 `:name`/`:version`/`:systems`/`:requires`，按包名排序；主题/数据包 `:systems` 为空）。
空安装目录也写 `:packages nil` 的锁。写入用同目录 `.package-lock-*.tmp` 再 rename。安装/
重装/升级/删除成功后自动刷新；刷新失败只 warn，不回滚事务。内置主题不进入锁。读锁用
`package-read-lock`（格式不对抛 `package-lock-error`），核对用 `package-verify-lock`
（返回 `package-lock-report`，状态 `:ok` / `:missing` / `:stale` / `:invalid`；问题 kind
有 `:version-mismatch`、`:requires-mismatch`、`:systems-mismatch`、`:missing-package`、
`:missing-lock-entry`、`:disabled-package`）。

`package-startup` 在 `package-initialize` 之后、自动加载之前调 `package-check-lock`：缺锁
文件打印 `status=missing`；一致打印 `status=ok packages=N`；漂移/缺包/禁用/坏锁打印
`status=stale`（或 `invalid`）与逐条 `WARNING: ...`，**继续启动**，也不阻止自动加载；被
禁用的包即使被跳过也在报告中点名。`run.lisp` 会 muffle warning，所以检查直接写标准输出。
`M-x package-write-lock` 手动重写；`M-x package-verify-lock` 只检查并打开报告窗口。

## 5. 初始化、运行时与自动加载

`package-initialize`：扫描 `<package-directory>/*/` 读清单填 `*package-alist*`；把每个
包的 `.asd` 用 `asdf:load-asd` 注册并推进 `asdf:*central-registry*`（只定义系统）；调
`discover-packages` 扫包目录登记运行时清单（不加载代码）；读 `selected.sexp`。包系统加载时
也会先扫描内置包与安装目录，所以未调 `package-initialize` 时 `package-load` 也能按名找到
包。

运行时包的**禁用状态**另存 `~/.eikonal.d/runtime-packages.sexp`（只记名字）：
`load-runtime-package-state` 在发现前读它；`disable-package` / `enable-package` /
`unload-package` 更新并原子写回。

编辑器启动（init-file 之后，包系统已加载时）调用 `package-startup`：

1. `package-initialize`；
2. `package-check-lock`（缺锁提示；漂移/缺包/禁用写 `WARNING` 但不阻断）；
3. 读 `auto-load.sexp` 的 `:mode`（默认 `:selected`），可用
   `EIKONAL_PACKAGE_AUTO_LOAD=none|selected|all` 临时覆盖（`run.sh` 默认导出空值，等同
   未设；显式设置才覆盖 `auto-load.sexp`）；`selected` 加载 `selected.sexp` 的包，`none` 只初始化，
   `all` 递归加载 `EIKONAL_DIRECTORY` / `EIKONAL_PACKAGE_PATH` 下所有运行时包（冷启动多
   几十秒）；每个包先递归加载其 `:requires`。`EIKONAL_PACKAGE_PATH` 默认是**工作区根**
   （`run.sh` 的 checkout 上一级）；默认目录与它不同时，`run.sh` 把默认目录也加进该路径；
   另外（仅在 `EIKONAL_PACKAGE_PATH` 没有显式设置时）`run.sh` 会把存在的
   `$workspace_root/eikonal.knowledge` 与 `$EIKONAL_DIRECTORY/eikonal.knowledge` 也加进
   该路径：`eikonal.knowledge` 是 monorepo，ebib/wiki/rag 的清单在 checkout 根下一层，
   而 `discover-packages` 只扫目录自身及直接子目录
   （`code/package/manifest.lisp:116-129`）；
4. 被禁用的包（`runtime-packages.sexp`）永远跳过。单个包加载失败会中止本次自动加载，
   由启动边界 `run-package-startup` 记录一条用户可见 `:package/load`（见
   [error-surface.md](error-surface.md)），编辑器继续启动。

`M-x set-package-auto-load-mode` 修改并落盘。退出开关：`EIKONAL_PACKAGES=0` 跳过包启动
（不自动加载运行时包；包系统代码仍经 `eikonal.api` 在 core 闭包里）；
`EIKONAL_PACKAGE_AUTO_LOAD=none` 只初始化不加载包；`selected` 只看 selected 列表。
`make test` 的构建闭包加载 `eikonal.package` 但不跑 `package-startup`，`EIKONAL_RUN=0 ./run.sh`
也不开窗、不跑包启动钩子。清单里的 `:commands` 在卸载时从所有已登记命令表摘掉（含菜单/按键），
是按名字的最好努力，ASDF 代码仍在镜像里。

## 6. 主题包

主题包没有 `:systems`、只有 `:themes`（目录含 `eikonal-package.sexp` 与主题 lisp）。安装
后 `theme-load-path` 会看到安装目录，于是 `package-install` 后可直接 `load-theme`。

## 7. 命令与条件

命令：`M-x list-packages`（刷新归档并打开可标记包菜单：i/d/U/u/x/g/RET/q）、
`refresh-package-contents`、`install-package`、`load-package`、`unload-package`（有已加载
依赖者时拒绝，强制用 `package-unload ... :force t`）、`install-recommended-packages`
（latex/ebib/pdf；loom 依赖外部 CAS，暂不推荐）、`delete-installed-package`、
`upgrade-package`、`describe-package`、`set-package-auto-load-mode`、`package-write-lock`、
`package-verify-lock`。命令菜单的交互键均已绑定到 CLIM 命令表。

条件：`package-manager-error`（基类，避开 CL 的 `PACKAGE-ERROR`）；它的子类
`package-not-found-error`、`package-version-error`、`package-dependency-error`、
`package-delete-error`（有已安装包依赖且无 `:force`）、`package-install-error`（事务失败
并已回滚，带 cause）。另有直接继承 `error` 的 `package-cycle-error`（带 chain）、
`package-lock-error`（带 file/reason）、`package-disabled-error`（加载被禁用包时，带 name）。

## 8. 测试

`dev/probes/check-package-repos.sh` 逐个跑六个运行时包的 `make test`（顶层
pdf/latex/loom 与 `eikonal.knowledge` 的 ebib/wiki/rag；手动，包位置来自
`dev/package-locations.tsv`）；也可用 `make -C ../eikonal.knowledge test`。锁文件的
round-trip、漂移与原子写未纳入 `make test`，改锁相关代码时按 §4 手工验。

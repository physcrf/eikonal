# 包系统（eikonal.package）

> 状态：current；最后核对：2026-12-04（自动加载缺省 `:selected`、退役工作区审计复核；清单 1.0.0、推荐集去 link、check-packages/check-package-lock 退役）。
> 实现：`code/package/`（系统 `eikonal.package`），界面在 `code/gui/clim-esa/` 的
> `packages.lisp` / `packages-menu.lisp` / `packages-menu-commands.lisp` /
> `packages-document.lisp` / `packages-commands.lisp`。包测试用 `make packages`；原工作区
> 审计 `dev/audits/check-package-workspace.lisp` 已随 GT1 删除。
> 主题见 [theme.md](theme.md)，运行时扩展见 [extending.md](extending.md)。

## 0. 一句话

**ASDF 负责构建，`eikonal.package` 同时负责一个已安装包的运行时清单/加载和 Emacs
`package.el` 式的「归档 → 版本约束 → 依赖事务 → 安装目录 → 升级/删除」。**
一个 `package-desc` 同时描述分发与运行时字段；安装（install）与激活（load）仍是两步。
它不替代 ASDF，也不重写包格式。

## 1. 目标与边界

### 1.1 要做的

- 一个包目录带一份清单：名字、版本、说明、依赖、系统、主题、模式、文件类型；
- 目录归档：内置 `code/themes/`，同级 checkout 与用户
  `~/.eikonal.d/archives/<name>/`，`EIKONAL_PACKAGE_ARCHIVE_PATH`；
- 可选 `archive-contents.sexp` 索引；没有索引就扫描子目录；
- 版本比较与 `>=` / `<=` / `>` / `<` / `=` / `!=` 约束；
- 依赖解析：依赖先装、选满足约束的最高版本、冲突时回溯换版本，成环/缺依赖明确报错；
- 安装事务：先复制到暂存目录并校验，全部成功才移入最终目录；失败回滚；
- 已安装表以目录为准；`selected.sexp` 记用户显式安装的包；
- `package-lock.sexp` 记已安装快照；安装/升级/删除后原子刷新，启动时只报告漂移；
- 启动时默认自动加载 `:selected`（只加载显式选择的包，H2 Q2.1 A），也可配置为 `:none` / `:all`（`auto-load.sexp`）；
- 运行时包和主题包都能装；主题包安装后 `load-theme` 立刻能看见；
- `M-x list-packages` 打开可标记的包菜单，支持批量安装/删除/升级；
- `M-x install-package` / `load-package` / `unload-package` / `delete-installed-package` /
  `upgrade-package` / `describe-package` 仍可按名字操作。

### 1.2 明确不做（当前阶段）

- 不做 HTTP 归档与 tar/el 文件：只支持本地目录归档（NFS/内网共享也可以）；
- 不做签名校验与信任模型：包就是用户权限下的 Lisp 代码；
- 不做 ASDF 的 unload：删除只摘运行时注册与安装目录，镜像里的代码仍在；
- 不做 autoload 生成：启动自动加载只是加载 selected/all 包，不生成 Emacs autoloads；
- 不做 `package-vc` / 从 git 直接安装；
- 锁文件第一版只做「已安装快照 + 漂移报告」，不参与依赖求解，也不钉死版本；
- 不做 tabulated-list 的完整 package-menu；包菜单是文本缓冲区 + 标记。

## 2. 与 Emacs package.el 的对应

| Emacs | eikonal | 说明 |
| :--- | :--- | :--- |
| `package-archives` | `package-archives` / `*package-archives*` | 目录归档，不是 URL |
| `archive-contents` | `archive-contents.sexp` | 可选；没有就扫描目录 |
| `package-desc` | `package-desc` | 名字/版本/依赖/系统/主题/目录 |
| `package-archive-contents` | `package-archive-contents` | 包名 → 版本列表，高版本在前 |
| `package-alist` | `*package-alist*` | 已安装包名 → 描述符 |
| `package-user-dir` | `*package-directory*` | 默认 `~/.eikonal.d/packages/` |
| `package-initialize` | `package-initialize` | 扫描安装目录、登记 ASDF/扩展 |
| `package-refresh-contents` | `package-refresh-contents` | 重扫归档 |
| `package-installed-p` | `package-installed-p` | 可带版本约束 |
| `package-compute-transaction` | `package-compute-transaction` | 依赖在前 |
| `package-install` | `package-install` | 事务 + 回滚 + selected |
| `load` / `require` | `package-load` | 激活已安装/内置包；与安装分开 |
| `unload` | `package-unload` | 摘运行时注册；ASDF 代码仍在 |
| `package-delete` | `package-delete` | 有依赖者时拒绝 |
| `package-upgrade` | `package-upgrade` | 归档最高版本 |
| `package-reinstall` | `package-reinstall` | 同版本重装 |
| `package-selected-packages` | `*package-selected-packages*` | 落盘 `selected.sexp` |
| `describe-package` | `M-x describe-package` | 只读 document |
| `list-packages` | `M-x list-packages` | 可标记包菜单 |

## 3. 分层

```
归档（目录 / archive-contents.sexp）
        │  读清单，只登记元数据
        ▼
eikonal.package：版本、约束、依赖图、事务、安装目录、selected
        │  装完后
        ├─ ASDF: 注册安装目录里的 .asd（load-asd / central-registry）
        └─ 运行时表: 发现 eikonal-package.sexp，但**不加载代码**
                    │
                    ▼
           package-load → ASDF:load-system
```

- **ASDF**：系统怎么编译、依赖哪些系统。
- **`eikonal.package`**：哪些版本存在、装哪个、依赖怎么排、装到哪里、怎么删；
  同一个系统也管运行时清单、API 版本、生命周期与加载。
- **`eikonal.theme`**：face 与主题；主题包只是“带主题文件、没有运行时系统”的包。

安装**不**自动激活：`package-install` 装完一个运行时包后，包仍是 `:declared`，要
`M-x load-package`（或启动自动加载）才进镜像。

## 4. 包清单

包目录里找 `eikonal-package.sexp`。没有 `:systems` 的清单是主题/数据包，运行时发现器
会静默跳过，交给主题加载器或包管理器处理：

```lisp
(:name "markdown"
 :version "1.0.0"
 :api-version 13
 :description "Markdown 主模式"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown")))
```

包管理器关心的键：

| 键 | 必填 | 说明 |
| :--- | :--- | :--- |
| `:name` | 是 | 小写包名 |
| `:version` | 是 | 点分数字，可带 `alpha` / `beta` / `pre` / `rc` / `snapshot` |
| `:requires` | 否 | `(("base" ">=1.0") ...)`；字符串或符号表示任意版本 |
| `:systems` | 否 | 包带来的 ASDF 系统（运行时系统） |
| `:themes` | 否 | 包带来的主题名 |
| `:kind` | 否 | `:runtime` / `:theme` / `:bundle` / `:data`；不写就按内容推断 |
| `:summary` / `:description` | 否 | 列表和 describe 用 |
| `:modes` / `:file-types` | 否 | 诊断用；实际注册仍由包自己 `define-mode` |
| `:commands` | 否 | **不是诊断**：卸载时按它摘命令。由 `dev/tools/gen-package-manifest-commands.py` 从源码生成/核对 |
| `:api-version` | 否 | 运行时由 `eikonal.package` 的加载器校验 |

主题包示例（`code/themes/eikonal-dark/`）：

```lisp
(:name "eikonal-dark"
 :version "0.8.0"
 :kind :theme
 :summary "eikonal 的深色主题"
 :themes ("eikonal-dark"))
```

## 5. 归档

### 5.1 目录归档

```
my-archive/
  archive-contents.sexp        ; 可选
  app-1.0.0/
    eikonal-package.sexp
    eikonal.app.asd
  base-1.0.0/
    eikonal-package.sexp
    eikonal.base.asd
```

没有 `archive-contents.sexp` 时，扫描归档根的**直接子目录**；每个子目录带清单就是一个
包。归档根自己就是一个包目录时也认。

### 5.2 索引

```lisp
(:format 1
 :packages
 ((:name "app" :version "1.0.0" :kind :runtime
   :summary "app" :requires (("base" ">=1.0"))
   :systems ("eikonal.app") :directory "app-1.0.0")
  (:name "eikonal-dark" :version "0.1.0" :kind :theme
   :summary "深色主题" :themes ("eikonal-dark")
   :directory "eikonal-dark-0.1.0")))
```

`package-refresh-contents` 读索引；如果 `:directory` 里有清单，以清单为准（索引只是
目录指针）。索引和清单都按数据读：`*read-eval*` 绑 `NIL`，`*package*` 绑 `KEYWORD`。

### 5.3 默认归档

| 归档 | 位置 | 优先级 |
| :--- | :--- | :--- |
| `builtin` | `code/themes/` | 0 |
| 用户归档 | `~/.eikonal.d/archives/<name>/` | 10 |
| 环境 | `EIKONAL_PACKAGE_ARCHIVE_PATH`（冒号分隔） | 20 |

内置归档只扫描 `code/themes/`，不维护第二份索引；核心不再假设
`code/builtin-packages/` 存在，运行时包来自同级 checkout、安装目录或
`EIKONAL_PACKAGE_PATH`。`package-refresh-contents` 看到的包版本就是清单里的版本；
内置主题在列表里标 `builtin`，不会被安装到用户目录。

`code/fold/` 是核心系统 `eikonal.fold` 的源码目录，不是归档：没有
`eikonal-package.sexp`，不注册到包系统，也不会出现在 `M-x list-packages`。

## 6. 版本与依赖

```text
1.2 < 1.10
1.2.0 == 1.2
1.0.0-rc1 < 1.0.0
```

约束写在依赖里：

```lisp
:requires (("base" ">=1.0")
           ("theme-base" "1.2.0")     ; 精确
           ("util" "<2.0"))
```

依赖解析规则：

1. 已安装且满足约束的依赖优先复用；
2. 否则从归档里选满足约束的**最高版本**；
3. 内置主题视为随时可用，不复制到用户目录；
4. 同名依赖第二次出现时检查已选版本；不满足就**回溯**尝试其他版本，
   只有所有候选都失败才报版本冲突；
5. 成环在拓扑排序阶段报 `package-cycle-error`，不留半成品；
6. 缺依赖报 `package-dependency-error`。

`package-compute-transaction` 返回的列表**依赖在前**，显式请求的包在后。

## 7. 安装事务与目录

安装复制目录时跳过版本库与构建产物：`.git/`、`_eikonal-fasl/`、`dist/`；其余文件原样
复制。

安装目录默认 `~/.eikonal.d/packages/`，每个包装进 `<name>-<version>/`：

```
~/.eikonal.d/packages/
  app-1.0.0/
    eikonal-package.sexp
    eikonal.app.asd
  selected.sexp
  package-lock.sexp
```

步骤：

1. 解析整笔事务（依赖 + 实际请求）；
2. 把每个源目录复制到 `.staging-<时间>-<随机>/<name>-<version>/`；
3. 在暂存目录里重新读清单，校验名字/版本；
4. 同版本已存在时先把旧目录备份，移入新目录；
5. 登记 ASDF（`load-asd` + central registry）与扩展清单；
6. 重新扫描安装目录；
7. 成功后才删除旧版本与备份。

任何一步失败：删除已移入的新目录、恢复备份、删除暂存、恢复内存里的已装表与
selected 列表，最后抛 `package-install-error`。

`selected.sexp`：

```lisp
(:format 1 :selected ("app"))
```

只有用户显式安装的包进入 selected；依赖不自动进入。删除包会从 selected 里移除。

## 8. 锁文件

`package-lock.sexp` 是已安装表的一份**快照**，不是第二个安装数据库：安装状态仍以
`<package-directory>/<name>-<version>/` 目录为准。它用来发现版本/依赖漂移、缺包和
被禁用的包；第一版**不参与依赖求解**，也不把版本钉死。

```lisp
(:format 1
 :generated "2026-10-28T19:00:00+08:00"
 :packages
 ((:name "app" :version "1.0.0"
   :systems ("eikonal.app")
   :requires (("base" ">=1.0")))
  (:name "base" :version "2.0.0"
   :systems ("eikonal.audit.lock.base")
   :requires nil)))
```

- 位置：`<package-directory>/package-lock.sexp`，默认
  `~/.eikonal.d/packages/package-lock.sexp`；
- `:format` 是锁格式版本（当前 `1`）；`:generated` 是本地时间 + 时区偏移；
- `:packages` 每条记录至少 `:name` / `:version` / `:systems` / `:requires`，按包名
  排序；主题/数据包也记，`:systems` 为空；
- 空安装目录也会写一份 `:packages nil` 的锁，表示「确实检查过」；
- 写文件先写同目录 `.package-lock-*.tmp`，再 rename；写一半不会覆盖旧锁；
- `package-install` / `package-reinstall` / `package-upgrade` / `package-delete`
  成功后自动刷新；刷新失败只 warn，不回滚已经成功的安装事务；
- 内置主题随树发布，不复制到用户目录，因此不进入锁。

读锁用 `package-read-lock`，格式不对抛 `package-lock-error`。核对用
`package-verify-lock`，返回 `package-lock-report`，状态是 `:ok` / `:missing` /
`:stale` / `:invalid`；问题列表里的 kind 包括 `:version-mismatch`、
`:requires-mismatch`、`:systems-mismatch`、`:missing-package`（锁里有、安装目录里
没有）、`:missing-lock-entry`（已安装、锁里没有）和 `:disabled-package`。

### 8.1 启动检查

`package-startup` 在 `package-initialize` 之后、自动加载之前调用
`package-check-lock`：

- 缺锁文件：不报错，打印 `=== PACKAGE-LOCK status=missing ...（未生成锁文件）===`；
- 一致：打印 `status=ok packages=N`；
- 版本/依赖/系统不一致、缺包、禁用包、锁文件坏：打印 `status=stale`（或
  `invalid`）与逐条 `WARNING: ...`，**继续启动**，也不阻止自动加载；
- 缺包与禁用包都会点名：被禁用的包即使被自动加载跳过，也会在锁报告里出现。

`run.lisp` 会 muffle warning 条件，所以启动检查把报告直接写到标准输出，而不是只发
`warn`；这样默认启动也能看见漂移。`M-x package-write-lock` 可手动重写；
`M-x package-verify-lock` 只检查并打开报告窗口。

## 9. 初始化与运行时加载

`package-initialize`：

- 扫描 `<package-directory>/*/`，读清单，填 `*package-alist*`；
- 把每个包的 `.asd` 用 `asdf:load-asd` 注册，并把目录推进
  `asdf:*central-registry*`（只定义系统，不加载依赖）；
- 调 `discover-packages` 扫包目录，登记运行时清单（不加载代码）；
- 读 `selected.sexp`。

包系统加载时也会先扫描内置包与安装目录，所以即使还没调用 `package-initialize`，
`package-load` 仍能按名字找到已安装/内置包。

运行时包的**禁用状态**另存 `~/.eikonal.d/runtime-packages.sexp`（只记名字）：
`load-runtime-package-state` 在发现前读它，禁用的包重新登记后仍是禁用；`disable-package`
/ `enable-package` / `unload-package` 会更新并原子写回。

### 9.1 启动自动加载

编辑器启动时（init-file 之后）如果包系统已加载，会调用 `package-startup`：

1. `package-initialize` 扫描安装目录并登记 ASDF/运行时清单；
2. `package-check-lock` 核对锁文件：缺锁提示未生成；版本/依赖/系统漂移、缺包与
   禁用包写 `WARNING` 行，但不阻断启动（见 §8.1）；
3. 读 `auto-load.sexp` 的 `:mode`（默认 `:selected`），或由
   `EIKONAL_PACKAGE_AUTO_LOAD=none|selected|all` 临时覆盖（`run.sh` 只在显式设置时导出，
   不再写死 `all`，否则会压掉 `auto-load.sexp` 里的选择）；缺省 `selected`；显式 `all` 时递归加载 `EIKONAL_DIRECTORY` / `EIKONAL_PACKAGE_PATH` 下所有运行时包，
   冷启动会多几十秒；`selected` 只装显式选中的包，`none` 退出），
   `EIKONAL_PACKAGE_PATH` 默认是**工作区根**（`run.sh` 的 checkout 上一级，包就在那里的
   同级 checkout 里）；默认目录与它不同时（从工作区外面的目录启动），`run.sh` 把那个默认
   目录也加进这个路径，所以 `EIKONAL_DIRECTORY` 指向放着自己包的目录时照旧能发现；
4. `:selected` 加载 `selected.sexp` 里的包，`:all` 加载所有已发现运行时包（含同级
   checkout 与 `EIKONAL_PACKAGE_PATH` 里的包），`:none` 只初始化；每个包都会先
   递归加载它的 `:requires`，所以 selected 里的 `eikon` 会带出 `math/image`；
5. 被禁用的包（`runtime-packages.sexp`）永远跳过；单个包失败只 warn。

`M-x set-package-auto-load-mode` 修改并落盘这个模式。

退出开关：`EIKONAL_PACKAGES=0` 完全不加载包系统；`EIKONAL_PACKAGE_AUTO_LOAD=none`
只初始化不加载包；`selected` 只看 selected 列表。`make test` 的构建闭包不加载包系统；
`EIKONAL_RUN=0 ./run.sh` 显式设 `EIKONAL_PACKAGES=0`、
`EIKONAL_PACKAGE_AUTO_LOAD=none`，核心探针仍断言「editor 镜像不加载包」。

清单里的 `:commands` 在卸载时从所有已登记命令表里摘掉（含菜单/按键）；这是按名字
做的最好努力，ASDF 代码仍留在镜像里。

## 10. 主题包

主题包没有 `:systems`，只有 `:themes`：

```
demo-theme-1.0.0/
  eikonal-package.sexp
  demo-theme-theme.lisp
```

安装后 `theme-load-path` 会看到安装目录（主题加载器在包管理器加载时直接问
`package-directory`，没加载时回落到 `~/.eikonal.d/packages/`），于是：

```lisp
(eikonal.package:package-install "demo-theme")
(eikonal.theme:load-theme 'demo-theme)
```

主题包也可以带运行时系统（`:kind :bundle`），安装后既有主题也有运行时清单。

## 11. 命令

| 命令 | 作用 |
| :--- | :--- |
| `M-x list-packages` | 刷新归档并打开可标记包菜单（i/d/U/u/x/g/RET/q） |
| `M-x refresh-package-contents` | 重扫归档 |
| `M-x install-package` | 读包名，装依赖，进 selected |
| `M-x load-package` | 激活已安装/内置包（安装与加载分开） |
| `M-x unload-package` | 摘运行时注册；有已加载的依赖者时拒绝。M-x 入口不带 `:force`；要强制卸载用 Lisp 函数 `package-unload ... :force t` |
| `M-x install-recommended-packages` | 安装 markdown/latex/ebib/pdf 推荐集（loom 依赖外部 CAS 系统，暂不自动推荐） |
| `M-x delete-installed-package` | 删除已安装包；有依赖者时拒绝 |
| `M-x upgrade-package` | 升到归档最高版本 |
| `M-x describe-package` | 版本、状态、依赖、系统、主题、目录 |
| `M-x set-package-auto-load-mode` | 设置启动自动加载 :none / :selected / :all |
| `M-x package-write-lock` | 把当前已安装包写成 `package-lock.sexp` |
| `M-x package-verify-lock` | 核对锁文件；有差异时打开报告窗口 |

## 12. 条件

| 条件 | 何时 |
| :--- | :--- |
| `package-manager-error` | 包系统错误基类（避开 CL 的 `PACKAGE-ERROR`） |
| `package-not-found-error` | 归档/安装目录里都没有 |
| `package-version-error` | 约束不满足 |
| `package-dependency-error` | 缺依赖或没有满足版本的依赖 |
| `package-cycle-error` | 依赖成环，带 chain |
| `package-delete-error` | 有已安装包依赖它，且没有 `:force` |
| `package-install-error` | 安装事务失败并已回滚，带 cause |
| `package-lock-error` | 锁文件不存在、格式不对或记录无效，带 file/reason |

## 13. 测试

```sh
dev/probes/check-package-repos.sh   # 逐个跑同级包的 make test（手动，不是门禁）
```

跨仓的 `check-package-workspace` / `check-eikon-cross` / `check-auto-load` 已随 GT1
（2026-11-30）删除；`check-package-repos.sh` 现在只跑各包自己的测试脚本。原
`check-packages` / `check-package-lock` 已在 2026-11-23 退役；锁文件的 round-trip、
漂移与原子写当前没有独立自动检查，改锁相关代码时按本节手工验。

## 14. 后续（只在本地范围内）

- 依赖求解的候选排序/剪枝（现在回溯已经能换版本；锁文件只做快照，还不参与求解）；
- 锁文件的恢复/同步动作（当前只有 `package-write-lock` 重写，不做自动修复）；
- 本地归档索引校验/增量刷新；
- 包菜单的批量 load/unload 标记（当前批量 install/delete/upgrade）；
- 运行时 autoload 生成（不是启动自动加载）。

当前范围外：HTTP 归档、签名、tar/el 包、`package-vc`。

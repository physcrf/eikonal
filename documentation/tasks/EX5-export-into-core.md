# EX5 · 输出层归一：`eikonal.export` 收进 core（design）

> 状态：**done**（2026-12-08 开；EX5.0–5.4 完成 2026-12-09；EX5.5 后续不在本任务）。
> 来源：2026-12-08 关于「`eikonal.export` 是否该收进 eikonal 仓库」的讨论。
> 结论：按 **core 内部输出层**收进 `code/export/`，不注册成第七个可安装包。
> 相关：[README.md](README.md)（队列）、[../architecture.md](../architecture.md) §2.1、
> [../package-index.md](../package-index.md)、[../package-system.md](../package-system.md)、
> [../extending.md](../extending.md) §6.1、
> [`eikonal.export` README](../../../eikonal.export/README.md)、
> [EX1 归档](../archive/2026-11-archive-batch5.tar.gz)；
> 合并先例：[SM1](../archive/2026-12-archive-batch.tar.gz)、
> [HX1](../archive/2026-11-archive-batch5.tar.gz)、
> [MG1](../archive/2026-12-archive-batch.tar.gz)。

**一句话**：把同级 checkout `eikonal.export` 用 `git subtree` 挪进
`eikonal/code/export/`，保留 `eikonal.export` / `eikonal.export/latex` /
`eikonal.export/tests` / `eikonal.export/latex/tests` 四个系统名、懒加载与全部
API；只改路径、构建入口、文档与
归档状态，不改行为，也不把 export 测试升级成默认门禁。

---

## 0. 现状与证据

### 0.1 它现在不属于任何一类

| 类别 | 判据 | 例子 |
| :--- | :--- | :--- |
| 六个同级可安装包 | 有 `eikonal-package.sexp`、进包索引、有 API 版本闸与安装/加载路径 | markdown / math / eikon / pdf / ebib / latex |
| core 自带系统 | 没清单、随 core 分发，只有 ASDF 系统名 | `eikonal.lisp-mode`、`eikonal.rich-text`、`eikonal.fold`、`eikonal.smex`、`eikonal.hyperlink` |
| **`eikonal.export`** | **两边都不是** | 没有 `eikonal-package.sexp`，不在包索引，没有 mode/入口系统/API 闸；`README` 当时自述「不是可安装运行时包……随 eikonal 源码树使用」（迁移前口径） |

证据：

- 包索引开头即写「六个同级 checkout」，export 不在表里
  （[package-index.md](../package-index.md:1)）；而 export 自己的 README 还写
  「不在……七个包里」（[README.md](../../../eikonal.export/README.md:9-10)），
  两处数字已经漂了。
- export 仓库没有 `eikonal-package.sexp`；`git tag --list` 为空，两个运行系统的
  `:version` 与 core 一起钉在 `1.0.0`
  （[eikonal.export.asd](../../../eikonal.export/eikonal.export.asd)），
  不存在独立发布节奏。
- core 的包索引把 lisp-mode / rich-text / fold / smex / hyperlink 明列为
  「核心组件不在本表」；export 按依赖关系更接近这一类，却被放在仓外。

### 0.2 依赖单向，消费方已经在 core

`eikonal.export` 的 `:depends-on` 全部指向 core（或 core 的 CLIM checkout）：
`eikonal.clim`、`eikonal.clim.raster-image`、`eikonal.typesetting`、
`eikonal.typesetting.clim`、`eikonal.document`、`eikonal.theme`、`eikonal.base`、
`cffi`。`/latex` 再加 `eikonal.math`、`eikonal.image`、`eikonal.eikon`。
**没有一条反向边**，合进 core 不会造环，只多一个叶子层。

消费方：

| 消费方 | 方式 | 现文件 |
| :--- | :--- | :--- |
| core 窗格 SVG 导出 | 读取期不用符号，运行时 `asdf:load-system "eikonal.export"` + `find-symbol` | [document-export-commands.lisp](../../code/gui/clim-esa/document-export-commands.lisp:8-21) |
| core 公式 parity 工具 | 硬编码 `../eikonal.export/eikonal.export.asd` | [export-formulas.lisp](../../dev/tools/formula-parity/export-formulas.lisp:20) |
| `eikonal.eikon` 的 LaTeX 命令 | `find-package` 找 export，找不到退回自己的实现 | [export-latex.lisp](../../../eikonal.eikon/export-latex.lisp:742) |
| export 自己的测试/示例 | 写死 `../eikonal/dev/bootstrap.lisp` | [Makefile](../../../eikonal.export/Makefile:3)、[generate-goldens.lisp](../../../eikonal.export/tests/generate-goldens.lisp:6)、[export-sample.lisp](../../../eikonal.export/examples/export-sample.lisp:8) |
| 文档口径 | 旧称（见 §2） | [architecture.md](../architecture.md:205)、[status.md](../status.md:314)、archive 索引 |

### 0.3 边界成本（为什么现在收）

1. **core 已经功能依赖它，但安装单位是 core 单 checkout**：同级 checkout 不在时，
   `M-x export-pane-svg` 直接报「无法加载 eikonal.export」。这对用户不是可选功能，
   是 core 自带命令。
2. **跨仓原子修改**：改 `typesetting.clim` 的度量/绘制面，export 往往要同批改；
   两个仓库不能一个提交，消费者扫描还要扫 `../eikonal.*`。
3. **路径写死**：export 的 Makefile、goldens、示例都假设 `../eikonal`；测试入口
   与 core 的 `dev/bootstrap.lisp` 是两套引导。
4. **eikon 的重复 fallback**：`eikonal.eikon` 为了「export 可能不在」保留一整条
   LaTeX 导出第二实现（[export-latex.lisp](../../../eikonal.eikon/export-latex.lisp:742)）；
   这是仓库边界逼出来的，不是设计需要的。
5. **文档账本漂移**：包数六个/七个、依赖图、安装说明都要在两个仓库对账。
6. **先例**：SM1（smex）、HX1（link）、MG1（image）都是「它其实是核心耦合件」的
   合并；export 的依赖方向比它们更单纯（只进不出）。

### 0.4 保留独立的唯一理由

如果目标是让 export 成为**别的 CLIM 应用也能复用**的「layout → SVG/PNG」库，
那应该保留独立仓，但那要求它不依赖 `eikonal.clim` / `eikonal.document` /
`eikonal.theme` / `eikonal.base`——今天不成立。真要做，正确方向是从 core 抽一个
更低层的系统，而不是维持 export 这个仓界。见 §1.2。

---

## 1. 目标与非目标

### 1.1 目标

1. 用 `git subtree` 把 `eikonal.export` 的全量文件与历史迁到 `code/export/`；
   保留四个系统名，`asdf:find-system` 解析到 core 内。
2. 保持懒加载：`eikonal.editor` 的 `:depends-on` 不变；加载 editor 后
   `EIKONAL.EXPORT` 包仍不存在；`opticl` 仍只在写 PNG 时加载。
3. 修正 export 自身路径与入口：bootstrap 改相对 core 的三级路径；测试/示例/
   goldens 可在 core 根直接跑；把测试入口并入 core Makefile，删掉子 Makefile。
4. 更新当前文档与投影：architecture、status、core README、package-index、
   CHANGELOG；`make index` 重生成 `systems.md` 与 `project-index.sexp`。
5. 旧仓库退役：打 tag、做 bundle/快照、更新 archive 索引；验证通过后把旧
   checkout 移出 `local-projects`，避免 ASDF 双份系统。**暂不删 GitHub remote**，
   过完一个发布周期再决定（照 link 的退役方式）。
6. 默认门禁不动：`make test` / `make smoke` 不新增 export；新入口是手动目标。

### 1.2 非目标

- **不注册第七个包**：不加 `eikonal-package.sexp`、不加 API 闸、不在包索引加行。
- 不改 API、行为、系统名、包名；不做输出格式新功能（PDF、公式 SVG、页面裁剪等）。
- 不把 export 加进 `eikonal.editor` 的加载闭包；不把 `opticl`/`cffi` 变成 GUI
  启动依赖。
- 不在本任务里去重 `eikonal.eikon` 的 LaTeX fallback；那是 EX5.5 的另一刀。
- 不改 archive 里的历史文档与旧 tag；不重写 export 的提交历史。
- 不把 export 测试升级成门禁，不设覆盖率/检查数目标。

---

## 2. 切片与做法

### EX5.0 迁移前基线（只读，0.5h）

**拥有文件**：本文件 §4。

- 记录 export 当前测试结果（基础 + `/latex`），作为迁移后的对照；数字以实际
  输出为准，不抄旧文档。
- 确认 export 工作树干净；确认没有其他仓库按**路径**引用（按系统名引用不算）。
- 在 core 里确认当前没有同名系统解析到 export（迁移后要相反）。
- 命令示例：

  ```sh
  git -C ../eikonal.export status --short
  git -C ../eikonal.export log -1 --format='%h %ci %s'
  grep -rn 'eikonal\.export' ../eikonal.* --include=*.lisp --include=*.asd \
    --include=Makefile | grep -v '^../eikonal.export/'
  ```

**判据**：§4 有基线数字；消费方清单与 §0.2 一致（多出来的按实际登记）。

### EX5.1 subtree 迁入（0.5–1h）

**拥有文件**：`code/export/**`（新增）、core 的 git 历史（merge commit）。

- 前置条件：core 工作树**必须干净**——`git subtree add` 见到任何未提交改动就
  拒绝（实测 `fatal: working tree has modifications. Cannot add.`）。当前 core
  常有其他窗口的未提交改动；**不要 stash 别人的文件**，改用独立 worktree 做迁移
  再合并，或等窗口提交后再开。
- 在 core 根执行（本地路径即可，先不加 remote）：

  ```sh
  git subtree add --prefix=code/export \
    /home/crf/.quicklisp/local-projects/eikonal.export master \
    -m "merge(export): import eikonal.export into core"
  ```

  这会保留 export 的提交历史（merge commit 第二父）。不要 squash，不要
  `git read-tree` 后丢掉历史。
- 迁入后处理重复文件：
  - `code/export/LICENSE`：与根 `LICENSE-BSD` 逐字节相同（McCLIM/Strandh 版权），
    删子文件，根许可覆盖整树。
  - `code/export/.gitignore`：条目并入根 `.gitignore`（`*.fasl` 已有；
    `_eikonal-fasl/` 在子目录不适用；`examples/output/` 改成
    `code/export/examples/output/`），删子文件。
  - 保留 `code/export/README.md`（输出层说明），下一片改路径。
- 验证历史：`git log --oneline --all --full-history -- svg.lisp` 能看到 export
  仓库迁移前的提交；`git show HEAD^2:svg.lisp` 非空（merge 第二父就是旧仓
  历史）。`--follow` 不适合这里——subtree 是 merge，路径跟随会断。

**判据**：`asdf:find-system "eikonal.export"` 返回 core 内的系统；
`(asdf:system-source-file ...)` 指向 `code/export/eikonal.export.asd`；
四个系统都能找到。

### EX5.2 路径与构建入口归一（1h）

**拥有文件**：`code/export/README.md`、`code/export/tests/generate-goldens.lisp`、
`code/export/examples/export-sample.lisp`、`code/export/Makefile`（删除）、
根 `Makefile`、根 `.gitignore`、
`dev/tools/formula-parity/export-formulas.lisp`。

- bootstrap：`tests/` 与 `examples/` 都在 `eikonal/code/export/<dir>/`，到 core
  根是三级，改 `../../eikonal/dev/bootstrap.lisp` → `../../../dev/bootstrap.lisp`
  （或改用 `asdf:system-relative-pathname "eikonal" "dev/bootstrap.lisp"`，
  以后挪目录不再数层级）。
- 删除 `code/export/Makefile`，目标并入根 Makefile（名字避开现有 `test`）：
  - `test-export`：`asdf:test-system "eikonal.export"`；
  - `test-export-latex`：`SDL_VIDEODRIVER=offscreen` +
    `asdf:test-system "eikonal.export/latex/tests"`（仍需 `eikonal.eikon`
    同级 checkout，属跨仓依赖，不是本任务能消掉的）；
  - `export-goldens`：手动重生成 golden PNG（有意改外观时跑）；
  - `export-example`：跑 `examples/export-sample.lisp`。
- `formula-parity`：把 `eikonal.export/eikonal.export.asd` 改成
  `eikonal/code/export/eikonal.export.asd`；或删掉 `load-asd`，让
  `dev/bootstrap.lisp` 的 source-registry 自己找。
- `code/export/README.md`：`../eikonal/documentation/package-index.md` →
  `../../documentation/package-index.md`；`../eikonal/dev/bootstrap.lisp` →
  `../../dev/bootstrap.lisp`；状态句改成「core 的输出层，源码在 `code/export/`，
  随 core 分发」；「七个包」→ 包索引的六个包。

**判据**：从 core 根跑 `make test-export` 与 `make test-export-latex` 通过
（latex 若因 eikon 缺件跳过，在 §4 记原因）；`make export-example` 产出文件；
`asdf:test-system` 不再需要 `../eikonal.export` 路径。

### EX5.3 文档与投影（1h）

**拥有文件**：`documentation/architecture.md`、`documentation/status.md`、
`README.md`、`documentation/package-index.md`、`documentation/README.md`
（当前任务段，若正被其他窗口占用则跳过并记）、`documentation/tasks/README.md`
（本任务状态）、`CHANGELOG.md`；`make index` 生成的
`documentation/systems.md`、`documentation/project-index.sexp`。

- [architecture.md](../architecture.md:205) 输出行删旧口径，改成
  `code/export/`；若 §1 的仓库图/文字另有旧口径也一并改。
- [status.md](../status.md:314) EX1 行补一句「源码在 core 的 `code/export/`」。
- core `README.md` 加一小节「导出」：`asdf:load-system "eikonal.export"`、
  `M-x export-pane-svg`、指向 `code/export/README.md`；不要抄长表格。
- [package-index.md](../package-index.md) 的「核心组件不在本表」段落把
  `eikonal.export` 列进去，并明确「不是可安装包、不参与包 API 闸」。
- `CHANGELOG.md` 的「未发布」段加一条：迁移动作、路径、API 不变、旧仓退役方式。
- `make index`：重生成 `systems.md`（应出现四个 export 系统）与
  `project-index.sexp`（新增 `code/export/` 的文件记录）。
- 若 `MIGRATION.md` 已有同级 checkout 的说明，补一句「export 已随 core，
  系统名不变」；没有就不硬造。

**判据**：`grep -rn "旧称" documentation README.md` 不再命中 export；
`grep -rn "七个包" ../eikonal.export/README.md` 为空；
`make index` 后 `systems.md` 含四个系统、`project-index.sexp` 含 `code/export/`。

### EX5.4 验证与旧仓退役（1–2h）

**拥有文件**：`documentation/archive/README.md`（索引）、本文件 §5；旧仓库
（外部）：tag + bundle/快照。

验证矩阵（全部记进 §4）：

1. `make test-export`、`make test-export-latex`。
2. `make test`（默认套件不受影响）、`make test-fast`（可选）。
3. `EIKONAL_RUN=0 ./run.sh` → `BUILD-OK`；own warnings 不增加。
4. 新 image 里 `(asdf:load-system "eikonal.editor")` 后：
   `(find-package "EIKONAL.EXPORT")` → `NIL`；`(find-package "OPTICL")` → `NIL`
   （证明懒加载没破）。
5. 活窗口：打开文档，`M-x export-pane-svg`，确认生成文件与尺寸；这是 EX2 的
   真实回归。
6. `(asdf:system-source-file (asdf:find-system "eikonal.export"))` 指向
   `code/export/`；迁移后不再同时注册 `../eikonal.export`（把旧 checkout 移出
   `local-projects` 再验一次）。
7. 消费者：`eikonal.eikon` 的 `M-x Export LaTeX` 仍走 export（可用
   `find-package` 探针或一次导出确认），但不去重 fallback。

旧仓退役：

```sh
git -C ../eikonal.export tag archive-before-ex5
git -C ../eikonal.export bundle create \
  ../.archive/eikonal.export-before-ex5.bundle --all
mv ../eikonal.export ../.archive/eikonal.export-2026-12-08
```

（`.archive/` 的具体位置按本机工作区约定；移动前确认目标绝对路径，不要覆盖
已有归档。）

- 更新 [archive/README.md](../archive/README.md)：登记 EX5、旧仓 tag/bundle 位置、
  现行替代（`code/export/`）。
- GitHub remote 暂不删除；发布说明里记一句「旧仓库归档，不再同步」。

**判据**：§4 的七项都有结果；旧 checkout 移走后 `make test-export` 仍绿；
archive 索引能从任务文件指到旧仓快照。

### EX5.5 后续（不在本任务）

`eikonal.eikon` 的 LaTeX fallback 去重单独决定：可以改成直接依赖
`eikonal.export`（加载更重），也可以保留 `find-package` 的可选路径。无论选哪边，
都不在 EX5 里动，避免同时改 core 与 eikon 的加载语义。

---

## 3. 风险与回退

- **双份 ASDF 系统**：迁移期 `../eikonal.export` 与 `code/export/` 同时存在，
  bootstrap 按目录精确注册、checkout 优先，通常新树赢；但不要依赖顺序。
  最终验证前把旧 checkout 移出 `local-projects`，确认 `find-system` 只剩一处。
- **工作树被其他窗口占用**：`git subtree add` 不要在脏树上硬做，更不要
  `git stash` 别人的改动；用独立 worktree 或等窗口提交。
- **历史**：subtree 产生的是 merge commit，不是线性历史；不要 rebase/squash。
  旧仓 tag + bundle 是回退锚点。
- **加载重量回退**：唯一硬判据是 EX5.4 第 4 条；如果 editor 加载后出现
  `EIKONAL.EXPORT`/`OPTICL`，说明有人加了静态依赖，退回。
- **测试环境**：golden PNG 依赖字体与 `rsvg-convert`，不同机器可能红；只记录
  环境与数字，不把 export 测试变成门禁。
- **许可**：export 的 LICENSE 与根 `LICENSE-BSD` 逐字相同；删重复文件，根
  `NOTICE` 不需要新增上游（没有引入新的第三方代码）。
- **回退**：`git revert` 迁移 merge commit，旧 checkout 从 bundle 恢复；
  不涉及运行时数据或格式迁移。

---

## 4. 验证记录

### EX5.1 subtree 迁入（2026-12-09）

- `git subtree add --prefix=code/export /home/crf/.quicklisp/local-projects/eikonal.export master -m "merge(export): import eikonal.export into core"` 成功；
  生成 merge commit `ed284eee`，第二父为 export 仓历史。
- 历史验证：`git log --oneline --all --full-history -- code/export/svg.lisp` 含
  `ed284eee merge(export)...`；`git show HEAD^2:svg.lisp` 非空（旧仓的 SVG 源码）。
- 删除重复文件：`code/export/LICENSE`（与根 `LICENSE-BSD` 逐字节相同）、
  `code/export/.gitignore`；根 `.gitignore` 增补 `code/export/examples/output/`。
  保留 `code/export/README.md`（路径下一片改）。
- 系统解析验证（加载 `code/export/eikonal.export.asd` 后）：
  `eikonal.export`、`eikonal.export/latex`、`eikonal.export/tests`、
  `eikonal.export/latex/tests` 的 `asdf:system-source-file` 都指向
  `/…/eikonal/code/export/eikonal.export.asd`。

### EX5.2 路径与构建入口（2026-12-09）

- `code/export/tests/generate-goldens.lisp`、`code/export/examples/export-sample.lisp`
  的 bootstrap 路径改为 `../../../dev/bootstrap.lisp`（从文件位置到 core 根）。
- 删除 `code/export/Makefile`；根 `Makefile` 新增
  `test-export`、`test-export-latex`、`export-goldens`、`export-example`，
  均从 core 根加载 `dev/bootstrap.lisp`。
- `dev/tools/formula-parity/export-formulas.lisp` 的 `load-asd` 改为
  `eikonal/code/export/eikonal.export.asd`。
- `code/export/README.md`：包索引链接改 `../../documentation/package-index.md`，
  bootstrap 命令改 `../../dev/bootstrap.lisp`，状态句改为“core 的输出层，
  源码 `code/export/`，不是可安装包、不参与包 API 闸”。
- 验证：
  - `make test-export`：**76 项，2 失败**（与 EX5.0 相同：golden text
    mean=24.82、outliers=0.039；既有基线，不新增失败）。
  - `make test-export-latex`：仍在旧测试缺页头处
    `PAGE-PREAMBLE-MISSING`（与基线相同）。
  - `make export-example`：退出 0，生成
    `code/export/examples/output/sample.png` 与 `sample.svg`。
  - `export-goldens` 有意未跑（会重写 golden，本迁移不改外观）。

### EX5.3 文档与投影（2026-12-09）

- `architecture.md` 输出行改为 `eikonal.export`（`code/export/`）；
  `status.md` EX1 行注明源码在 core 的 `code/export/`；`package-index.md` 的
  “核心组件不在本表”加入 export（不是可安装包、不参与 API 闸）。
- `README.md` 新增「导出」小节（`asdf:load-system "eikonal.export"`、
  `M-x export-pane-svg`、指向 `code/export/README.md`）。
- `documentation/README.md` 与 `tasks/README.md` 的 EX5 状态改为进行中
  （EX5.0–5.2 完成）；`CHANGELOG.md` 记录迁移。
- `make index`：`systems.md` 出现 `eikonal.export` 与 `eikonal.export/latex`
  两个**运行**系统（`/tests` 按项目索引规则排除）；`project-index.sexp` 含
  `code/export/` 的文件记录。
- `grep -rn "旧称" documentation README.md` 不再命中 export（任务文件里的旧口径
  也已改写）。

### EX5.4 验证与旧仓退役（2026-12-09）

| 项 | 结果 |
| :--- | :--- |
| `make test-export` | 76 项、2 失败（与 EX5.0 相同：golden text mean=24.82 / outliers=0.039，既有漂移） |
| `make test-export-latex` | 仍在旧测试缺页头 `PAGE-PREAMBLE-MISSING`（与基线相同） |
| `make test` | 383/0 |
| `EIKONAL_RUN=0 ./run.sh` | BUILD-OK（迁移后 own warnings 0） |
| 懒加载 | 新进程加载 `eikonal.editor` 后 `(find-package "EIKONAL.EXPORT")`=NIL、`(find-package "OPTICL")`=NIL |
| 系统源 | `asdf:system-source-file "eikonal.export"` → `eikonal/code/export/eikonal.export.asd`；旧 checkout 移走后仍如此 |
| 旧仓退役 | `eikonal.export` 打 tag `archive-before-ex5`，bundle 到 `.archive/eikonal.export-before-ex5.bundle`，checkout 移到 `.archive/eikonal.export-2026-12-09` |
| 活窗口 `M-x export-pane-svg` | 未跑（无交互窗口；`make export-example` 已产出 PNG/SVG 作为离屏代理） |
| `eikonal.eikon` LaTeX 消费 | 未单独跑（其 latex 测试基线即失败；`find-package` 可选路径未改） |

旧仓移走后再次验证：`make test-export` 仍 76/2、`EIKONAL_RUN=0` BUILD-OK。

### EX5.0 迁移前基线（2026-12-09）

- 工作树：`git -C ../eikonal.export status --short` 为空；最后提交
  `8766d6f 2026-12-06 21:17:49 +0800 fix(export): 把 base-text-style 传到 backend-page`。
- `make test`（在 `eikonal.export/`）：**76 项，2 失败**，失败都在 golden text：
  - `平均差 ≤ 12.0` 实际 `mean=24.82`；
  - `>60 的点 ≤ 2%` 实际 `outliers=0.039`。
  其余 74 项（SVG/PNG 后端、形状/golden image、LaTeX 系统等）通过。两处是既有
  golden 文字渲染漂移，不是迁移引入；迁移后以同样命令对照。
- `make test-latex`：**未通过**（基线即红）。`eikonal.export/latex/tests` 的旧测试
  document 没有 v1 页头，`EIKONAL.PAGE:PAGE-PREAMBLE-MISSING`（第一个形式应是
  `(preamble :version 1 ...)`）。迁移后若仍红，记录同一原因，不当作 EX5 回归。
- 按路径引用 `eikonal.export` 的地方（系统名引用不算）：
  `eikonal.eikon/export-latex.lisp` 的注释/`find-package` 路径说明；
  `eikonal.clim` 的两处注释提到后端；`dev/tools/formula-parity/export-formulas.lisp`
  硬编码 `../eikonal.export/eikonal.export.asd`（EX5.2 要改）。
- core 当前没有 `code/export/`，`asdf:find-system "eikonal.export"` 仍解析到同级
  checkout（迁移后应反过来）。

## 5. 结果

`eikonal.export` 已作为 core 输出层落在 `code/export/`：四个系统名与 API 不变，
根 Makefile 提供 `test-export` / `test-export-latex` / `export-goldens` /
`export-example`，文档与项目索引改指 core。旧同级 checkout 已打 tag、bundle 并
移入 `.archive/`。基线里的 golden text 漂移与 LaTeX 测试缺页头是迁移前既有问题，
不在本任务范围内修复。

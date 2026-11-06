# Q1-B6 存量盘点：无消费者的内部系统与路径

> 盘点时间：**2026-11-04 23:03 +08:00**（Asia/Shanghai）
> HEAD：**`7e6bc1f`**（完整 `7e6bc1fb3f26570153697c7f95566149ad768305`）
> 范围：`/home/crf/.quicklisp/local-projects/eikonal`，以及同级
> `../eikonal.clim`、`../eikonal.harness`、`../eikonal.{ebib,eikon,image,latex,link,markdown,math,pdf,smex}`。
> 方式：**只读盘点**。没有改代码、没有跑门禁、没有做 git 写操作；只用了
> `git rev-parse` / `git ls-files` / `git check-ignore` 这类只读查询。
> 工作树说明：盘点期间同一 checkout 有**并行进行的 Q1 其他工作项**
> （如 `dev/check-versions.sh`、`dev/Containerfile`、`tools/check-doc-links.py`、
> `documentation/restore-drill.md` 等，均非本任务产物）；本表行号按
> **2026-11-04 23:03 的工作树**核对，若之后继续漂移，以引用的文件/函数名为准。
> Q1-B6 只新建了本文件。

## 0. 结论先行

1. **`code/**/eikonal.*.asd` 里的 14 个系统，没有一个是 0 消费者。**
   每个系统都至少有一条真实的 `:depends-on` 边、`test-op` 边或
   `ql:quickload` / `asdf:load-system` 调用。**系统级没有可安全删除的对象**；
   B6 的删除空间在路径、脚本和生成产物，不在 ASDF 系统。
2. 真正 0 消费者的是 7 类东西：一个空的嵌套目录、`dist/archive/` 本地归档、
   一份被删脚本留下的性能基线、一个一次性探针、一份 reload 日志、视觉复现的
   PNG 输出、以及 `.gitignore` 里四条指向已不存在目录的规则。
3. 另有 5 项是「看起来没人用 / 只在文档里出现」，但**必须保留**：
   `eikonal.chat.harness`（0 条 depends-on、14 处按需加载）、`eikonal.test`
   （只有一条 test-op 边）、`eikonal.typesetting/tests`（只有 test-op）、
   `dev/repro-shot`（0 自动调用，但是唯一的像素级复现工具）、
   `dev/tools/generate-*.py`（0 调用，但是 `eikonal.math` 生成数据的来源）。
4. 最容易被误删、且删了会直接红的是：`eikonal.api`、`eikonal.base`、
   `eikonal.editor`、`eikonal.typesetting`、`eikonal.stealth-mixin`、
   `code/themes/`。理由与证据见 §4。

**候选数：16 个**（§3）。其中建议直接删 6 个（最值得删的 3 个见 §3.1）、先标记废弃 2 个、保留 8 个。

## 1. 计数口径

- **系统消费者**只数「会执行这个系统」的边：
  1. `*.asd` 里的 `:depends-on` / `:in-order-to`；
  2. `*.lisp` / `*.sh` / `Makefile` 里的 `(ql:quickload "…")`、
     `(asdf:load-system "…")`、`(asdf:test-system "…")`。
- **路径/脚本消费者**数真正调用它的地方；**文档提及**单独注明，不算执行型消费者。
- **排除**：`cluffer/`、`esclados/`、`text-editing/`、`utilities/`、`stealth-mixin/`
  这些收编目录只作为「被依赖的上游」记录，不把它们的内部互相引用算成消费者的
  扩散；`dist/` 是生成副本，不计入消费者（它自己作为对象在 §3 盘点）。
- 同级包仓库只数**源码**（`*.asd` 与 `tests/`），不数它们各自的 `dist/` 发布副本，
  否则一个包会被算两遍。
- 同级 `../eikonal.clim` 与 `../eikonal.harness` 是**上游**，不是本仓系统的消费者：
  在它们的源码里 grep 不到对任何 `code/` 系统的 `:depends-on` 或 load 调用；
  依赖方向相反（`eikonal.editor` / `eikonal.chat.harness` → 它们）。
- 行号格式为 `文件:行`，路径相对仓库根；同级仓库写成 `../eikonal.xxx/…:行`。

## 2. `code/**/eikonal.*.asd` 全量系统表

> 这张表回答「每个系统到底有没有人用」。`load` 列只统计真实调用，不含文档字符串。

| 系统 | 定义 | `:depends-on` 消费者 | `load` / `quickload` 消费者 | 判定 |
| --- | --- | --- | --- | --- |
| `eikonal.api` | `code/api/eikonal.api.asd:8` | **9**：`../eikonal.ebib/eikonal.ebib.ui.asd:10`、`../eikonal.pdf/eikonal.pdf.asd:13`、`../eikonal.image/eikonal.image.asd:9`、`../eikonal.eikon/eikonal.eikon.asd:9`、`../eikonal.markdown/eikonal.markdown.asd:8`、`../eikonal.smex/eikonal.smex.asd:5`、`../eikonal.math/eikonal.math.asd:13`、`../eikonal.link/eikonal.link.asd:9`、`../eikonal.latex/eikonal.latex.asd:16` | **16 处 / 15 文件**：14 个核心审计（如 `dev/audits/check-api-surface.lisp:16`、`dev/audits/check-package-api-boundary.lisp:29`）+ `../eikonal.link/tests/check-foreign-link.lisp:45,101` | 在用 |
| `eikonal.base` | `code/base/eikonal.base.asd:1` | **5**：`code/gui/clim-esa/base/eikonal.editor.base.asd:4`、`code/api/eikonal.api.asd:17`、`code/package/eikonal.package.asd:8`、`code/chat/eikonal.chat.asd:5`、`code/chat/harness/eikonal.chat.harness.asd:11` | **5**：`dev/audits/check-annotation-authority.lisp:19`、`dev/audits/check-tree-annotations.lisp:14`、`dev/audits/check-completion.lisp:21`、`dev/audits/check-document-format-retire.lisp:10`、`dev/audits/check-document-model.lisp:26` | 在用 |
| `eikonal.chat` | `code/chat/eikonal.chat.asd:1` | **4**：`code/gui/clim-esa/eikonal.editor.asd:21`、`code/api/eikonal.api.asd:19`、`code/chat/harness/eikonal.chat.harness.asd:10`、`../eikonal.link/eikonal.link.asd:14` | **15**：14 个 `check-chat-*`（如 `dev/audits/check-chat.lisp:18`、`dev/audits/check-chat-stream.lisp:18`）+ `../eikonal.link/tests/check-chat-link.lisp:42` | 在用 |
| `eikonal.chat.harness` | `code/chat/harness/eikonal.chat.harness.asd:1` | **0** | **14**：`run.lisp:122`、`dev/check-structure.lisp:46`、11 个审计（`dev/audits/check-chat-harness.lisp:14`、`dev/audits/check-agent-eval.lisp:13`、`dev/audits/check-action-space.lisp:15` 等）、`dev/eval/tier-b-editor.lisp:14` | 按需加载，保留 |
| `eikonal.document` | `code/document/eikonal.document.asd:17` | **7**：`code/typesetting/eikonal.typesetting.asd:5`、`code/api/eikonal.api.asd:18`、`code/base/eikonal.base.asd:9`、`code/chat/eikonal.chat.asd:10`、`../eikonal.eikon/eikonal.eikon.asd:15`、`../eikonal.smex/eikonal.smex.asd:13`、`../eikonal.link/eikonal.link.asd:13` | **2**：`dev/audits/check-document-properties.lisp:40`、`dev/audits/check-document-transaction.lisp:21` | 在用 |
| `eikonal.editor` | `code/gui/clim-esa/eikonal.editor.asd:1` | **7**：`code/api/eikonal.api.asd:12`、`code/test/eikonal.test.asd:10`、`../eikonal.ebib/eikonal.ebib.ui.asd:14`、`../eikonal.pdf/eikonal.pdf.asd:16`、`../eikonal.eikon/eikonal.eikon.asd:17`、`../eikonal.smex/eikonal.smex.asd:10`、`../eikonal.link/eikonal.link.asd:16` | **110 处**（含 3 处注释/Makefile）：`run.lisp:47`、`dev/check-structure.lisp:45`、`dev/repro-shot.lisp:19`、81 个核心审计、18 个同级包测试，其余为工具/基准/Makefile | 在用（程序入口） |
| `eikonal.editor.base` | `code/gui/clim-esa/base/eikonal.editor.base.asd:1` | **2**：`code/gui/clim-esa/eikonal.editor.asd:6`、`code/rich-text/eikonal.rich-text.asd:9` | **1**：`dev/check-structure.lisp:40` | 在用 |
| `eikonal.fold` | `code/fold/eikonal.fold.asd:1` | **2**：`code/gui/clim-esa/eikonal.editor.asd:18`、`code/chat/eikonal.chat.asd:8` | **1**：`dev/audits/check-fold.lisp:20` | 在用 |
| `eikonal.package` | `code/package/eikonal.package.asd:5` | **3**：`code/api/eikonal.api.asd:14`、`../eikonal.smex/eikonal.smex.asd:11`、`../eikonal.link/eikonal.link.asd:15` | **11**：`run.lisp:77`、`code/gui/clim-esa/packages.lisp:13`、`dev/check-package-archive.lisp:6`、8 个审计（`dev/audits/check-packages.lisp:9`、`dev/audits/check-package-lock.lisp:12`、`dev/audits/check-auto-load.lisp:7`、`dev/audits/check-package-workspace.lisp:11`、`dev/audits/check-package-runtime.lisp:9`、`dev/audits/check-package-document.lisp:15`、`dev/audits/check-runtime-registry.lisp:9`、`dev/audits/check-extension-neutrality.lisp:121`） | 在用 |
| `eikonal.rich-text` | `code/rich-text/eikonal.rich-text.asd:6` | **3**：`code/gui/clim-esa/eikonal.editor.asd:8`、`../eikonal.markdown/eikonal.markdown.asd:8`、`../eikonal.smex/eikonal.smex.asd:7` | **2**：`dev/audits/check-kill-ring.lisp:26`、`dev/audits/check-document-eik.lisp:26` | 在用 |
| `eikonal.test` | `code/test/eikonal.test.asd:7` | **0** | **0 条 load；1 条 test-op 边**：`code/gui/clim-esa/eikonal.editor.asd:217` | 保留（ASDF 测试入口） |
| `eikonal.theme` | `code/theme/eikonal.theme.asd:6` | **3**：`code/gui/clim-esa/base/eikonal.editor.base.asd:7`、`code/api/eikonal.api.asd:13`、`../eikonal.smex/eikonal.smex.asd:12` | **2**：`dev/audits/check-packages.lisp:10`、`dev/audits/check-theme.lisp:17` | 在用 |
| `eikonal.typesetting` | `code/typesetting/eikonal.typesetting.asd:1` | **4**：`code/gui/clim-esa/base/eikonal.editor.base.asd:5`、`code/api/eikonal.api.asd:11`、`code/typesetting/eikonal.typesetting.asd:20`（tests 系统）、`../eikonal.pdf/eikonal.pdf.asd:14` | **6**：`dev/audits/check-typesetting-blocks.lisp:6`、`dev/audits/check-typesetting-pages.lisp:8`、`dev/audits/check-typesetting-parity.lisp:13`、`dev/audits/check-layout-perf.lisp:17`、`dev/bench/typeset-bench.lisp:9`、`Makefile:44` | 在用 |
| `eikonal.typesetting/tests` | `code/typesetting/eikonal.typesetting.asd:18` | **1 条 test-op 边**：`code/typesetting/eikonal.typesetting.asd:7` | **0 条 load**；`Makefile:41-44` 通过父系统的 test-op 间接触发 | 保留（纯 CL 测试） |

**读法**：`eikonal.chat.harness` 与 `eikonal.test` 是这张表里最重要的两个反例——
它们的消费者不是 `:depends-on`，而是运行期/测试期的 `asdf` 调用。只 grep
`depends-on` 会把它们误判成「没人用」。

### 2.1 `code/` 之外的 ASDF 系统（收编目录）

这些不在 B6 的「code/**」字面范围里，但删除时会被一起问，所以一并标状态：

| 系统组 | 定义 | 消费者（举例） | 判定 |
| --- | --- | --- | --- |
| `eikonal.cluffer*`（8 个） | `cluffer/eikonal.cluffer.asd:3` 等 | `code/base/eikonal.base.asd:3,11`、`code/gui/clim-esa/base/eikonal.editor.base.asd:14`、`code/rich-text/eikonal.rich-text.asd:11` | 不能删 |
| `eikonal.esclados.*`（12 个） | `esclados/*/eikonal.esclados.*.asd:3` | `code/gui/clim-esa/base/eikonal.editor.base.asd:17-31`、`code/gui/clim-esa/eikonal.editor.asd:9,23,24,29` | 不能删 |
| `eikonal.text.editing`（2 个） | `text-editing/eikonal.text.editing.asd:7` | `code/base/eikonal.base.asd:5`、`code/gui/clim-esa/eikonal.editor.asd:22`、`code/gui/clim-esa/base/eikonal.editor.base.asd:15` | 不能删 |
| `eikonal.utilities.print-items`（2 个） | `utilities/print-items/eikonal.utilities.print-items.asd:7` | `text-editing/eikonal.text.editing.asd:14`；`text-editing/code/insertion-stack.lisp:11`、`text-editing/code/search/state.lisp:12` 等 | 不能删 |
| `eikonal.stealth-mixin` | `stealth-mixin/eikonal.stealth-mixin.asd:3` | `code/gui/clim-esa/base/eikonal.editor.base.asd:16`；`code/gui/clim-esa/base/esa-buffer.lisp:5` | 不能删 |

## 3. 删除候选表（16 个）

> 「消费者」列里，`0` 表示按 §1 口径没有任何执行型消费者；文档提及会写明。
> 「建议」列宁可保守：只有**能随时重建且不影响任何门禁**的才写「删」。

| # | 对象 | 类型 | 消费者（数量 + 具体是谁） | 删除风险 | 建议 |
| --- | --- | --- | --- | --- | --- |
| 1 | `eikonal/documentation/`（仓库根下的嵌套空目录） | 目录 | **0**。`find eikonal -type f` 无输出；`git ls-files eikonal` 无输出。仓库真正的文档树是 `documentation/`（`README.md:100` 的仓库地图只列后者）。 | **低**：空目录不进 Git、不被 ASDF 扫描，删了不影响任何构建或链接。 | **删** |
| 2 | `dist/archive/`（6 个归档包 + `archive-contents.sexp`） | 目录 / 生成产物 | **0 个入库消费者**。整目录被 `.gitignore:47` 忽略；唯一写入者是 `dev/build-package-archive.sh:7-34`（`:10` 先 `rm -rf`，`:11` 重建，`:26` 复制，`:31-34` 写索引）；`dev/check-package-archive.lisp:15-24` 只读 `EIKONAL_ARCHIVE` 环境变量指向的目录，该变量由 `dev/build-package-archive.sh:37-38` 设置。 | **低**：`make archive` 可重建，源码不 import 它。要注意同级包 checkout 缺失时脚本会 SKIP（`:16-19`），重建结果可能不全。 | **删**（需要时重跑 `make archive`） |
| 3 | `dev/bench/baseline-2026-10-28.sexp` | 数据文件 | **0**。全仓只有 `CHANGELOG.md:1765` 提到它；它的伴随脚本 `dev/bench/layout-bench.lisp` 已在 `CHANGELOG.md:1698` 记录删除；`dev/bench/typeset-bench.lisp` 全文不读这个文件。 | **低**：无代码读取。但文件内 `:date` / `:note`（`dev/bench/baseline-2026-10-28.sexp:1-2`）是 T1 性能历史数字，删了少一份可对照基线。 | **先标记废弃**（移到 archive 或保留），不直接删 |
| 4 | `dev/audits/probe-viewport.lisp` | 探针脚本 | **0**。只有文件头自述用法（`:1-3`）；不在 `dev/check-all.sh` 的 `run_audit` 名单里（`grep -n 'probe-viewport' dev/check-all.sh` 无输出），`dev/audits/README.md` 的索引也没有它。 | **低**：一次性诊断（打印离屏画布的 viewport/sheet region），不是断言，删了不丢门禁覆盖。 | **删** |
| 5 | `dev/.reload/out.log` | 运行时残留 | **0**。全仓 grep `.reload` 无引用；被 `.gitignore:12`（`*.log`）忽略；内容是 2026-11-03 的一次 reload 探针输出（`dev/.reload/out.log:1-5`）。 | **低**：纯日志，没有生成者会读它。 | **删** |
| 6 | `dev/.repro/*.png`（当前 4 张） | 生成产物 | **0**。输出目录由 `dev/repro-shot:18` 与 `dev/repro-shot.lisp:25` 指定；`.gitignore:57` 忽略；`dev/README.md:55` 写明「所有场景 -> dev/.repro/*.png」。 | **低**：重跑 `./dev/repro-shot` 即重建。 | **删**（保留 `dev/repro-shot` 本身） |
| 7 | `.gitignore` 的四条陈旧规则：`dev/repl/_*.fifo`、`dev/repl/_*.out`（`:22-23`）、`/.w5-scratch/`、`/.t8-scratch/`（`:50-51`） | 忽略规则 | **0 个现存目标**：`dev/repl`、`.w5-scratch`、`.t8-scratch` 均不存在；`dev/README.md:8-12` 的目录图里也没有 `repl/`。 | **低**：只影响 git 的忽略列表；删错最多多显示几个 untracked，不会丢文件。 | **删规则**（保留 `dev/.gate.log`、`/dist/` 等仍在用的） |
| 8 | `dev/tools/generate-symbols.py`、`dev/tools/generate-symbols-unicode.py`、`dev/tools/generate-cm-metrics.py` | 脚本 / 生成器 | **0 个自动调用**。只有文档说明：`dev/README.md:338-342`（symbols）、`:343-349`（cm-metrics）、`:350-354`（symbols-unicode）；脚本自身只在输出头写自己的名字（`dev/tools/generate-symbols.py:317`、`dev/tools/generate-cm-metrics.py:122`、`dev/tools/generate-symbols-unicode.py:130`）。Makefile / check-all 都不调用。 | **中**：删了不影响构建，但会丢掉 `eikonal.math` 里 `symbols.lisp` / `cm-metrics.lisp` / `symbols-unicode.lisp` 的**可复现来源**；这些是生成文件，手写不现实。 | **保留**（建议在文件头补「何时重跑」） |
| 9 | `dev/tools/probe-objects.lisp`、`probe-render.lisp` | 探针脚本 | **0 个自动调用**；仅 `dev/README.md:363` 一句「对象 API 的冒烟探针、把公式放大画成 PPM」。 | **低**：手工诊断工具，删了只影响排障便利，不产出入库文件。 | **先标记废弃**（要压缩 `dev/tools` 时可删） |
| 10 | `dev/repro-shot` + `dev/repro-shot.lisp` | 脚本 + 实现 | **0 个自动调用**；文档 2 处：`dev/README.md:52-63`、`CHANGELOG.md:234`。`dev/repro-shot:45` 调 `repro-shot.lisp`。 | **低**，但它是像素级 bug 唯一能直接看图的路径：`dev/README.md:50-52` 明说审计只能做「数某种颜色的像素」这种间接断言。 | **保留** |
| 11 | `dev/bench/typeset-bench.lisp` | 基准脚本 | **0 个自动调用**；`CHANGELOG.md:1699-1700` 明确「仍是手工基准」，`:1753` 记录了它的数字。 | **低**：不影响门禁；但 Q1-A6 做性能预算时需要它做对照。 | **保留** |
| 12 | `dev/audits/check-image-animation-render.lisp`、`check-image-animation-surface.lisp` | 审计脚本 | **门禁 0；文档 1**：`dev/audits/README.md:106-107`。`dev/check-all.sh` 的 `run_audit` 里没有 animation/image 项（只有 `markdown-images`、`font-*`），`dev/check-package-repos.sh` 也没有。 | **中**：不是「没人用」，是「没人跑」；删掉会永久丢掉 APNG 播放的像素级断言。 | **保留**，并接入 `--full` 或在 README 标注「手工跑」（属于 Q1-A1，不在 B6 删） |
| 13 | `eikonal.utilities.print-items/test`（ASDF 系统） | asd 系统 | **1 条 test-op 边**：`utilities/print-items/eikonal.utilities.print-items.asd:24` 的 `:in-order-to`；系统定义在 `:26`，依赖父系统在 `:33`。没有其他 asd / 脚本加载它。 | **低**（对核心）/ **中**（丢测试）：删了不影响编辑器构建，但 `asdf:test-system "eikonal.utilities.print-items"` 会断。 | **保留**（上游测试） |
| 14 | `eikonal.test`（ASDF 系统） | asd 系统 | **1 条 test-op 边**：`code/gui/clim-esa/eikonal.editor.asd:217`；定义 `code/test/eikonal.test.asd:7`，行为在 `:11-19`（跑 `dev/check-all.sh --full`）。`Makefile:40` 与 `code/test/eikonal.test.asd:3` 把 `asdf:test-system "eikonal.editor"` 记为可用入口。 | **高**：删了 `asdf:test-system "eikonal.editor"` 直接断，文档承诺的 ASDF 入口失效。 | **保留** |
| 15 | `eikonal.typesetting/tests`（ASDF 系统） | asd 系统 | **1 条 test-op 边**：`code/typesetting/eikonal.typesetting.asd:7`；`Makefile:41-44` 的 `typesetting-test` 通过父系统间接触发；定义 `:18-33`（fiveam，纯 CL）。 | **中**：`Makefile:9` 把 `typesetting-test` 列为 `check` 依赖，删了这条链会失败/空转。 | **保留** |
| 16 | `eikonal.chat.harness`（ASDF 系统） | asd 系统 | **0 条 `:depends-on`；14 处真实加载**：`run.lisp:122`（`EIKONAL_CHAT` 非 0 时）、`dev/check-structure.lisp:46`、11 个审计（`dev/audits/check-chat-harness.lisp:14`、`dev/audits/check-agent-eval.lisp:13`、`dev/audits/check-chat-resume.lisp:15` 等）、`dev/eval/tier-b-editor.lisp:14`。asd 自己说明按需加载：`code/chat/harness/eikonal.chat.harness.asd:4-6`。 | **中**：不在默认构建，删了编辑器还能起，但默认聊天后端（`README.md:16`）与 11 个审计会断。 | **保留**（这是「grep depends-on 看不到消费者」的样本） |

### 3.1 最值得删的三个（不是全部删除项）

1. **`eikonal/documentation/`**：空目录、未跟踪、无任何引用，纯遗留。
2. **`dist/archive/`**：整目录 gitignore 的生成产物，`make archive` 可重建，留着只会让
   grep/索引扫到 6 份过期的包副本。
3. **`dev/audits/probe-viewport.lisp`**：0 调用、0 门禁、只是一次性诊断，删了不丢断言。

## 4. 不能删清单（高风险，明确列出）

> 判据不是「有没有被 grep 到」，而是「删了之后哪条链会断」。以下对象**不在删除候选里**，
> 后续做 B6 的人不要因为「depends-on 少」「只在文档里出现」就动它们。

### 4.1 导出的稳定 API

| 对象 | 为什么不能删 | 证据 |
| --- | --- | --- |
| `eikonal.api` 的导出面 | 九个同级包唯一的契约面；v13 共 493 个导出，分 `:stable` / `:experimental` / `:internal` 三层。删任何一个 `:stable` 符号都会让 `check-api-surface` 与 `check-package-api-boundary` 红，并破坏包仓库。 | `code/api/surface.lisp:20` 定义 `*api-surface*`；`:226` 导出 `api-stability` / `api-stable-p` / `api-symbols`；`documentation/api-stability.md:45-60` 三层规则；`documentation/status.md:184` 记 v13；`documentation/releases/0.3.1.md:33` 记 493 个导出 |
| `code/api/` 整个目录 | 上面那层的实现（`packages.lisp`、`surface.lisp`、`frame.lisp`），`eikonal.api` 的组件在 `code/api/eikonal.api.asd:20-24`。 | 同 asd `:20-24` |
| `eikonal.editor` 的 `define-user-command` / `bind-user-key` / `user-command-p` 等包作者入口 | 文档明确要求包作者用它们；删了 `extending.md` 的例子与包仓库的扩展面断。 | `documentation/extending.md:41-43,53`；`documentation/command-layer.md:164` |

### 4.2 包内用到的内部协议（双冒号也算契约）

| 对象 | 为什么不能删 | 证据 |
| --- | --- | --- |
| `eikonal.typesetting` 的内部结构/访问器 | 编辑器绘制与审计直接用了 `::` 符号；改名或删槽会让编译期就红，不是运行期才发现。 | `code/gui/clim-esa/base/typeset-paint.lisp:74-78` 用 `eikonal.typesetting::typeset-context` 及其槽；`dev/audits/check-chat-presentation.lisp:581` 用 `::line-box-x`；`dev/audits/check-chat-surface.lisp:99-100` 用 `::block-box` / `::block-box-children` |
| `eikonal.document` 的 transaction / undo 协议 | `code/base` 的 `document-session`、`code/chat` 的投影、`check-document-properties` / `check-document-transaction` 都建在它上；`document-model.md` 把 document 定义为**唯一编辑契约**。 | `code/document/eikonal.document.asd:30-35`；`documentation/document-model.md:34,126-131`；`dev/audits/check-document-transaction.lisp:21` |
| `eikonal.base` 的 buffer / mode / document adapter 协议 | `eikonal.editor.base`、`eikonal.api`、`eikonal.package`、`eikonal.chat` 全部依赖；`document-session` 是 surface 与 backend 之间唯一一层。 | `code/base/eikonal.base.asd:3-11,45-56` 的系统注释；5 条 depends-on 见 §2 |
| `code/themes/` 的四个主题目录 | 不在 ASDF 里，靠**目录发现**：删了 `M-x list-themes`、`check-theme`、`check-packages` 的内置归档断言都会红；`eikonal-chat-dsh` 还是默认聊天外观。 | `code/theme/loader.lisp:11-17`（内置目录 = `code/themes/`）；`code/package/archive.lisp:38-43` 与 `code/package/manifest.lisp:63-68`（内置包根只扫 `themes/`）；`code/gui/clim-esa/theme.lisp:139` 默认加载 `eikonal-chat-dsh`；`dev/audits/check-theme.lisp:40,75`；`dev/audits/check-packages.lisp:61` |

### 4.3 门禁 / 审计依赖的钩子

| 对象 | 为什么不能删 | 证据 |
| --- | --- | --- |
| `dev/check-all.sh` | 门禁唯一入口；串起 style、file-size、structure、doc-facts、doc-links、构建与全部审计。 | `dev/check-all.sh:156-173`；`Makefile:10,14` |
| `dev/audits/audit-support.lisp`、`dev/audits/audit-tools.lisp` | 前者提供每个审计的 `check` 与汇总，后者负责命令表按键 dump；删了几乎所有 `check-*.lisp` 都加载失败。 | `dev/audits/audit-support.lisp:4`（用法）、`dev/audits/audit-tools.lisp:8`（用法）；`dev/audits/README.md:23` |
| `dev/bootstrap.lisp` | 148 处 `(load …)`（分布在 156 个 `.lisp`/`.sh`/`Makefile` 中）指向它；`run.lisp:17`、`Makefile:43`、几乎所有审计与工具。 | `run.lisp:17`；`Makefile:43`；`dev/bootstrap.lisp:15-18` |
| `dev/check-structure.lisp` | 它显式要求 `eikonal.editor.base` 能脱离 chat 模型构建，然后加载 `eikonal.editor` + `eikonal.chat.harness` 并断言 harness 树已加载；删 harness 或改结构会让这条红。 | `dev/check-structure.lisp:40-55`（尤其 `:45-46`、`:59-60` 的 loaded 断言） |
| `dev/package-workspace.lisp` | 被 4 个审计 load：`dev/audits/check-auto-load.lisp:8`、`dev/audits/check-package-workspace.lisp:13`、`dev/audits/check-package-runtime.lisp:13`、`dev/audits/check-extension-neutrality.lisp:123`。 | 同上四行 |
| `dev/gate-status.sh` | 读 `.eikonal-gate.lock`、`dev/.gate.log`、`_eikonal-fasl`；AGENTS.md 与 dev/README 都把它当标准排查入口。 | `dev/gate-status.sh:15-16,32,50`；`AGENTS.md:24,36` |

### 4.4 入口、收编目录与运行时路径

| 对象 | 为什么不能删 | 证据 |
| --- | --- | --- |
| `run.sh` / `run.lisp` | 唯一启动入口；`run.lisp` 还负责 `eikonal.chat.harness` 的按需加载。 | `run.lisp:17,47,77,122`；`Makefile:10`；`README.md:20-26` |
| `cluffer/`、`esclados/`、`text-editing/`、`utilities/print-items/`、`stealth-mixin/` | 它们是**收编的上游**，不是可删的第三方目录；分别被 base / editor.base / text-editing 依赖。 | `code/base/eikonal.base.asd:3,5,11`；`code/gui/clim-esa/base/eikonal.editor.base.asd:14-31`；`text-editing/eikonal.text.editing.asd:14`；`eikonal.stealth-mixin` 见 §2.1 |
| `_eikonal-fasl/` | ASDF 输出目录；`gate-status.sh` 用它判断编译活跃度；`.keep` 是占位文件。 | `.gitignore:43-44`；`dev/gate-status.sh:50` |
| `dev/.gate.log` | 门禁日志；`gate-status.sh` 的进度与「卡住」判断都读它。 | `dev/gate-status.sh:16,32-43`；`.gitignore:54` |
| `.eikonal-gate.lock` | `check-all.sh` 与 `check-package-repos.sh` 共用的 flock 文件；删了会失去跨会话串行。 | `dev/check-all.sh:137-144`；`dev/check-package-repos.sh:8-16`；`dev/gate-status.sh:15,19-22` |

## 5. `code/` 下「只被旧路径引用」的专项结果

结论：**没有发现「只出现在 archive 文档里」的现存 `code/` 目录或文件。**

核实方法：

1. 把 `code/**/*.lisp` 与所有 asd 的 `:file` / `:module` 组件对齐；
   唯一的例外是 `code/themes/*/*.lisp`（不在 asd 里，但被主题加载器按目录发现，
   见 §4.2）和 `code/typesetting/test/*.lisp`（属于 `:module "test"`，解析器需展开模块前缀）。
   没有「既不在 asd、也不被目录发现」的孤立 `.lisp`。
2. 抽出 `documentation/archive/**/*.md` 里所有反引号包裹的 `code/…` 路径并检查存在性；
   现存路径都存在，唯一不存在的引用是 `code/syntax/fundamental`
   （旧架构文档里的历史路径，不是本 checkout 的现存文件）。
3. 因此 B6 在 `code/` 侧没有删除对象；这也符合 §0 的结论——系统全在用。

反过来，**`eikonal/documentation/` 这个空目录**是唯一一个「路径形状像代码树、
但完全没人用」的遗留物（§3 #1）。

## 6. 怎么验证一个候选真的没人用

> 下面是可复制的只读命令。把 `eikonal.typesetting` / 路径换成你要查的对象即可。
> 全部在仓库根执行。

```sh
cd /home/crf/.quicklisp/local-projects/eikonal

# 0) 先记录你查的是哪个 HEAD，避免和别人的工作树混淆
git rev-parse --short HEAD

# 1) ASDF 边：谁 :depends-on 它（含同级包仓库，排除生成的 dist/ 与收编目录）
grep -rn --include='*.asd' '"eikonal.typesetting"' . ../eikonal.* 2>/dev/null \
  | grep -v '/dist/' | grep -v '/cluffer/'

# 2) 谁 quickload / load-system / test-system 它（执行型消费者）
grep -rnE '\((ql:quickload|asdf:load-system|asdf:test-system)[[:space:]]+"eikonal\.typesetting"' \
  --include='*.lisp' --include='*.sh' --include='Makefile' . ../eikonal.* 2>/dev/null \
  | grep -v '/dist/'

# 3) 路径/脚本：谁在文本里提到（先看有没有调用者，再看是不是只有文档）
grep -rn --exclude-dir=.git --exclude-dir=dist --exclude-dir=cluffer \
  -E 'baseline-2026-10-28|probe-viewport|\.reload' .

# 4) 是否被 git 跟踪（跟踪的文件不能「悄悄删」，要走评审）
git ls-files --error-unmatch dev/bench/baseline-2026-10-28.sexp

# 5) 门禁到底跑不跑它（名字、run_audit 行、--list 三处都要看）
./dev/check-all.sh --list | grep -i 'image-animation' || echo '不在 --list 里'
grep -n 'run_audit' dev/check-all.sh | grep -i 'image' || echo '不在 run_audit 里'
grep -rn 'check-image-animation' dev/check-package-repos.sh || echo '不在 packages scope 里'

# 6) ASDF 之外的运行时发现（主题、包归档、document 格式都是按目录/注册表找的）
grep -rn 'load-theme\|builtin-theme-directory\|builtin-package-roots\|builtin-package-directory' \
  code dev | head -30

# 7) 符号级：内部协议（双冒号）也算消费者
grep -rn 'eikonal\.typesetting::' code dev ../eikonal.* 2>/dev/null | head -30

# 8) 空目录：没有文件、也没有被 git 跟踪，才是真遗留
find eikonal -type f
git ls-files eikonal
```

**判定规则（三步都过才删）**：

1. ASDF 图：`grep ':depends-on'` 与 `:in-order-to` 都没有它；
2. 执行入口：`grep` 的 `quickload` / `load-system` / `test-system` 为 0；
3. 运行期发现：主题/包/格式这类「按目录或注册表找」的路径，还要查
   `load-theme`、`system-relative-pathname`、`builtin-*-directory` 等间接入口。

三步都过，再按「标记废弃 → 至少一个发布周期 → 删」走；只过前两步的
（例如 `eikonal.chat.harness`、`code/themes/`）不要删。删完必须先跑
`./dev/check-all.sh --only '<相关审计>'`，再跑一次 `./dev/check-all.sh`（结构 + 构建）。

## 7. 边界与已知漂移

- 本表不评价 `dev/audits/` 里 100+ 个审计的质量；只回答「有没有人调用/加载」。
- 审计总数在文档里已经漂移：`dev/README.md:327` 写「114 个」，
  `dev/audits/README.md:1` 写「113 个 `check-*.lisp` + 2 个 `.sh`、`--full` 109 个」，
  而 `documentation/archive/2026-11-Q1-engineering-health.md:19` 写「111 个、--full 106 个」。B6 的结论不依赖这个数字；
  这正是 Q1-D2（数字自动生成）要收的口子。
- `dev/audits/README.md:106-107` 列了两个 animation 审计，但门禁不跑它们；
  这是「文档说有、实际没有」的一类漂移，建议在 Q1-A1/A2 里一并处理。
- 本盘点没有运行任何门禁，因此「消费者数」是静态计数，不是运行期覆盖率；
  一个系统即使被 load，也可能有死代码——那属于 Q1-A1 的审计信息量问题，不属 B6。

## 8. 附：本次盘点用到的关键事实来源

- ASDF 系统定义：`code/**/eikonal.*.asd`（14 个系统，逐行见 §2）。
- 依赖边：上表每一行的 `文件:行`，由 `grep -rn --include='*.asd'` 复核。
- 加载边：`grep -rnE '\((ql:quickload|asdf:load-system|asdf:test-system)…'` 复核。
- 路径存在性：`find` / `test -e` / `git ls-files`（只读）。
- 门禁接线：`dev/check-all.sh` 的 `run_audit` 名单 + `dev/check-package-repos.sh`。
- 运行时发现：`code/theme/loader.lisp`、`code/package/archive.lisp`、`code/package/manifest.lisp`。
- HEAD 与时间：`git rev-parse --short HEAD` = `7e6bc1f`，采样时间 `2026-11-04 23:03 +08:00`。

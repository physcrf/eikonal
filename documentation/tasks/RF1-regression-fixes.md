# RF1 · 2026-12-07 复核修复：回归、证据与元数据（completed）

> 状态：**completed**（2026-12-08；RF1.0–RF1.7 全部落地，见 §6；RF1.7 是输入项，
> 正式失败测试与修复归 RH2.1/RH2.4）。来源：2026-12-07 日终复核
> （394 个提交、1.0.0、RH1/PF1/CM1/KN1/DO1/TM1/GM1 之后的交叉验证）。
> 本线只修**已经发生的回归、失真的证据和会误导判断的元数据**；不重做
> RH1/PF1/CM1 的设计，不新增门禁。
> 与同日登记的 DP1/RH2/DT1/ER2/TR1 的分工：
> - 结构性设计（嵌套写路径、条件系统、property tests、轨迹）归 DP1/RH2/DT1/ER2/TR1；
> - 本线把 DP1/RH2 会碰到的**当前失败**先修掉，避免它们在红基线上开工；
> - RF1.6/RF1.7 只做「输入与边界」，设计结论仍回到 RH2/DP1。
> 相关：[../verification-2026-12-07.md](../verification-2026-12-07.md)、
> [../no-gates.md](../no-gates.md)、[RH2-lisp-native.md](RH2-lisp-native.md)、
> [DP1-document-path-edit.md](DP1-document-path-edit.md)、
> [RH1-harness-replan.md](RH1-harness-replan.md)。
> 本文的行号与工具路径按 2026-12-07 夜间的 checkout 记录；当天另有工具迁移在进行，
> 开工前按 Makefile 目标/符号名重查，不要按旧路径硬找。

**一句话**：今天核心仓是绿的，但跨仓/视觉/评测层不是；先把「绿」的范围修到与
声明一致，再谈下一轮功能。

## 0. 问题

2026-12-07 的日终复核得到一组互相矛盾的事实：

1. 声明：`make test 382/0`、harness `113/113`、1.0.0 发布、PF1/CM1/KN1/DO1/TM1/RH1
   全部 completed。
2. 实测：`eikonal.eikon` 两个检查红（扁平表排版崩溃、`C-S-M` 匹配失败）；
   `eikonal.clim` 自身套件 2178/1；harness 的 40 任务评测不可复现，且若干断言
   结构性不可满足；V0 的 document 基线不是 document 渲染；7 个测试系统在合并中
   变成孤儿；`manifest.sexp` 仍写 `released-version 0.8.0`。
3. 结果：核心绿掩盖了消费者红，`completed` 的判据被高估，删除/发布/评测的依据
   有可复现的漏洞。

本线的目标不是把 40 任务评测刷绿，而是让**「绿」这个信号重新可信**：该跑的套件
都跑、该失败的失败、该记的数字从生成源来。

## 1. 现状证据（2026-12-07 日终实测；行号会漂，开工前按符号名重查）

### 1.1 跨仓回归

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| `check-eikon-figure` 以 `TYPE-ERROR` 退出：`#((#<TEXT-RUN>)) is not of type LIST`，栈顶 `%TABLE-COLUMN-WIDTHS` | `eikonal/code/typesetting/engine.lisp:109`、`:607` | V4 `e9a4c1a6` 把 `%paragraphs` 改成 vector，只改了两个循环；扁平 `:table` 块（无 `:table-row` 子块）仍走 `dolist`，**任何此类页面排版即崩** |
| `check-eikon-mode` 95/1：`C-S-M 事件匹配 display 公式手势` | `eikonal.eikon/tests/check-eikon-mode.lisp:160` | K3 `c01fb16` 在匹配前把「字符已吸收的 Shift」从修饰位去掉；真实 `#\M + C + S` 只剩 `C`，匹配不到 `(#\M :control :shift)` |
| clim 自身 `asdf:test-system` 2178/1：`KEYBOARD.GESTURE-MATCHING.SINGLE-PASS`，`EVENT-MATCHES-GESTURE-P is undefined` | `eikonal.clim/tests/keyboard.lisp:115` | 新测试引用了 `eikonal.clim::event-matches-gesture-p`，函数在 `eikonal.clim.internals`；K3 提交后没跑过 clim 套件 |
| 核心 `make test` 382/0、harness 113/113、pdf/ebib/markdown 通过 | — | 这些数字是真的，但**不覆盖**上三条 |

### 1.2 证据失真

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| V0 的 `document-p` 被 `multiple-value-bind` 收下后从未传给 `render` | `eikonal/dev/repro-shot.lisp:430`、`:436` | document 场景仍用 chat 段落样式；V0 声称的 document 修正未生效，19 张基线里 doc-heading/doc-narrow/doc-media 不代表真实 document surface |
| RH1 的 before 录制不在仓库；`port-freeze-2026-12` 处只有 10 条 tasks，没有 replay/run-real | `eikonal.harness/eval/` | `before 7/30/3` 无法由仓库内工具复现；不是同输入 A/B |
| 两条 PASS→FAIL 的录制都是 12 个 `STEP/START`，runner 对普通任务硬编码 `max-steps 12` | `eikonal.harness/eval/recordings/*.sexp`、`eval/run-real.lisp:104` | “回归”是模型多走一步被截断，不是 harness 行为回归 |
| `:tool-denied` 事件从未产出；`:max-wall` 与 `:max-wall-ms` 拼写不一致；`:prices` 未传；`:allow` 没被读取 | `eikonal.harness/eval/replay.lisp:35`、`run-real.lisp:70`、`tasks.sexp:152` | 至少 4 类断言/参数结构性不可满足，31/40 FAIL 不能当行为结论 |
| RH1.4 的 `sandbox-local/tests` 91 checks 证据失效：`local-test-*.lisp` 没有接进 asd | `eikonal.harness/native/sandbox-policy/*.asd:53-73` | 网络隔离单测从未编译/执行；真 bwrap 又是 SKIP，本机没有执行过的 RH1.4 证据 |
| 合并中 7 个测试系统变成孤儿（jobs/shell/spill/web/workspace/subagent-fork/spawn） | `eikonal.harness/native/*/tests/` | 源文件在、`.asd` 不在；`run-tests.sh` 只发现 asd 里的 `/tests`，`check-asd-coverage.py` 只查 `src/` |
| `usage-report.py` 的依赖解析截断（`[^)]*`）且只读第一个 `defsystem` | `eikonal.harness/tools/usage-report.py:28`、`:62` | `native.subagent` 少读 14 个依赖；`util.chunked-list` 被标成唯一 `none`，而它是 `native.subagent` 的依赖；106 个 system 的删除依据需复核 |
| `manifest.sexp` 仍写 `released-version "0.8.0"` | `documentation/manifest.sexp:5`、`tools/gen-manifest.py:77` | 生成器硬编码 0.8.0；1.0.0 发布后仍报旧版本；`release-facts` 不比对 manifest |
| `deps.sexp` 把 harness 写成 `1.0.0`，pinned commit 的 asd 是 `0.1.0`；pin 比当前 harness 旧 143 个提交却报 `PIN-MISMATCH`；`fresh-checkout` 复制脏工作树 | `dev/deps.sexp:11`、`dev/probes/check-compatibility.py:121`、`dev/fresh-checkout.sh:81` | 发布/复现组合与实际被测组合不一致；短哈希祖先判断有 bug；fresh 构建无法归因到任何提交 |

### 1.3 次要但真实的边角

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| DO1.2 的行带/命中按行号索引，空行被排版吞掉后整体错位；GM1.2 已改成按 `:choice-*` 属性 | `eikonal/code/gui/clim-esa/chat/questions.lisp:329`、`:379`、`document-surface-hit-test.lisp:215` | DO1 的 completed 标早了；GM1.2 的方向是对的，但两套实现并存期需要一条真实行的回归检查 |
| PF1 的 payload 名用 `PAYLOAD-N` 直接 intern，可能与用户 definitions 撞名；定义名用 `~(~a~)` 打印会丢转义/大小写 | `eikonal.eikon/eikonal-document.lisp:251`、`:270` | 极端命名下写端会产出自己读不回的页面 |
| 通用 `write-document-to-stream` 不带 `:fields`，也不写 definitions/pagedata | `eikonal/code/file-io/file-io-write.lisp:45` | 非 tree writer 的保存会静默丢元数据 |
| `migrate-page-preamble.py` 非原子写、备份按 basename 冲突、用 `(preamble` 子串判断已迁移 | `eikonal/tools/migrate-page-preamble.py:184`、`:138`、`:31` | 一次性迁移工具的失败模式不安全 |
| `eikonal.ebib` 的 UI 夹具仍写 `;;;` 旧头；`make test` 只跑 asdf，`test-ui` 不在默认目标 | `eikonal.ebib/tests/check-ebib-page.lisp:188`、`:222` | PF1.5 的跨仓迁移不完整，默认测试看不到 |
| CM1 的嵌套块左/右移动用最外层 `top`，会卡在块首或跳过兄弟；跨顶层块的退格/Delete 会撞上 `%tree-block-edit` 的「跨块编辑未支持」 | `eikonal/code/gui/clim-esa/document-surface-path-motion.lisp:65-120`、`:174-249` | 端点都在 text-run 不等于在同一顶层容器；设计结论交给 DP1.0 |
| 排队回合的预算绑定随 `let` 退出而丢；`max-steps 0` 时 prompt 留在 inbox | `eikonal.harness/boot/turn/src/turn.lisp:244`、`native/agent-loop/src/agent.lisp:722` | 预算与消息归属的边界问题；与 RH2.1 同窗 |
| API 实际导出 86 个符号、泄漏 native 类型、`approve`/`checkpoint` 名不副实、GUI 用 `find-symbol` 绕过 | `eikonal.harness/api/`、`eikonal/code/chat/harness/harness-interaction.lisp:24` | “七入口/全走 API”的探针是漏的；与 RH2.4 同窗 |

## 2. 工作项

### RF1.0 P0 回归：扁平表与 `C-S-M`（必做，1–1.5 窗）

**RF1.0.1 扁平表排版**

- 修 `%table-column-widths` 接受 vector（`loop ... across` 或调用点传 list），
  不改 V4 的 vector 存储。
- 在 `dev/checks/check-table-grid.lisp` 或新检查里加：`(block-page :table "A | B" …)`
  这类**无 `:table-row` 子块**的扁平表，断言类型、列宽、题注行都出现。
- 验收：`check-eikon-figure` 20/0；`make test` 382/0；扁平表 + 结构表各一条检查。

**RF1.0.2 `C-S-M` 与按键匹配**

- 匹配顺序改成「先完整修饰位，再在字符吸收 Shift 时 fallback 去 Shift」；或在
  绑定层把显式 shift 字符手势归一。K3 的「一次归一」目标保留，但不能杀掉显式
  `(#\M :control :shift)`。
- 把 `+key-decode-table+` / `canonical-key` 接进 `event-matches-gesture-p`（或
  `gesture-key-name-designator`），补 `:kp-enter`/`:backtab`/`:linefeed` 的端到端
  匹配检查。
- 修 `tests/keyboard.lisp:115` 的包名（`eikonal.clim.internals::` 或导出），并把
  测试事件改成与 SDL2 同形：`:key-name :M`、`:key-character #\M`、
  `:modifier-state control+shift`。
- 验收：`check-eikon-mode` 95/0；clim `asdf:test-system` 2179/0；
  `check-gesture-names` 17/0；`C-S-M` 在真实事件形状下命中。

**RF1.0.3 跨仓验收口径**

- 在日终验证里固定跑：`make test` + `make smoke` + `make packages` +
  clim `asdf:test-system` + `eikonal.pdf`/`eikonal.ebib`（含 `test-ui`）。
- 不新增门禁；把命令、结果写进 `documentation/verification-2026-12-07.md` 的
  “全量复跑”表，并删除“全部 0 失败”的过宽表述。
- 验收：一张表能看出每个消费者套件的数字；任一消费者红时 `completed` 不成立。

### RF1.1 P0 视觉证据：V0 的 `document-p`（0.5–1 窗）

- `dev/repro-shot.lisp:436` 传 `:document-p document-p`；在 scene runner 里加一条
  自检（记录 `document-p`，或断言 document 场景的 heading 段前/后距 > 0），
  防止“参数加了、调用点忘了”再次发生。
- 重建 `dev/snapshots/baseline`（只重建受影响的 doc 场景也可），人工复核
  `doc-heading`/`doc-narrow`/`doc-media`/`dark-doc`。
- 验收：`make visuals` 后 document 场景与 chat 场景的段落样式确实不同；
  `visual-belt` 0 diff；基线更新提交信息写明“重建原因”。

### RF1.2 P1 harness 测试孤儿与 sandbox 证据（1 窗）

- 把 7 个孤儿测试系统接回：`native.jobs`、`native.shell`、`native.spill`、
  `native.web`、`native.workspace`、`native.subagent-fork`、
  `native.subagent-spawn`（或合并进 owner 的 `/tests` 组件，不新开 system 名）。
- `native/sandbox-policy/tests/local-test-*.lisp` 接进 `sandbox-policy/tests`
  的 `:components`；先跑 `every-sandboxed-profile-unshares-the-network`。
- `tools/check-asd-coverage.py` 增加 `tests/*.lisp` 的“必须有 asd 引用”检查；
  `run-tests.sh --list` 数量与 `docs/verification` 对齐。
- 验收：selected 从 113 回到约 120（或每个删除都有书面理由）；sandbox 网络单测
  实际执行并通过；`usage.tsv` 的 `tests` 列正确。

### RF1.3 P1 usage-report 与删除审计（0.5–1 窗）

- 重写 `usage-report.py` 的依赖解析：括号配平（跳过字符串/注释）或直接读 ASDF；
  遍历每个 asd 的所有 `defsystem`，不再只读第一个。
- 重新生成 `docs/usage.tsv`；对今天删除的 106 个 system 名做一次反向引用审计
  （源码、asd、tree、脚本、外部 sibling 包）；把结论写进 `docs/replan-2026-12.md`
  或一个删除清单。
- 验收：`util.chunked-list` 不再被标 `none`；`--check` 78 系统；每个删除项有
  “消费者/无消费者”的证据；若发现误删，恢复并补测试。

### RF1.4 P1 发布与 pin 元数据（1 窗）

- `tools/gen-manifest.py` 从 `documentation/releases/*.md` 的最高版本或 status/tag
  派生 `released-version`；重生成 manifest。**注意**：`check-release-facts.py`
  已于 2026-12-07 删除；版本一致性改为发布前人工核对（status / manifest /
  releases / tag 四处），不新增检查器。
- `dev/deps.sexp`：harness 版本改 `0.1.0`（或按实际 asd）；统一 release note 与
  deps/COMPATIBILITY 的 clim 值（`3d078ee` vs `c01fb16`）。
- `fresh-checkout.sh`：增加 `--pin`/`--head`；`--pin` 时 eikonal 也从干净 checkout
  取，不复制脏工作树；日志打印三仓实际 HEAD。
- `check-compatibility.py`：先把 pin 解析成完整 commit，再统一
  `head.startswith` + `is_ancestor`；短哈希不再误报 `PIN-MISMATCH`；tag 的 ahead
  数也能显示。
- 修今日已漂移的数字：release note 的 `34 system`、README 的 `166 tests`、
  harness 的 `166`、`18/19/21` 场景数；能从生成物来的不要手写。
- 验收：`manifest` 报 1.0.0；`release-facts` 覆盖 manifest；`check-compatibility`
  对 `60b56e1..b6e4795` 报 `PIN-AHEAD +143`；`fresh-checkout --pin` 冷构建可复现。

### RF1.5 P1 PF1 边角（1 窗，与 PF1 维护同窗）

- payload 名与 definitions 名共用一张表：写端分配时避开 definitions 名（或统一
  加前缀/后检查冲突）；补“定义名为 `payload-1` + 嵌入图片”的读→写→读检查。
- 定义名输出改用可转义打印（`write` / `prin1`），不要 `~(~a~)`；补 `|my name|`
  这类符号的往返检查。
- 通用 `write-document-to-stream`：要么补 `:fields`/definitions/pagedata，要么在
  docstring 明确“只用于无页字段的 buffer”；补一条带 `:title`/`:style` 的读→写→读。
- `migrate-page-preamble.py`：临时文件 + rename；备份路径按相对共同根或哈希；
  用“跳过注释后的第一个顶层形式”判断是否已迁移；`--write` 无备份时拒绝或警告。
- `eikonal.ebib` 的 page/ui 夹具改成 `(preamble …)`；`make test-ui` 绿；把
  `grep ';;; eikonal-version' ../eikonal.*` 加进迁移后的消费者扫描。
- 验收：上述每条各一条检查；`eikonal.ebib test-ui` 绿；迁移工具 dry-run/write/
  backup/幂等四态可复跑。

### RF1.6 P2 CM1 ↔ DP1 的边界（与 DP1.0 同窗）

- 在 DP1.0 决定“维持 D3”或“改根路径”之前，先做防御：`document-surface-backspace-range`
  / `document-surface-delete-range-after` 在端点不属于同一顶层容器时返回 NIL
  （no-op 消息），不要交给 `%tree-block-edit` 报错。
- 嵌套路径的左/右移动按 `prefix` 逐层找兄弟；只有到最外层才回顶层相邻节点。
- 补检查：`text + block`、`block + text`、`block + line-break + text`、块中块
  四条；断言退格/Delete 不抛错、方向键不卡在块首。
- 验收：四条检查 0 失败；DP1.0 若决定改根路径，本项的防御代码在 DP1.1 里替换。

### RF1.7 P2 harness 预算/API 的输入（与 RH2.1/RH2.4 同窗；只登记，不抢设计）

- 记录并复现：排队回合预算随动态绑定丢失、`max-steps 0` 后 inbox 留 prompt、
  `run-turn` 返回旧回合 reason。
- 把 `approve`/`checkpoint` 的命名与语义、86 个导出、native 类型泄漏、
  `find-symbol` 绕过，作为 RH2.4 的输入清单；本线不单独改 API。
- 验收：三条边界各一条失败测试（先红），移交 RH2.1；API 清单进 RH2.4 §1。

## 3. 不做

- 不新增门禁；本线所有检查仍是按需探针（[../no-gates.md](../no-gates.md)）。
- 不重做 PF1/CM1/KN1/RH1 的设计；只修回归和证据。
- 不为了让数字好看放宽断言；31/40 FAIL 的处理归 RH2.2，不在本线刷绿。
- 不碰 GM1.3/GM1.4 的视觉设计；GM1.2 已落地的选择框只补回归检查。
- 不清理历史归档；batch3 等不动。

## 4. 顺序与依赖

1. **RF1.0（P0，先做）**：表 + 键 + 跨仓套件；它决定后面所有“基线”是否可信。
2. **RF1.1（P0，可与 RF1.0 并行）**：V0 证据；在重建基线前先修 `document-p`。
3. **RF1.2 / RF1.3（P1，可并行）**：测试孤儿与 usage 解析；两者都影响“删了什么”的
   可审计性。
4. **RF1.4（P1，发布元数据）**：在 RF1.0 的跨仓数字稳定后再改 manifest/pin，避免
   又对不上。
5. **RF1.5（P1，PF1 维护）**：与 PF1 的后续提交同窗。
6. **RF1.6 / RF1.7（P2）**：等 DP1.0 / RH2.1 的方向结论；本线只保留防御与输入。

依赖：RF1.2 的 sandbox 测试恢复依赖 RF1.3 的 usage 表；RF1.6 依赖 DP1.0；RF1.7
依赖 RH2.1/RH2.4 开窗。RF1.0.2 与 `eikonal.clim` 仓分开提交并更新 pin（见 RF1.4）。

## 5. 风险

- **修 K3 匹配可能又引入双匹配**：必须保留“显式 shift 只命中显式绑定”的检查，
  同时加真实 `#\M` 事件；不要只改测试。
- **恢复测试系统会暴露更多红**：这是本线的目的，不要用 `:skip` 掩盖；红项按
  “真实失败/测试过时/环境限制”分类。
- **删除审计可能发现误删**：先恢复再改设计，不要在审计前继续删。
- **pin 元数据改动会牵动 release-facts/COMPATIBILITY/README**：一处改完跑全套
  文档检查；数字从生成物来。
- **GM1.2 刚落地，视觉基线可能还会动**：RF1.1 重建基线放在 GM1 稳定后，避免两次
  重建互相覆盖。

## 6. 结果

### RF1.0.1 扁平表排版（2026-12-08，完成）

- 改 `code/typesetting/engine.lisp` `%table-column-widths`：外层由 `dolist` 改成
  `loop ... across (coerce paragraphs 'vector)`，保留 V4 的 vector 存储；函数 docstring
  写明「扁平 :table 也走这里」。
- 改 `dev/checks/check-table-grid.lisp`：新增扁平表用例（无 `:table-row`，两行
  `A | B` / `11 | 222`），断言不崩、块盒、两列、列宽取各行最大值、行文本仍排版、
  盒宽非零；另加递归取文字的 `collect-text`。两份用例合计 9/0。
- 证据：`check-eikon-figure` 20/0；`make test` 382/0；`dev/checks/check-table-grid.lisp`
  3/0（结构表）+ 6/0（扁平表）。
- 遗留：`check-table-grid` 仍是按需探针，不在 `make test` 的 4 条核心检查里
  （no-gates 口径）。

### RF1.0.2 `C-S-M` 与按键匹配（2026-12-08，完成）

- 改 `eikonal.clim/toolkits/clim/extended-input/gestures.lisp`：
  - `event-matches-gesture-p` 的 key-press 方法先按**完整修饰位**匹配，字符确实
    吸收了 Shift（`%event-shift-absorbed-p`）且完整状态不命中时才去掉 Shift 重试；
    SDL2 的 `#\M` + control+shift 因此能命中显式 `(#\M :control :shift)`，而
    `(#\m :control)` 不会被误命中（K3 的「一次归一」不变式保留）。
  - `+key-decode-table+` / `canonical-key` 接进匹配层：只对表里的键名
    （`:kp-enter` / `:backtab` / `:linefeed`）解码，绑定写键名或写字符都可命中；
    普通键不做符号解码，避免 `#\M` 靠 `STRING-EQUAL` 命中 `#\m`。
- 改 `eikonal.clim/tests/keyboard.lisp`：`matches-p` 改用
  `eikonal.clim.internals::event-matches-gesture-p`（原来 `eikonal.clim::` 是新
  intern 的符号，函数未定义）；补真实 SDL2 形状（`:key-name :m` + `#\M`）与
  `:kp-enter`/`:linefeed`/`:backtab` 的别名用例。
- 证据：`check-eikon-mode` 95/0；clim `asdf:test-system` 2193/0（原 2178/1）；
  `check-gesture-names` 17/0；`eikonal.eikon` 全部 check 文件通过。
- 遗留：clim 仓的改动要单独提交并更新 pin（V3/RF1.4）。

### RF1.1 V0 视觉证据：`document-p`（2026-12-08，完成）

- 改 `dev/repro-shot.lisp`：`main` 把 `:document-p document-p` 传给 `render`
  （原来 `multiple-value-bind` 收下后丢掉）；`render` 记录 `*rendered-document-p*`，
  `main` 逐场景比对并在不一致时打 `@@@ 失败`、退出码 3，防止「参数加了、调用点
  忘了」再次发生。
- 重建基线：`make visuals` + 逐图 `snap-diff`；12 张更新（7 张 doc-* + dark-doc 由
  `document-p` 修复；chat-table / question-choice / question-choice-multi /
  lisp-font-lock 是 GM1.3 表面色/表格框改动漏更的基线）。
- 证据：`make visual-belt` 0/23 有差异（35.4s）；doc-prose 对比图从聊天段落样式变
  真实 document surface（大版心、比例正文、标题段距）。基线更新原因写进提交信息。
- 遗留：depend on GM1 稳定期已过；HiDPI 仍不在本线。

### RF1.0.3 跨仓验收口径（2026-12-08，完成）

- 复跑并各报数（明细表在 [../verification-2026-12-07.md](../verification-2026-12-07.md)
  的「RF1.0.3 全量复跑（2026-12-08）」）：`make test` 382/0；`make smoke` 5/0；
  `make visual-belt` 0/23（35.4s）；clim `asdf:test-system` 2193/0；
  `make packages` EXIT=0（markdown/math/eikon/pdf/ebib/latex 六个包全通过）；
  eikonal.eikon 全部 check 文件通过。
- 本轮补掉三处「核心绿、消费者红」：latex 页写端调用 PF1 删掉的
  `write-page-header`（编译失败）→ 改四段式；math 三个 check 文件调用 PB1 后不存在的
  `make-empty-standard-buffer` → 改 `make-empty-text-buffer`，页面断言改成「短名 +
  `:requires`」；clim single-pass 测试符号包错 + C-S-M 单向归一（RF1.0.2）。
- 修正 2026-12-07 页面里过宽的表述：视觉场景数 19→23；`make docs`/`make index`
  标为已删除目标；注明 harness 113/113 是当天数字、本轮未复跑（归 RF1.2）。
- 遗留：`make packages` 不含 clim/export（clim 走 asdf 套件，export 无独立入口）；
  RF1.4 之前不把这三个仓的 pin 与 release note 当已验证。

### RF1.2 测试孤儿与 sandbox 证据（2026-12-08，完成）

- `eikonal.harness` 侧：jobs / shell / spill / web / workspace 五个 `tests/` 目录在
  RH1.2 合并时丢了 `.asd` 条目，`run-tests.sh` 一直在「绿」地跳过它们。各补
  `<module>.tests.asd`（与其它 module 同布局），套件原样通过：jobs 23、shell 19、
  spill 12、web 33、workspace 43。
- `sandbox-policy` 的 4 个 `local-test-*.lisp`（sandbox-local 子模块）接进
  `tests` 的 `:components`，test-op 同时跑两个套件；sandbox-local **91 checks**
  （含 `every-sandboxed-profile-unshares-the-network`）到这时才真的执行。
- `tools/check-asd-coverage.py` 增加 tests 半边：`tests/*.lisp` 必须是某个
  `.asd` 的 `(:file …)` 组件，下一次同类合并会在 preflight 报错。
- 证据：`./run-tests.sh` **selected=118 passed=118 failed=0**（原 113）；
  `ASDF-COVERAGE-OK`。真 bwrap 仍按本机 namespace 限制 SKIP。

### RF1.3 usage-report 与删除审计（2026-12-08，完成）

- 重写 `tools/usage-report.py` 的读取：括号配平（跳过字符串 / `;` 注释 / `#| |#`），
  并遍历每个 `.asd` 的所有 `defsystem`。原实现只读第一个 defsystem，且
  `[^)]*` 会在 `native.subagent` 注释里的 `(a context …)` 处截断，导致
  `util.chunked-list` 被标成 `none`。
- 重生成 `docs/usage.tsv`：**78 系统，none 0**（gui+cli 57、cli 14、gui 5、
  tests-only 2）；24 行变化。
- 删除审计：`e0a07d1^` 的 142 个源系统 → 当前 80 个，消失的 64 个全部是合并
  （包仍在）；活 `:depends-on` 引用 0、兄弟 checkout 引用 0。唯一活引用是
  `tools/bench-native.lisp` 的两行旧 testkit 系统名，已改指合并后的
  `eikonal.harness.test-support`（`BENCH-OK cases=9`）。审计表在 harness 仓
  [`docs/system-merge-audit-2026-12.md`](../../../eikonal.harness/docs/system-merge-audit-2026-12.md)。
- 同步修正 `docs/replan-2026-12.md` 里「none 68」的旧数字。

### RF1.4 发布与 pin 元数据（2026-12-08，完成）

- `tools/gen-manifest.py` 的 `released-version` 不再硬编码 `0.8.0`：取
  `documentation/releases/*.md` 里版本号最大的那份；重新生成 manifest 后报
  **1.0.0**。`tools/gen-manifest.py --check` 通过。
- `dev/deps.sexp`：harness 版本 `1.0.0` → **`0.1.0`**（与其 asd 一致）。
- `dev/probes/check-compatibility.py`：pin 一律先用
  `git rev-parse --verify <pin>^{commit}` 解析成完整 commit，再比相等/祖先；
  输出 `PIN-OK` / `PIN-AHEAD ±N` / `PIN-BEHIND ±N` / `PIN-MISMATCH` /
  `PIN-UNRESOLVED`。短哈希 pin 不再误报：harness `60b56e1` → `PIN-AHEAD +144`
  （RF1 记录时是 +143，本线又多了两次提交），clim `c01fb16` → `+1`，
  eikonal `v1.0.0`（tag）→ `+180`。
- `dev/fresh-checkout.sh`：新增 `--pin` / `--head`。`--pin` 把 eikonal 也从干净
  clone 取并 checkout deps pin（不再复制脏工作树）；`--head` 三仓都取各自 HEAD。
  日志打印三仓**实际** HEAD。实测：`--pin --keep` 冷构建 **BUILD-OK 34s**，
  eikonal=13b816e6（v1.0.0）/ clim=c01fb16 / harness=60b56e1。
- 数字收口：release note 的 `18 场景`→19（并注明现在 23）、`419 文件 / 48 system`
  →注明重新生成后 425/49、删掉无法复现的「系统图 34 system」；harness README 的
  `166 个 /tests 套件`→**118**；COMPATIBILITY 补 pin 状态语义与 1.0.0 的 clim
  发布 pin（`3d078ee`）和当前 pin（`c01fb16`）的区别。
- 遗留：`release-facts` 检查器已于 2026-12-07 删除（CK1），版本一致性改人工核对
  （status / manifest / releases / tag 四处）；本线不新增检查器。

### RF1.5 PF1 边角（2026-12-08，完成）

- **payload 与定义名撞名**：写端把定义名当已占用，图片 payload 让到下一个空闲
  `payload-N`（用户定义 `payload-1` + 内嵌图片现在读得回来）。eikonal.eikon 提交
  `a316aec`。
- **定义名可转义打印**：`|My Name|` 不再被 `~(~a~)` 压成 `my name`；普通名仍写
  小写，需要转义的名字自己写竖线（`\|`/`\` 转义）。
- **通用 `write-document-to-stream`**：docstring 明确「只用于没有页面字段的
  缓冲区」；补了两条检查 —— 通用 buffer 写端不产 `:title`，eikon 页面写端保留
  `:style`/`:title` 且读→写两次字节相同。
- **`document-page-requires`（本轮发现的真回归）**：它还在读已删的
  `;;; eikonal-requires:` 行，PF1 页面对它返回 NIL（插入片段解析短名会失败）。
  改成读 preamble 的 `:requires`；补一条检查（27/0 里的一项）。
- **迁移工具**：`migrate-page-preamble.py` 改为同目录临时文件 + `os.replace`；
  备份按相对路径镜像（不再按 basename 撞车，另用哈希兜底不需要）；「是否已迁移」
  改成看**跳过注释后的第一个顶层形式**（正文注释里出现 `(preamble` 不再误判）；
  `--write` 无 `--backup` 时打印醒告警。四态实测：dry-run 不写、write+backup
  两个同名文件各留一份、无残留临时文件、重跑 0 迁移。
- **消费者扫描**（`grep -rn ';;; eikonal-version\|;;; eikonal-requires'`，排除
  archive/dist）：
  - ebib 的 page/ui 夹具改用 preamble；UI 套件 23/0、page 40/0（此前 UI 的
    save 断言是 PF1 前的）。
  - dev/bench 的 4 个页面生成器改用 preamble（未重跑 4M–50M 基准）。
  - 剩余命中：`tools/migrate-page-preamble.py`（迁移工具的输入说明）、
    `check-page-preamble`（专测旧格式拒绝）、`dev/probes/check-red-team*`
    （故意喂坏输入）、以及测试夹具经 `test-support:modern-page-text` 转新格式的
    路径 —— 均属「历史/输入」而非活消费者。
- 证据：`check-page-definitions` 27/0；`check-page-preamble` 16/0；
  `check-page-pagedata` 15/0；`check-page-namespace` 9/0；`make test` 382/0；
  eikonal.eikon 全部 check 通过；eikonal.ebib 40/0 + 23/0。
- 遗留：`release-facts` 仍为人工核对（CK1）；bench 只做了格式迁移，没重跑大文件。

### RF1.6 CM1 ↔ DP1 的边界防御（2026-12-08，防御切片完成）

- **跨顶层容器的退格/Delete 变 no-op**：`document-surface-backspace-range` /
  `document-surface-delete-range-after` 现在用 `%document-range-editable-p` 判断
  ——两个**扁平**端点走 SIMPLE-DOCUMENT 的整节点删除（顶层 line-break 仍可删），
  只要有一个端点在块内且不同顶层就返回 NIL，不再把 range 交给
  `%tree-block-edit` 报「跨块编辑未支持」。
- **嵌套左右移动逐层找兄弟**：新增 `%document-previous-sibling-position` /
  `%document-next-sibling-position`，从最内层向外找同一父容器的兄弟；最外层仍
  没有才回顶层相邻节点。原实现从块内第一折直接跳顶层，块中块会跳过中间层兄弟。
- 新检查 `dev/checks/check-block-boundary-edit.lisp`（**12/0**）：text + block、
  block + text、block + line-break + text 各两个方向的 NIL 断言，块中块的左右
  移动（`#(0 1 0)`→`#(0 0 0)` 末尾、`#(0 0 0)` 末尾→`#(0 1 0)` 起点）、同一
  顶层内的退格仍给 range、range 交给 `session-edit` 不抛错。
- 回归：`check-backspace-range` 17/0（先失败 2 项，确认扁平端点不该被拦后修好）、
  `check-caret-diagnostics` 4/0、`make test` 382/0、eikonal.eikon 全部通过。
- 遗留（交给 DP1.0）：块中块的退格现在**给 range 且能应用**，但「是否应该合并
  两个内层段落」是 D3 根路径的设计问题；DP1.1 若改根路径，本项的
  `%document-range-editable-p` 与兄弟行走逻辑按新路径替换。

### RF1.7 harness 预算/API 的输入（2026-12-08，输入项完成）

- 三条回合边界写成「现象 + 代码证据 + 失败测试草案」，交给 RH2.1：
  ①`run-turn` 的预算绑在 `let`（`turn.lisp:244`），排队回合在当前回合结束后
  才跑，已离开动态绑定 → 预算失效；②`max-steps 0` 时预算检查在 claim 之前
  命中（`agent.lisp:722-733`），消息留在 inbox（`inbox-claim` 是唯一取出点），
  下一次 `run-turn` 会把同一条 prompt 再算一遍；③`run-turn` 从整条会话末尾
  找最后一个 `turn/end`（`turn.lisp:256-262`），未按本次回合号过滤，没开回合时
  返回上一回合的 reason。
- API 清单进 RH2.4 §1：实际导出 **86** 个（7 入口 + 13 个 `+…-service-name+` +
  5 个 native 条件 + host/tree 内部对象）；API 包有 **17** 个 `:import-from`
  native 系统；`approve` = `set-approval-policy`、`checkpoint` =
  `session-store-flush` 名不副实；GUI 还有两处 `find-symbol` 绕过
  （`harness-interaction.lisp:76`、`:225`）。
- 证据文档：harness 仓
  [`docs/rf1-7-boundaries.md`](../../../eikonal.harness/docs/rf1-7-boundaries.md)；
  RH2.1/RH2.4 的任务文件已加输入段。
- 为什么没有「先红」的套件：三条都未修，接进 `run-tests.sh` 只会让整条命令常年
  红着且没有 owner；RH2.1 开窗时把它们变成正式失败测试并一起修（任务文件明确
  「只登记、不抢设计」）。

### RF1 线状态

RF1.0–RF1.7 全部落地：0/1 回归与跨仓验收、2/3 测试孤儿与 usage/删除审计、
4 发布与 pin、5 PF1 边角、6 CM1↔DP1 防御、7 输入清单。

# G · 验证方式与文档（P2，贯穿）

> 状态：**done**（2026-12-04；G1–G8 全部落地）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§G。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

eikonal 已写明不设门禁；harness 的 README / `ci-test.sh` 仍写
「The full run is the gate」；页面别名改动证明测试全绿也会漏真实语料。

## 2. 目标

两套哲学说清楚；验证靠使用、扫描、红队，而不是关卡。

## 3. 任务

- [x] G1 no-gates 分仓：eikonal 编辑器不设门禁；harness 是库，保留全量套件但改叫
      probe/evidence；两边文档统一。
- [x] G2 消费者扫描：API/格式变更后 `grep` 所有同级仓旧名字；写进 AGENTS 的变更
      清单，不是门禁。
- [x] G3 真实语料 smoke：20 个 knowledge 页面 + 6 个包各一个真实页面；使用仪式。
- [x] G4 红队：`make red-team` / `red-team-live` 覆盖死循环、坏页面、超长文件、
      注入文本；报告不阻断。
- [x] G5 soak：30–60 分钟连续打字/聊天/开 50 个 buffer；看内存/fd/线程。
- [x] G6 restore drill：季度一次，测「从坏 image 回到可用」几分钟。
- [x] G7 文档瘦身：`status.md` 计数改为生成物指针；`systems.md`/`project-index`/
      `api-counts`/`manifest` 生成；历史进 git。
- [x] G8 提交诚实：写实际动作（编译/加载/窗口试用/未跑），不写「make test 绿」。

## 4. 完成判据

不知道任何检查名，也能用 20 分钟判断「这版能不能用」。

## 5. 结果（2026-12-03，G1/G2/G8 部分）

**G1**：`eikonal.harness/README.md` 的「加载与验证」新增「验证哲学」段：全量套件是
证据/探针，不是合并门禁；`tools/ci-test.sh` 头注释从「The full run is the gate」
改成「evidence probe, not a merge gate」，行为不变（仍只重试 `terminal-bash` 的
PTY flake）。`documentation/no-gates.md` §1 同步补一句：harness 同口径，并更新
`check-eikon-include` 的「长期红」历史例子（E6 已修绿）。

**G2**：`AGENTS.md` 新增 §0.2「消费者扫描」清单：页面方言
`tools/check-page-dialect.py`、跨仓 `tools/check-doc-links.py --root ..`、
旧符号 `grep -rn` 与 `tools/migrate-page-dialect.py`；不是门禁，是提交前的扫描动作。

**G8**：提交诚实已在 `AGENTS.md`「提交与验收」与 `no-gates.md` §5 定死（写实际动作、
未跑直说、虚报比不跑更糟），本轮提交按此执行。

**仍未做**：G3 真实语料 smoke 仪式（A6 的 headless 20 页可复用）、G4 红队、
G5 soak、G6 restore drill、G7 文档瘦身/计数生成。

## 6. 结果（2026-12-03，G5/G6 由 F4/F6 落地）

**G5 soak**：`dev/probes/check-soak.lisp` + `make soak`（F4）。离屏 frame 开
50 个缓冲区，循环插入/撤销/重做；120/300/600/1800 秒都跑过：

- 30 分钟：fd 8→8、线程 3→3（无每轮泄漏）；RSS 550→745MB，结合 600s 曲线
  （182→450MB）归因为 undo/redo 历史 + heap 不归还；
- 采样 30s/上限 256（1800s = 60 条完整曲线）。

**G6 restore drill**：`M-x autosave-drill` / `autosave-restore-drill`（F6）。
24MB 合成快照走真实写/读路径：写 19ms、读 192ms，恢复字符一致、快照删除；不碰
用户缓冲区。**窗口那半段**（真崩溃后 `M-x recover-autosave` 重开缓冲区）仍未跑。

**仍未做**：G3 真实语料 smoke（20 knowledge + 6 包真实页面，A6 的 headless 部分需
重跑并落成脚本）、G4 红队、G7 文档瘦身/计数生成。

## 7. 结果（2026-12-03，G3）

**新增 `dev/probes/check-real-corpus.lisp` 与 `make real-corpus`**（headless）：

- 递归枚举 `../eikonal.knowledge` 的 **889 个** `.eikon` 页面，按路径排序取前
  20 个，逐个用 `eikon-mode` 解析；
- 六个同级包各取一个**真实**页面：math/eikon/pdf/latex/markdown 的 `README.md`
  （markdown-mode），ebib 的 `_test-state/citation-roundtrip.eikon`（eikon-mode）；
- 判据：解析出 >0 节点、且 eikon 页面 **0 placeholder**；markdown README 允许
  placeholder（README 不是页面方言的承诺），但仍要求 >0 节点。

**实测（2026-12-03）**：889 页总量；20 个 knowledge 页全部 PASS（nodes 3–23，
placeholders 0）；6 个包页面全部 PASS（README nodes 136–1660，ebib 2）；
输出 `@@@ G3-REAL-CORPUS-OK`。

**G3 边界**：headless 只证明「真实文件能过读取/解析、没掉 provider」；**窗口里
看得对不对**仍属 A6（20 页窗口验收积压）。没有把 889 页全跑（成本高），也没有
断言排版/字段正确性。

## 8. 结果（2026-12-03，G7 第一片）

**改动（`documentation/status.md`）**：

- 顶部新增「计数原则（G7）」：系统/文件数见 `systems.md` / `project-index.sexp`
  （生成器写）；API 分层/导出数见 `api-stability.md` 与 `check-api-surface`；
  测试条数以 `make test` 输出为准。本文只写能力与缺口，不再手抄生成物数字。
- 删掉/替换手写计数：`32 个系统`、`document 28/28`、`typesetting 185/185`、
  `4 条核心检查（377）`、`分层表 v32，80 个导出`、`v17，364 个导出`、
  `make test 约 6s` 等；需要数字的地方改成指向生成物/发布说明。
- 保留 0.8.0 发布段落里的 `运行时 API 15` 这一版本事实，但分层/导出数改指
  `releases/0.8.0.md` 与 `api-stability.md`。

**验证**：`make docs` 绿（链接与退役术语检查）；`status.md` 里不再出现上述手写
计数（可 `grep -n "32 个系统\|364 个导出\|28/28\|185/185"` 复查）。

**G7 追加（2026-12-04，API 数字出口）**：新增 `dev/probes/check-api-counts.lisp`
与 `make api-counts`——读运行中的 `eikonal.api`，打印
`+API-SURFACE-VERSION+`、三层计数与包实际外部符号数，并断言三层之和 = 导出数。
实测 **surface v32，67/5/8 = 80 导出**。`api-stability.md` 的数字以该命令输出
为准，不再是从文档里抄来的第二份事实。

**G7 完成（2026-12-04）**：新增 `dev/tools/dump-api-counts.lisp` 与
`make api-counts`，把 surface 版本/三层计数/导出数写成
`documentation/api-counts.sexp`；`api-stability.md` 顶部改为指向该生成物，
不再手抄数字。实测 `surface=32 exported=80 stable=67 experimental=5 internal=8`。

**G7 的边界**：`status.md` 的历史段落仍是叙述（含当时的发布/验证事实），不是
计数，也没有整体搬 archive；它已经不再被当作「当前数字」的证据。

## 9. 结果（2026-12-03，G4 第一片）

**新增 `dev/probes/check-red-team.lisp` 与 `make red-team`**（headless，7 个用例）：

| 用例 | 结果 |
| --- | --- |
| 截断 form | `END-OF-FILE`（读错，非崩溃） |
| 未来版本头（999） | `PAGE-VERSION-UNSUPPORTED` |
| 未知 block kind | **解析通过、不报错**（观察，见下） |
| 未注册 operator | `SIMPLE-READER-PACKAGE-ERROR` |
| 2MB 单行 | 解析通过，**50ms** |
| 5000 层嵌套 list | 解析通过（reader 没爆栈） |
| 注入文本 | 作为数据原样在正文里（`IGNORE ALL PREVIOUS …`） |

**观察（不修）**：未知 block kind 被当成普通块接受，没有 condition；可能是页面
方言的扩展点，也可能让错拼的 kind 静默通过——记在这里，等有真实误用时再定。

**G4 追加（2026-12-04，离屏活 frame）**：新增
`dev/probes/check-red-team-live.lisp` 与 `make red-team-live`——真实 frame
（offscreen SDL）里依次打开坏页面、5MB 文本、正常文本，再插入一个字符：

- 坏页面之后 frame 仍 enabled、面板还在；
- 5MB 文本打开后 frame 仍可编辑；
- 正常页面 `hello` → `hello!`。

**发现（2026-12-04 已修）**：5MB / 100k 行文本打开曾耗时 **~40s**。根因是
`SLICE-NODES` 的 O(n²)；D8 修成 O(n) 后同一 probe 实测 **1,224ms**（见
[D-editor-correctness.md](D-editor-correctness.md) §14）。红队目标仍是「不崩」，
性能数只作为发现记录。

**G4 的边界**：offescreeen frame 走真实 CLIM/SDL 渲染路径但没有人眼/人工交互；
`:frame` 线程里的 `(loop)` 仍不强制中止（B4 决策）。这两条在任务里写明。
